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
import sys
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOST = "127.0.0.1"
PORT = 8787
TEXT_MODEL = "muse-spark-1.3-contributor"
IMAGE_MODEL = "muse-image-1.0"
API_ROOT = "https://api.meta.ai/v1"

INSTRUCTIONS = """You are the narrator of a text adventure played in a reading shell.
The shell already shows place, health, stamina, and inventory. Do not recite those as a list.
Reply with one JSON object and no other text. Use this shape:
{
  "narration": "second-person prose, one or two short paragraphs",
  "place_name": "where the player is now",
  "place_note": "a short qualifier such as ground floor, dusk",
  "health": 0,
  "health_max": 1,
  "stamina": 0,
  "stamina_max": 1,
  "inventory": [{"id": "stable-id", "name": "Name", "detail": "one line", "note": null}],
  "illustrate": false,
  "image_prompt": "a scene for a painter when illustrate is true, otherwise empty",
  "image_edit": "only what changed, when a plate of this same place already exists, otherwise empty"
}
Change health and stamina only when the action spends or restores them, and keep them inside their maximums.
Keep inventory stable unless the action takes, drops, or changes something carried.
Set illustrate true when the player arrives, looks around, or the scene changes enough to deserve a new picture.
Set illustrate false for examining a carried item, resting, or asking for help.
image_prompt describes the place. The picture contains no words, letters, captions, or signs.
"""

STYLE = (
    "Wide illustrated-novel plate, painterly and restrained, "
    "muted browns and dusk light, no people unless the prompt names one, "
    "no readable text, no letters, no captions."
)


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
            return json.loads(response.read().decode("utf-8"))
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
        if isinstance(item, dict) and isinstance(item.get("b64_json"), str):
            return base64.b64decode(item["b64_json"])
    return None


def narrate(session: dict, action: str) -> dict:
    state = {
        "title": session.get("title"),
        "place": session.get("place"),
        "vitals": session.get("vitals"),
        "inventory": session.get("inventory"),
        "turns": session.get("turns") or [],
        "action": action,
        "has_plate": bool(session.get("image_response_id")),
    }
    body = post_model(
        "/responses",
        {
            "model": TEXT_MODEL,
            "instructions": INSTRUCTIONS,
            "input": json.dumps(state, ensure_ascii=False),
        },
        timeout=90,
    )
    parsed = parse_tale(output_text(body)) or {}
    vitals = session.get("vitals") or {}
    place = session.get("place") or {}
    health_max = as_int(parsed.get("health_max", vitals.get("health_max")), int(vitals.get("health_max") or 1), 1, 999)
    stamina_max = as_int(parsed.get("stamina_max", vitals.get("stamina_max")), int(vitals.get("stamina_max") or 1), 1, 999)
    narration = str(parsed.get("narration") or output_text(body) or "Nothing answers.").strip()
    return {
        "narration": narration,
        "place_name": str(parsed.get("place_name") or place.get("name") or "Here").strip(),
        "place_note": str(parsed.get("place_note") or place.get("note") or "").strip(),
        "health": as_int(parsed.get("health", vitals.get("health")), int(vitals.get("health") or 0), 0, health_max),
        "health_max": health_max,
        "stamina": as_int(parsed.get("stamina", vitals.get("stamina")), int(vitals.get("stamina") or 0), 0, stamina_max),
        "stamina_max": stamina_max,
        "inventory": normalize_items(parsed.get("inventory"), session.get("inventory") or []),
        "illustrate": bool(parsed.get("illustrate")),
        "image_prompt": str(parsed.get("image_prompt") or "").strip(),
        "image_edit": str(parsed.get("image_edit") or "").strip(),
    }


def illustrate(tale: dict, previous_id: str | None, same_place: bool) -> tuple[bytes | None, str | None]:
    if not tale["illustrate"]:
        return None, previous_id
    edit = tale["image_edit"]
    if previous_id and same_place and edit:
        prompt = f"{edit} {STYLE}"
        payload = {
            "model": IMAGE_MODEL,
            "previous_response_id": previous_id,
            "input": prompt,
        }
    else:
        scene = tale["image_prompt"] or tale["narration"]
        prompt = f"{scene} {STYLE}"
        payload = {"model": IMAGE_MODEL, "input": prompt}
    body = post_model("/responses", payload, timeout=150)
    picture = image_bytes(body)
    response_id = body.get("id") if isinstance(body.get("id"), str) else previous_id
    return picture, response_id


def act(payload: dict) -> dict:
    action = str(payload.get("action") or "").strip()
    if not action:
        raise MuseError("Say what you do.")
    tale = narrate(payload, action)
    place = payload.get("place") or {}
    previous_place = str(place.get("name") or "")
    same_place = tale["place_name"] == previous_place
    previous_id = payload.get("image_response_id")
    if not isinstance(previous_id, str) or not previous_id.startswith("resp_"):
        previous_id = None
    try:
        plate, image_id = illustrate(tale, previous_id, same_place)
    except MuseError:
        plate, image_id = None, previous_id
    return {
        "narration": tale["narration"],
        "place": {"name": tale["place_name"], "note": tale["place_note"]},
        "vitals": {
            "health": tale["health"],
            "health_max": tale["health_max"],
            "stamina": tale["stamina"],
            "stamina_max": tale["stamina_max"],
        },
        "inventory": tale["inventory"],
        "plate_base64": base64.b64encode(plate).decode("ascii") if plate else None,
        "image_response_id": image_id,
    }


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
        if self.path.split("?", 1)[0] != "/act":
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
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.shutdown()


if __name__ == "__main__":
    main()
