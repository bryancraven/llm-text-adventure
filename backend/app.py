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
    due_for_plate,
    load_flow,
    render_instructions,
    save_tale,
    session_from_opening,
    sessions_dir,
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
                with urllib.request.urlopen(url, timeout=30) as response:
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
        "max_output_tokens": 900,
        **cache_fields("narrator"),
    }
    if len(turns) >= COUNT_AFTER_TURNS:
        counted = count_input_tokens(payload)
        if counted is not None and counted > CONTEXT_BUDGET:
            messages = turn_messages(session, action, flow, turns[-24:])
            payload["input"] = messages
            sys.stderr.write(f"cache trimmed transcript input_tokens={counted}\n")
    body = post_model("/responses", payload, timeout=90)
    parsed = parse_tale(output_text(body)) or {}
    updated = apply_turn(session, parsed, flow)
    narration = spoken_narration(parsed, body)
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


def illustrate(tale: dict, previous_id: str | None, same_place: bool, world: str = "") -> tuple[bytes | None, str | None]:
    if not tale["illustrate"]:
        return None, previous_id
    scene = tale["image_prompt"] or tale["narration"]
    if world:
        scene = f"{world}\n\n{scene}"
    scene = f"{scene}\n\n{plate_style()}"
    # One-shot generation. The responses image path can wander off and search
    # before it draws, which is why a plate felt slower than the tale.
    try:
        body = post_model(
            "/images/generations",
            {"model": IMAGE_MODEL, "prompt": scene[:6000], "n": 1, "size": "1792x1024"},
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


def plate_pending(beat: dict, previous_id: str | None, same_place: bool, world: str) -> dict | None:
    if not beat.get("illustrate"):
        return None
    return {
        "image_prompt": beat.get("image_prompt") or beat.get("narration") or "",
        "image_edit": beat.get("image_edit") or "",
        "previous_id": previous_id,
        "same_place": same_place,
        "world": world,
    }


def act(payload: dict) -> dict:
    action = str(payload.get("action") or "").strip()
    if not action:
        raise MuseError("Say what you do.")
    updated, beat = narrate(payload, action)
    draw = due_for_plate(payload)
    sys.stderr.write(f"plate {'yes' if draw else 'no'}\n")
    previous_place = str((payload.get("place") or {}).get("name") or "")
    same_place = str((updated.get("place") or {}).get("name") or "") == previous_place
    previous_id = payload.get("image_response_id")
    if not isinstance(previous_id, str) or not previous_id.startswith("resp_"):
        previous_id = None
    return {
        "narration": beat["narration"],
        "place": updated.get("place") or {"name": "Here", "note": ""},
        "vitals": updated.get("vitals") or {},
        "inventory": updated.get("inventory") or [],
        "threads": updated.get("threads") or [],
        "facts": updated.get("facts") or [],
        "cast": updated.get("cast") or [],
        "pressure": updated.get("pressure") or "",
        "image_response_id": previous_id,
        "plate_pending": (
            plate_pending(
                {**beat, "illustrate": True, "image_prompt": beat.get("image_prompt") or beat.get("narration") or action},
                previous_id,
                same_place,
                world_line(updated),
            )
            if draw
            else None
        ),
    }


def paint(payload: dict) -> dict:
    previous_id = payload.get("previous_id")
    if not isinstance(previous_id, str) or not previous_id.startswith("resp_"):
        previous_id = None
    beat = {
        "illustrate": True,
        "image_prompt": str(payload.get("image_prompt") or ""),
        "image_edit": str(payload.get("image_edit") or ""),
        "narration": str(payload.get("image_prompt") or ""),
    }
    plate, image_id = illustrate(
        beat,
        previous_id,
        bool(payload.get("same_place")),
        str(payload.get("world") or ""),
    )
    if not plate:
        raise MuseError("The plate did not come back.")
    return {
        "plate_base64": base64.b64encode(plate).decode("ascii"),
        "image_response_id": image_id,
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
            "max_output_tokens": 1400,
            **cache_fields("opening"),
        },
        timeout=90,
    )
    parsed = parse_tale(output_text(body)) or {}
    if not str(parsed.get("narration") or "").strip():
        parsed["narration"] = output_text(body) or premise
    tale = session_from_opening(premise, parsed, flow)
    narration = tale.pop("narration") or premise
    image_prompt = tale.pop("image_prompt") or narration
    tale["turns"] = []
    published = public_tale(tale, narration, None, None)
    published["plate_pending"] = plate_pending(
        {"illustrate": True, "narration": narration, "image_prompt": image_prompt, "image_edit": ""},
        None,
        False,
        world_line(published),
    )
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
        if path not in {"/act", "/tales", "/plate"}:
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
