"""Local tale engine.

The Mac app calls this process. MODEL_API_KEY is read here and nowhere else.
Start it with:

    withmeta python3 backend/app.py
"""

from __future__ import annotations

import base64
import json
import os
import re
import signal
import sys
import urllib.error
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from spine import (
    apply_turn,
    canon_plate,
    character_mark,
    due_for_plate,
    load_flow,
    load_tale,
    recent_plate_paths,
    render_instructions,
    roll_plate_gap,
    save_tale,
    session_from_opening,
    slug,
    sessions_dir,
    stored_plate_gap,
    turn_messages,
    unique_id,
)

HOST = "127.0.0.1"
PORT = 8787
TEXT_MODEL = "muse-spark-1.3-contributor"
IMAGE_MODEL = "muse-image-1.0"
API_ROOT = "https://api.meta.ai/v1"
# One key per shared prefix. A per-tale key would split the cache.
CACHE_KEYS = {
    "narrator": "folio-narrator",
    "opening": "folio-opening",
    "image": "folio-image",
}
CACHE_RETENTION = "24h"
# Recount only when a tale is long enough that the 1M window could matter.
COUNT_AFTER_TURNS = 80
CONTEXT_BUDGET = 700_000

def plate_style() -> str:
    return str(load_flow().get("style") or "Wide illustrated-novel plate, no readable text.")


class MuseError(Exception):
    def __init__(self, message: str):
        super().__init__(message)
        self.message = message


def require_key() -> None:
    if "MODEL_API_KEY" not in os.environ or not os.environ["MODEL_API_KEY"].strip():
        sys.stderr.write(
            "MODEL_API_KEY is not set. Run the engine with withmeta:\n"
            "  withmeta python3 backend/app.py\n"
        )
        raise SystemExit(1)


def cache_fields(kind: str) -> dict:
    return {
        "prompt_cache_key": CACHE_KEYS[kind],
        "prompt_cache_retention": CACHE_RETENTION,
    }


def note_usage(body: dict) -> None:
    usage = body.get("usage")
    if not isinstance(usage, dict):
        return
    details = usage.get("input_tokens_details") or {}
    cached = details.get("cached_tokens", 0)
    incoming = usage.get("input_tokens")
    output = usage.get("output_tokens")
    reasoning = (usage.get("output_tokens_details") or {}).get("reasoning_tokens", 0)
    if incoming is None:
        return
    sys.stderr.write(
        f"cache cached_tokens={cached} input_tokens={incoming} output_tokens={output} reasoning_tokens={reasoning}\n"
    )


def post_model(path: str, payload: dict, timeout: int) -> dict:
    body = json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(
        API_ROOT + path,
        data=body,
        method="POST",
        headers={
            "Authorization": f"Bearer {os.environ['MODEL_API_KEY']}",
            "Content-Type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            parsed = json.loads(response.read().decode("utf-8"))
        if path == "/responses":
            note_usage(parsed)
        return parsed
    except urllib.error.HTTPError as error:
        error.read()
        if error.code == 401:
            raise MuseError("Muse refused the key. Run the engine with withmeta.") from None
        if error.code == 429:
            raise MuseError("Muse is busy. Wait a moment and try again.") from None
        raise MuseError(f"Muse refused the request (HTTP {error.code}).") from None
    except urllib.error.URLError:
        raise MuseError("Muse could not be reached.") from None
    except TimeoutError:
        raise MuseError("Muse took too long to answer.") from None


def output_text(body: dict) -> str:
    if isinstance(body.get("output_text"), str):
        return body["output_text"].strip()
    chunks: list[str] = []
    for item in body.get("output") or []:
        if not isinstance(item, dict):
            continue
        if item.get("type") == "output_text" and isinstance(item.get("text"), str):
            chunks.append(item["text"])
        for part in item.get("content") or []:
            if (
                isinstance(part, dict)
                and part.get("type") in ("output_text", "text")
                and isinstance(part.get("text"), str)
            ):
                chunks.append(part["text"])
    return "\n".join(chunks).strip()


def parse_tale(text: str) -> dict | None:
    stripped = text.strip()
    if stripped.startswith("```"):
        stripped = re.sub(r"^```(?:json)?\s*", "", stripped)
        stripped = re.sub(r"\s*```$", "", stripped)
    start = stripped.find("{")
    end = stripped.rfind("}")
    if start == -1 or end <= start:
        return None
    try:
        parsed = json.loads(stripped[start : end + 1])
    except json.JSONDecodeError:
        return None
    return parsed if isinstance(parsed, dict) else None


def as_int(value, fallback: int, low: int, high: int) -> int:
    try:
        number = int(value)
    except (TypeError, ValueError):
        number = fallback
    return max(low, min(high, number))


def normalize_items(raw, fallback: list) -> list:
    if not isinstance(raw, list):
        return fallback
    items = []
    for item in raw:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        if not name:
            continue
        ident = str(item.get("id") or name).strip().lower().replace(" ", "-")[:48]
        note = item.get("note")
        note = str(note).strip() if note is not None else None
        items.append(
            {
                "id": ident or name.lower(),
                "name": name,
                "detail": str(item.get("detail") or "").strip(),
                "note": note or None,
            }
        )
    return items or fallback


def image_bytes(body: dict) -> bytes | None:
    for item in body.get("output") or []:
        if isinstance(item, dict) and item.get("type") == "image_generation_call":
            result = item.get("result")
            if isinstance(result, str) and result.strip():
                return base64.b64decode(result)
    for item in body.get("data") or []:
        if not isinstance(item, dict):
            continue
        encoded = item.get("b64_json")
        if isinstance(encoded, str) and encoded.strip():
            return base64.b64decode(encoded)
        url = item.get("url")
        if isinstance(url, str) and url.startswith("https://"):
            try:
                with urllib.request.urlopen(url, timeout=8) as response:
                    return response.read()
            except (urllib.error.URLError, TimeoutError):
                return None
    return None


def count_input_tokens(payload: dict) -> int | None:
    fields = {"model": payload["model"], "input": payload["input"]}
    if payload.get("instructions"):
        fields["instructions"] = payload["instructions"]
    if payload.get("previous_response_id"):
        fields["previous_response_id"] = payload["previous_response_id"]
    try:
        counted = post_model("/responses/input_tokens", fields, timeout=30)
    except MuseError:
        return None
    tokens = counted.get("input_tokens")
    return tokens if isinstance(tokens, int) else None


def narrate(session: dict, action: str) -> tuple[dict, dict]:
    flow = load_flow()
    turns = [turn for turn in (session.get("turns") or []) if isinstance(turn, dict)]
    messages = turn_messages(session, action, flow, turns)
    payload = {
        "model": TEXT_MODEL,
        "instructions": render_instructions(flow, opening=False),
        "input": messages,
        # Spark thinks at "high" unless told otherwise. A tale turn is a short
        # reply, so the short reasoning pass is the one that keeps it quick.
        "reasoning": {"effort": "minimal"},
        "max_output_tokens": 2000,
        **cache_fields("narrator"),
    }
    if len(turns) >= COUNT_AFTER_TURNS:
        counted = count_input_tokens(payload)
        if counted is not None and counted > CONTEXT_BUDGET:
            messages = turn_messages(session, action, flow, turns[-24:])
            payload["input"] = messages
            sys.stderr.write(f"cache trimmed transcript input_tokens={counted}\n")
    body = post_model("/responses", payload, timeout=90)
    parsed = parse_tale(output_text(body))
    narration = str((parsed or {}).get("narration") or "").strip()
    if body.get("status") not in (None, "completed") or not parsed or not narration or narration.startswith("{"):
        raise MuseError("The tale did not answer in words.")
    updated = apply_turn(session, parsed, flow)
    beat = {
        "narration": narration,
        "illustrate": bool(parsed.get("illustrate")),
        "image_prompt": str(parsed.get("image_prompt") or "").strip(),
        "image_edit": str(parsed.get("image_edit") or "").strip(),
    }
    return updated, beat


def spoken_narration(parsed: dict, body: dict) -> str:
    text = str(parsed.get("narration") or "").strip()
    if text and not text.startswith("{") and not text.startswith("```"):
        return text
    raw = output_text(body).strip()
    if not raw or raw.startswith("{") or raw.startswith("```"):
        return "The tale did not answer in words."
    return raw


def image_data_url(raw: bytes) -> str:
    if raw.startswith(b"\x89PNG"):
        mime = "image/png"
    elif raw.startswith(b"\xff\xd8"):
        mime = "image/jpeg"
    elif raw.startswith(b"RIFF") and raw[8:12] == b"WEBP":
        mime = "image/webp"
    elif raw.startswith(b"GIF8"):
        mime = "image/gif"
    else:
        mime = "image/jpeg"
    encoded = base64.b64encode(raw).decode("ascii")
    return f"data:{mime};base64,{encoded}"


def reference_caption(role: str) -> str:
    if role == "sheet":
        return (
            "This is the tale's reference sheet, not a scene. "
            "It is the protagonist and the 16-bit illustration style, and possibly the home place. "
            "Match the face, the clothes, the proportions, and the chunky pixels. "
            "Do not copy the sheet's layout or its plain background."
        )
    if role == "room":
        return (
            "This is the latest plate of the place the scene is still in. "
            "Use it for the room, the materials, and the light. "
            "Do not copy the pose or the framing."
        )
    if role == "style":
        return (
            "This earlier plate is another place. Use it only for the 16-bit handling. "
            "The place has changed. Do not keep that room, and do not copy the pose."
        )
    return (
        "This is an earlier plate. It is a reference for the 16-bit illustration style. "
        "Do not copy it, and do not keep its room."
    )


def scene_context(scene: str, world: str, same_place: bool, referenced: bool) -> str:
    if referenced and same_place:
        carry = (
            "The new scene is still in the same place as the recent plate, "
            "so that setting can carry over: the room, the materials, and the light. "
            "Change what the scene below describes."
        )
    elif referenced:
        carry = (
            "The new scene may have left the place in the references. "
            "Keep the illustration style. Draw the setting described below, "
            "and keep an older place only where it is still in view."
        )
    else:
        carry = ""
    lines = [
        "Draw one new wide plate of the scene as it is now.",
        carry,
        ("The tale, so the picture stays in this world:\n" + world.strip()) if world.strip() else "",
        "The scene to draw now:\n" + scene.strip(),
        plate_style(),
    ]
    return "\n\n".join(line for line in lines if line)


def reference_input(scene: str, world: str, same_place: bool, references: list[tuple[str, bytes]]) -> list[dict]:
    content: list[dict] = [
        {
            "type": "input_text",
            "text": (
                "The images that follow are references, not a picture to copy or collage. "
                "A reference sheet is the person and the 16-bit style. "
                "A plate of the current place is the room only."
            ),
        }
    ]
    for role, raw in references:
        content.append({"type": "input_text", "text": reference_caption(role)})
        content.append({"type": "input_image", "image_url": image_data_url(raw)})
    content.append({"type": "input_text", "text": scene_context(scene, world, same_place, True)})
    return [{"role": "user", "content": content}]


def read_plate(path) -> bytes | None:
    try:
        if path is not None and path.is_file() and path.stat().st_size <= 8_000_000:
            return path.read_bytes()
    except OSError:
        return None
    return None


def bible_prompt(lock: str, world: str) -> str:
    lines = [
        "A 16-bit reference sheet for an illustrated tale, not a scene.",
        "Left half: one full-body figure of the protagonist, front view, standing, head to boots, even light, the face readable.",
        "Right half: the home place with no people, even light, only the materials and what is fixed there.",
        "Plain flat background. Large chunky pixels, a small palette, no text, no letters, no captions.",
        plate_style(),
    ]
    if lock.strip():
        lines.append("Match this description:\n" + lock.strip())
    if world.strip():
        lines.append("The tale:\n" + world.strip())
    return "\n\n".join(lines)


def ensure_bible(tale_id: str, lock: str, world: str) -> bytes | None:
    path = canon_plate(tale_id, "bible.img")
    if path is None:
        return None
    found = read_plate(path)
    if found:
        return found
    try:
        body = post_model(
            "/images/generations",
            {
                "model": IMAGE_MODEL,
                "prompt": bible_prompt(lock, world)[:6000],
                "n": 1,
                "size": "1792x1024",
                "response_format": "b64_json",
            },
            timeout=50,
        )
    except MuseError:
        return None
    raw = image_bytes(body)
    if not raw:
        return None
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
    except OSError:
        return raw
    sys.stderr.write("plate bible=new\n")
    return raw


def scene_references(
    tale_id: str, same_place: bool, bible: bytes | None, plate_place: str, here: str
) -> list[tuple[str, bytes]]:
    refs: list[tuple[str, bytes]] = []
    if bible:
        refs.append(("sheet", bible))
    scenes = recent_plate_paths(tale_id, limit=6)
    room_matches = (
        same_place
        and plate_place.strip()
        and here.strip()
        and plate_place.strip().lower() == here.strip().lower()
    )
    if room_matches and scenes:
        raw = read_plate(scenes[-1])
        if raw:
            refs.append(("room", raw))
    elif not bible and scenes:
        raw = read_plate(scenes[-1])
        if raw:
            refs.append(("style", raw))
    return refs[:2]


def portrait_prompt(lock: str, world: str, condition: str, has_ref: bool) -> str:
    lines = [
        "A 16-bit pixel-art portrait of the protagonist, chest up, large chunky pixels.",
        "A small palette, hard edges, no anti-aliasing, no text, plain dark background.",
    ]
    if has_ref:
        lines.append(
            "The attached image is this same person. Keep the face, hair, and clothes. "
            "Change only what the condition below describes."
        )
    else:
        lines.append("This is the first portrait. Establish the face, hair, and clothes.")
    if lock.strip():
        lines.append("How they look:\n" + lock.strip())
    if world.strip():
        lines.append("The world:\n" + world.strip())
    if condition.strip():
        lines.append("How they are now:\n" + condition.strip())
    return "\n\n".join(lines)


def draw_portrait(previous: bytes | None, lock: str, world: str, condition: str) -> bytes | None:
    prompt = portrait_prompt(lock, world, condition, previous is not None)[:6000]
    if previous:
        try:
            body = post_model(
                "/images/edits",
                {
                    "model": IMAGE_MODEL,
                    "prompt": prompt,
                    "images": [{"image_url": image_data_url(previous)}],
                    "n": 1,
                    "size": "1024x1024",
                    "response_format": "b64_json",
                    "reasoning_strength": "low",
                    "tool_enablement": {
                        "enable_web_search": False,
                        "enable_image_search": False,
                        "enable_shell": False,
                    },
                },
                timeout=70,
            )
        except MuseError:
            sys.stderr.write("portrait edit refused, drawing fresh\n")
            body = None
        if body is not None:
            raw = image_bytes(body)
            if raw:
                return raw
        fresh = portrait_prompt(lock, world, condition, True)[:6000]
        try:
            body = post_model(
                "/responses",
                {
                    "model": IMAGE_MODEL,
                    "store": False,
                    "input": [
                        {
                            "role": "user",
                            "content": [
                                {
                                    "type": "input_text",
                                    "text": (
                                        "The image is this same person, from the reference sheet or the last portrait. "
                                        "Keep the face, hair, and clothes. Change only the condition in the text."
                                    ),
                                },
                                {"type": "input_image", "image_url": image_data_url(previous)},
                                {"type": "input_text", "text": fresh},
                            ],
                        }
                    ],
                    "tools": [
                        {
                            "type": "image_generation",
                            "enable_web_search": False,
                            "enable_image_search": False,
                            "enable_shell": False,
                            "reasoning_strength": "low",
                            "size": "1024x1024",
                        }
                    ],
                },
                timeout=70,
            )
        except MuseError:
            return None
        return image_bytes(body)
    try:
        body = post_model(
            "/images/generations",
            {
                "model": IMAGE_MODEL,
                "prompt": prompt,
                "n": 1,
                "size": "1024x1024",
                "response_format": "b64_json",
            },
            timeout=60,
        )
    except MuseError:
        return None
    return image_bytes(body)


def reference_payload(scene: str, world: str, same_place: bool, references: list[tuple[str, bytes]]) -> dict:
    return {
        "model": IMAGE_MODEL,
        "store": False,
        "input": reference_input(scene, world, same_place, references),
        "tools": [
            {
                "type": "image_generation",
                # 1792x1024 is accepted on /images/generations and rejected here.
                "enable_web_search": False,
                "enable_image_search": False,
                "enable_shell": False,
                "reasoning_strength": "low",
                "size": "1536x1024",
            }
        ],
    }


def illustrate(
    tale: dict,
    previous_id: str | None,
    same_place: bool,
    world: str = "",
    references: list[tuple[str, bytes]] | None = None,
) -> tuple[bytes | None, str | None]:
    if not tale["illustrate"]:
        return None, previous_id
    scene = str(tale["image_prompt"] or tale["narration"] or "").strip()
    edit = str(tale.get("image_edit") or "").strip()
    if edit:
        scene = f"{scene}\n\nWhat changed in this place: {edit}"
    if not scene:
        return None, previous_id
    plates = [
        (str(role), bytes(raw))
        for role, raw in (references or [])
        if raw
    ][:2]
    if plates:
        # Search stays off. These plates are the references, and a lookup
        # before the draw is what made an earlier image path feel slow.
        sys.stderr.write(f"plate refs={len(plates)}\n")
        try:
            body = post_model(
                "/responses",
                reference_payload(scene, world, same_place, list(plates)),
                timeout=90,
            )
        except MuseError:
            return None, previous_id
        image_id = body.get("id")
        if not isinstance(image_id, str) or not image_id.startswith("resp_"):
            image_id = previous_id
        return image_bytes(body), image_id
    prompt = scene_context(scene, world, same_place, False)
    try:
        body = post_model(
            "/images/generations",
            {
                "model": IMAGE_MODEL,
                "prompt": prompt[:6000],
                "n": 1,
                "size": "1792x1024",
                "response_format": "b64_json",
            },
            timeout=70,
        )
    except MuseError:
        return None, previous_id
    return image_bytes(body), previous_id


def public_tale(session: dict, narration: str, plate: bytes | None, image_id: str | None) -> dict:
    session = dict(session)
    if not session.get("id"):
        session["id"] = unique_id(str(session.get("title") or "tale"))
    turn_id = str(uuid.uuid4())
    turn = {"id": turn_id, "kind": "narrator", "text": narration, "plate": None, "plate_file": None}
    if plate:
        plates = sessions_dir() / str(session["id"]) / "plates"
        plates.mkdir(parents=True, exist_ok=True)
        filename = f"{turn_id}.img"
        (plates / filename).write_bytes(plate)
        turn["plate_file"] = f"plates/{filename}"
    session["image_response_id"] = image_id
    session["turns"] = list(session.get("turns") or []) + [turn]
    save_tale(session)
    if plate:
        session["plate_base64"] = base64.b64encode(plate).decode("ascii")
    return session


def world_line(session: dict) -> str:
    place = session.get("place") or {}
    voice = str(session.get("voice") or "").strip()
    where = ", ".join(part for part in (place.get("name"), place.get("note")) if part)
    return "\n".join(part for part in (voice, where) if part)


def plate_pending(
    beat: dict, previous_id: str | None, same_place: bool, world: str, tale_id: str = ""
) -> dict | None:
    if not beat.get("illustrate"):
        return None
    return {
        "image_prompt": beat.get("image_prompt") or beat.get("narration") or "",
        "image_edit": beat.get("image_edit") or "",
        "previous_id": previous_id,
        "same_place": same_place,
        "world": world,
        "tale_id": tale_id,
        "visual_lock": beat.get("visual_lock") or "",
        "place_name": beat.get("place_name") or "",
        "plate_place": beat.get("plate_place") or "",
    }


def condition_line(session: dict) -> str:
    labels = session.get("labels") or {}
    vitals = session.get("vitals") or {}
    place = session.get("place") or {}
    names = ", ".join(
        str(item.get("name") or "")
        for item in (session.get("inventory") or [])
        if isinstance(item, dict) and item.get("name")
    )
    carried = names or "nothing"
    return (
        f"{labels.get('condition') or 'Health'} {vitals.get('health')}/{vitals.get('health_max')}. "
        f"{labels.get('reserve') or 'Stamina'} {vitals.get('stamina')}/{vitals.get('stamina_max')}. "
        f"At {place.get('name') or 'here'}. Carrying {carried}."
    )


def portrait_pending(session: dict) -> dict:
    return {
        "tale_id": str(session.get("id") or ""),
        "visual_lock": str(session.get("visual_lock") or ""),
        "world": world_line(session),
        "condition": condition_line(session),
        "mark": character_mark(session),
    }


def wants_portrait(payload: dict, updated: dict) -> bool:
    mark = character_mark(updated)
    previous = str(payload.get("portrait_mark") or "")
    tale_id = str(updated.get("id") or payload.get("id") or "")
    path = canon_plate(tale_id, "portrait.img")
    has_file = bool(path and path.is_file())
    if has_file and previous == mark:
        return False
    return bool(tale_id)


def act(payload: dict) -> dict:
    action = str(payload.get("action") or "").strip()
    if not action:
        raise MuseError("Say what you do.")
    if payload.get("ended"):
        raise MuseError("The tale is told.")
    updated, beat = narrate(payload, action)
    draw = due_for_plate(payload)
    sys.stderr.write(f"plate {'yes' if draw else 'no'}\n")
    previous_place = str((payload.get("place") or {}).get("name") or "")
    next_place = str((updated.get("place") or {}).get("name") or "")
    same_place = bool(previous_place) and slug(next_place) == slug(previous_place)
    previous_id = payload.get("image_response_id")
    if not isinstance(previous_id, str) or not previous_id.startswith("resp_"):
        previous_id = None
    gap = stored_plate_gap(payload)
    if draw or gap is None:
        gap = roll_plate_gap()
    lock = str(updated.get("visual_lock") or "")
    tale_id = str(payload.get("id") or updated.get("id") or "")
    return {
        "narration": beat["narration"],
        "place": updated.get("place") or {"name": "Here", "note": ""},
        "vitals": updated.get("vitals") or {},
        "inventory": updated.get("inventory") or [],
        "threads": updated.get("threads") or [],
        "facts": updated.get("facts") or [],
        "cast": updated.get("cast") or [],
        "places": updated.get("places") or [],
        "visual_lock": lock,
        "pressure": updated.get("pressure") or "",
        "ending": updated.get("ending") or "",
        "ended": bool(updated.get("ended")),
        "plate_gap": gap,
        "image_response_id": previous_id,
        "plate_pending": (
            plate_pending(
                {
                    **beat,
                    "illustrate": True,
                    "image_prompt": beat.get("image_prompt") or beat.get("narration") or action,
                    "visual_lock": lock,
                    "place_name": str((updated.get("place") or {}).get("name") or ""),
                    "plate_place": str(payload.get("plate_place") or ""),
                },
                previous_id,
                same_place,
                world_line(updated),
                tale_id,
            )
            if draw
            else None
        ),
        "portrait_pending": portrait_pending(updated) if wants_portrait(payload, updated) else None,
    }


def paint(payload: dict) -> dict:
    previous_id = payload.get("previous_id")
    if not isinstance(previous_id, str) or not previous_id.startswith("resp_"):
        previous_id = None
    tale_id = str(payload.get("tale_id") or "")
    stored = load_tale(tale_id) or {}
    lock = str(payload.get("visual_lock") or stored.get("visual_lock") or "").strip()
    world = str(payload.get("world") or "")
    bible = ensure_bible(tale_id, lock, world)
    here = str(payload.get("place_name") or "")
    refs = scene_references(
        tale_id,
        bool(payload.get("same_place")),
        bible,
        str(payload.get("plate_place") or ""),
        here,
    )
    beat = {
        "illustrate": True,
        "image_prompt": str(payload.get("image_prompt") or ""),
        "image_edit": str(payload.get("image_edit") or ""),
        "narration": str(payload.get("image_prompt") or ""),
    }
    plate, image_id = illustrate(
        beat,
        previous_id,
        any(role == "room" for role, _ in refs),
        world,
        refs,
    )
    if not plate:
        raise MuseError("The plate did not come back.")
    return {
        "plate_base64": base64.b64encode(plate).decode("ascii"),
        "image_response_id": image_id,
    }


def portray(payload: dict) -> dict:
    tale_id = str(payload.get("tale_id") or "")
    path = canon_plate(tale_id, "portrait.img")
    if path is None:
        raise MuseError("The portrait did not come back.")
    stored = load_tale(tale_id) or {}
    lock = str(payload.get("visual_lock") or stored.get("visual_lock") or "").strip()
    person = read_plate(path) or read_plate(canon_plate(tale_id, "bible.img"))
    raw = draw_portrait(
        person,
        lock,
        str(payload.get("world") or ""),
        str(payload.get("condition") or ""),
    )
    if not raw:
        raise MuseError("The portrait did not come back.")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
    except OSError:
        pass
    return {
        "plate_base64": base64.b64encode(raw).decode("ascii"),
        "mark": character_mark(stored) if stored else str(payload.get("mark") or ""),
    }


def create_tale(premise: str) -> dict:
    premise = premise.strip()
    if not premise:
        raise MuseError("Say what the tale is, in one line.")
    flow = load_flow()
    body = post_model(
        "/responses",
        {
            "model": TEXT_MODEL,
            "instructions": render_instructions(flow, opening=True),
            "input": f"PREMISE\n{premise}",
            "reasoning": {"effort": "minimal"},
            "max_output_tokens": 2800,
            **cache_fields("opening"),
        },
        timeout=90,
    )
    parsed = parse_tale(output_text(body))
    narration_text = str((parsed or {}).get("narration") or "").strip()
    if body.get("status") not in (None, "completed") or not parsed or not narration_text or narration_text.startswith("{"):
        raise MuseError("The tale did not answer in words.")
    tale = session_from_opening(premise, parsed, flow)
    narration = tale.pop("narration") or premise
    image_prompt = tale.pop("image_prompt") or narration
    tale["turns"] = []
    published = public_tale(tale, narration, None, None)
    published["plate_pending"] = plate_pending(
        {
            "illustrate": True,
            "narration": narration,
            "image_prompt": image_prompt,
            "image_edit": "",
            "visual_lock": published.get("visual_lock") or "",
        },
        None,
        False,
        world_line(published),
        str(published.get("id") or ""),
    )
    published["portrait_pending"] = portrait_pending(published)
    return published


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    def do_GET(self) -> None:
        if self.path.split("?", 1)[0] != "/health":
            self._send(404, {"error": "not found"})
            return
        self._send(
            200,
            {
                "ok": True,
                "text_model": TEXT_MODEL,
                "image_model": IMAGE_MODEL,
            },
        )

    def do_POST(self) -> None:
        path = self.path.split("?", 1)[0]
        if path not in {"/act", "/tales", "/plate", "/portrait"}:
            self._send(404, {"error": "not found"})
            return
        length = int(self.headers.get("Content-Length", "0") or 0)
        if length <= 0 or length > 1_000_000:
            self._send(400, {"error": "The turn could not be read."})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
        except (UnicodeError, json.JSONDecodeError):
            self._send(400, {"error": "The turn could not be read."})
            return
        if not isinstance(payload, dict):
            self._send(400, {"error": "The turn could not be read."})
            return
        try:
            if path == "/tales":
                self._send(200, create_tale(str(payload.get("premise") or "")))
            elif path == "/plate":
                self._send(200, paint(payload))
            elif path == "/portrait":
                self._send(200, portray(payload))
            else:
                self._send(200, act(payload))
        except MuseError as error:
            self._send(502, {"error": error.message})

    def _send(self, status: int, obj: dict) -> None:
        raw = json.dumps(obj).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


def main() -> None:
    require_key()
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    print(f"folio engine on http://{HOST}:{PORT}", flush=True)
    print(f"text model: {TEXT_MODEL}", flush=True)
    print(f"image model: {IMAGE_MODEL}", flush=True)

    def stop(signum, _frame) -> None:
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, stop)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.shutdown()


if __name__ == "__main__":
    main()
