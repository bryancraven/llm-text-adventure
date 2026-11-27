"""The editable spine of a tale.

flow.json says how a premise becomes a tale, and what a turn is allowed to change.
Each tale folder is the deterministic record: labels, threads, facts, cast, pressure.
The model proposes a patch. This module decides what is kept.
"""

from __future__ import annotations

import json
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FLOW_PATH = Path(__file__).resolve().parent / "flow.json"
STATUSES = {"open", "pressed", "quiet", "done"}

DEFAULT_FLOW = {
    "opening_ask": "A place, a trouble, and who has it.",
    "voice_hint": "Second person, concrete, short.",
    "label_hint": "Name the shell in this world's words.",
    "thread_hint": "A thread is a live question with a stake.",
    "fact_hint": "A fact is now true. Do not contradict the list.",
    "cast_hint": "Do not rename people who already exist.",
    "pressure_hint": "One sentence of what is tightening.",
    "prose_hint": "Narration is short, second person, and already in the scene.",
    "refusal_hint": "If the facts forbid the action, refuse it in the narration.",
    "pace_hint": "Press one live thread. Do not resolve two in one turn.",
    "names_hint": "Do not invent a new named person unless the action demands it.",
    "opening_hint": "Begin inside the trouble. Carry two to four things. Open one to three threads.",
    "image_hint": "The picture matches this tale's period and materials. No text in the picture.",
    "max_open_threads": 4,
    "max_facts": 12,
    "max_cast": 8,
    "style": "Wide illustrated-novel plate, no readable text, no letters, no captions.",
}

DEFAULT_LABELS = {
    "condition": "Health",
    "reserve": "Stamina",
    "pack": "Pack",
    "threads": "Open",
    "prompt": "What do you do?",
    "empty_pack": "You are carrying nothing.",
}


def sessions_dir() -> Path:
    override = os.environ.get("FOLIO_SESSIONS", "").strip()
    path = Path(override) if override else ROOT / "sessions"
    path.mkdir(parents=True, exist_ok=True)
    return path


def load_flow() -> dict:
    flow = dict(DEFAULT_FLOW)
    try:
        found = json.loads(FLOW_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return flow
    if isinstance(found, dict):
        flow.update({key: value for key, value in found.items() if value not in (None, "")})
    return flow


def slug(text: str) -> str:
    cleaned = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    return (cleaned[:40] or "tale")


def unique_id(title: str) -> str:
    base = slug(title)
    folder = sessions_dir()
    candidate = base
    number = 2
    while (folder / candidate).exists():
        candidate = f"{base}-{number}"
        number += 1
    return candidate


def list_tales(folder: Path | None = None) -> list[dict]:
    root = folder or sessions_dir()
    found = []
    if not root.exists():
        return found
    for tale_path in root.glob("*/tale.json"):
        try:
            tale = json.loads(tale_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(tale, dict):
            continue
        turns = tale.get("turns") or []
        last = ""
        if turns and isinstance(turns[-1], dict):
            last = str(turns[-1].get("text") or "")
        place = tale.get("place") or {}
        found.append(
            {
                "id": tale.get("id") or tale_path.parent.name,
                "title": tale.get("title") or tale_path.parent.name,
                "place": place.get("name") or "",
                "note": place.get("note") or "",
                "last_line": last,
                "mtime": tale_path.stat().st_mtime,
            }
        )
    found.sort(key=lambda item: item["mtime"], reverse=True)
    return found


def load_tale(tale_id: str, folder: Path | None = None) -> dict | None:
    path = (folder or sessions_dir()) / tale_id / "tale.json"
    try:
        tale = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return tale if isinstance(tale, dict) else None


def save_tale(tale: dict, folder: Path | None = None) -> Path:
    root = folder or sessions_dir()
    tale_id = str(tale.get("id") or unique_id(str(tale.get("title") or "tale")))
    tale["id"] = tale_id
    destination = root / tale_id
    destination.mkdir(parents=True, exist_ok=True)
    stored = {key: value for key, value in tale.items() if key != "plate_base64"}
    path = destination / "tale.json"
    path.write_text(json.dumps(stored, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return path


def _labels(raw) -> dict:
    labels = dict(DEFAULT_LABELS)
    if isinstance(raw, dict):
        for key in labels:
            value = raw.get(key)
            if isinstance(value, str) and value.strip():
                labels[key] = value.strip()
    return labels


def _threads(raw) -> list[dict]:
    threads = []
    if not isinstance(raw, list):
        return threads
    for item in raw:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        ident = slug(str(item.get("id") or name))
        if not ident or not name:
            continue
        status = str(item.get("status") or "open").strip().lower()
        threads.append(
            {
                "id": ident,
                "name": name,
                "status": status if status in STATUSES else "open",
                "stake": str(item.get("stake") or "").strip(),
            }
        )
    return threads


def _people(raw) -> list[dict]:
    people = []
    if not isinstance(raw, list):
        return people
    for item in raw:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        ident = slug(str(item.get("id") or name))
        if not ident or not name:
            continue
        people.append({"id": ident, "name": name, "note": str(item.get("note") or "").strip()})
    return people


def normalize_inventory(raw, fallback: list) -> list:
    if not isinstance(raw, list):
        return fallback
    items = []
    for item in raw:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        if not name:
            continue
        ident = slug(str(item.get("id") or name))
        note = item.get("note")
        note = str(note).strip() if note not in (None, "") else None
        items.append(
            {
                "id": ident or slug(name),
                "name": name,
                "detail": str(item.get("detail") or "").strip(),
                "note": note,
            }
        )
    return items or fallback


def _facts(raw) -> list[str]:
    if not isinstance(raw, list):
        return []
    facts = []
    for fact in raw:
        text = str(fact).strip()
        if text and text not in facts:
            facts.append(text)
    return facts


def apply_threads(existing: list, updates, max_open: int) -> list[dict]:
    current = _threads(existing)
    by_id = {thread["id"]: dict(thread) for thread in current}
    order = [thread["id"] for thread in current]
    for update in updates or []:
        if not isinstance(update, dict):
            continue
        name = str(update.get("name") or "").strip()
        ident = slug(str(update.get("id") or name))
        if not ident:
            continue
        thread = by_id.get(ident, {"id": ident, "name": name or ident, "status": "open", "stake": ""})
        if name:
            thread["name"] = name
        if str(update.get("stake") or "").strip():
            thread["stake"] = str(update["stake"]).strip()
        status = str(update.get("status") or thread.get("status") or "open").strip().lower()
        thread["status"] = status if status in STATUSES else thread["status"]
        if ident not in by_id:
            open_count = sum(1 for item in by_id.values() if item["status"] in {"open", "pressed"})
            if thread["status"] in {"open", "pressed"} and open_count >= max_open:
                thread["status"] = "quiet"
            order.append(ident)
        by_id[ident] = thread
    return [by_id[ident] for ident in order]


def apply_facts(existing: list, new_facts, drop_facts, limit: int) -> list[str]:
    facts = _facts(existing)
    dropped = {str(fact).strip() for fact in (drop_facts or [])}
    facts = [fact for fact in facts if fact not in dropped]
    for fact in _facts(new_facts):
        if fact not in facts:
            facts.append(fact)
    if len(facts) > limit:
        facts = facts[-limit:]
    return facts


def apply_cast(existing: list, updates, limit: int) -> list[dict]:
    current = _people(existing)
    by_id = {person["id"]: dict(person) for person in current}
    order = [person["id"] for person in current]
    for update in updates or []:
        if not isinstance(update, dict):
            continue
        name = str(update.get("name") or "").strip()
        ident = slug(str(update.get("id") or name))
        if not ident:
            continue
        if ident not in by_id and len(by_id) >= limit:
            continue
        person = by_id.get(ident, {"id": ident, "name": name or ident, "note": ""})
        if name:
            person["name"] = name
        if "note" in update and str(update.get("note") or "").strip():
            person["note"] = str(update["note"]).strip()
        if ident not in by_id:
            order.append(ident)
        by_id[ident] = person
    return [by_id[ident] for ident in order]


def render_instructions(flow: dict, opening: bool) -> str:
    shape = """Reply with one JSON object and no other text.
{
  "narration": "one or two short paragraphs",
  "place_name": "where the player is",
  "place_note": "a short qualifier",
  "health": 0,
  "health_max": 1,
  "stamina": 0,
  "stamina_max": 1,
  "item_updates": [{"id": "stable-id", "name": "Name", "detail": "one line", "note": null}],
  "drop_items": [],
  "thread_updates": [{"id": "stable-id", "name": "Name", "status": "open", "stake": "why it matters"}],
  "new_facts": [],
  "drop_facts": [],
  "cast_updates": [{"id": "stable-id", "name": "Name", "note": "one line"}],
  "pressure": "one sentence, or empty to leave it",
  "illustrate": false,
  "image_prompt": "",
  "image_edit": ""
}"""
    if opening:
        shape = """Reply with one JSON object and no other text.
{
  "title": "short title",
  "voice": "how the prose should sound",
  "labels": {"condition": "", "reserve": "", "pack": "", "threads": "", "prompt": "", "empty_pack": ""},
  "place_name": "",
  "place_note": "",
  "health": 0,
  "health_max": 1,
  "stamina": 0,
  "stamina_max": 1,
  "inventory": [{"id": "", "name": "", "detail": "", "note": null}],
  "threads": [{"id": "", "name": "", "status": "open", "stake": ""}],
  "facts": [],
  "cast": [{"id": "", "name": "", "note": ""}],
  "pressure": "",
  "narration": "the opening, already underway",
  "image_prompt": "the opening scene for a painter, with no words in the picture"
}"""
    lines = [
            "You are the narrator of a text adventure in a reading shell.",
            "The shell already shows place, the two vitals, what is carried, and the open threads. Do not recite them as a list.",
            flow["voice_hint"],
            flow["label_hint"] if opening else "Keep the shell's words. Do not rename them on an ordinary turn.",
            flow["thread_hint"],
            flow["fact_hint"],
            flow["cast_hint"],
            flow["pressure_hint"],
            flow.get("prose_hint") or "",
            flow.get("refusal_hint") or "",
            flow.get("pace_hint") or "",
            flow.get("names_hint") or "",
            (flow.get("opening_hint") or "") if opening else "",
            flow.get("image_hint") or "",
            "Change the vitals only when the action spends or restores them, and keep them inside their maximums."
            + ("" if opening else " Do not change the maximums."),
            "Carried things stay until you change them. item_updates adds or revises. drop_items removes by id. An item you do not mention is still carried.",
            "Always fill image_prompt with the scene as it looks now. The shell draws the opening, and then every fifth action. illustrate is only a hint.",
            "image_edit is only the change when a plate of this same place already exists.",
            shape,
    ]
    return "\n".join(line for line in lines if line)


def due_for_plate(session: dict, every: int = 5) -> bool:
    """The opening plate is separate. After that, draw on every fifth player action.

    A tale that has never had a plate still draws on the next action.
    """
    turns = session.get("turns") or []
    has_plate = bool(session.get("image_response_id")) or any(
        isinstance(turn, dict) and (turn.get("plate") or turn.get("plate_file"))
        for turn in turns
    )
    if not has_plate:
        return True
    player_turns = sum(
        1
        for turn in turns
        if isinstance(turn, dict) and turn.get("kind") == "player" and str(turn.get("text") or "").strip()
    )
    return player_turns > 0 and player_turns % every == 0


def tale_card(session: dict, flow: dict) -> str:
    """Stable for the life of a tale. This is the cached prefix after the instructions."""
    labels = _labels(session.get("labels"))
    return "\n".join(
        [
            f"PREMISE\n{session.get('premise') or ''}".rstrip(),
            f"VOICE\n{session.get('voice') or flow['voice_hint']}",
            "SHELL WORDS",
            f"condition: {labels['condition']}",
            f"reserve: {labels['reserve']}",
            f"pack: {labels['pack']}",
            f"threads: {labels['threads']}",
            f"prompt: {labels['prompt']}",
        ]
    )


def live_state(session: dict, action: str, flow: dict) -> str:
    """Changes every turn, so it is the last message and does not break the prefix."""
    labels = _labels(session.get("labels"))
    place = session.get("place") or {}
    vitals = session.get("vitals") or {}
    lines = [
        f"PLACE\n{place.get('name') or 'Here'}\n{place.get('note') or ''}".rstrip(),
        (
            f"VITALS\n{labels['condition']} {vitals.get('health')}/{vitals.get('health_max')}\n"
            f"{labels['reserve']} {vitals.get('stamina')}/{vitals.get('stamina_max')}"
        ),
        "CARRIED",
    ]
    carried = session.get("inventory") or []
    if not carried:
        lines.append(labels["empty_pack"])
    for item in carried:
        if not isinstance(item, dict):
            continue
        note = f" ({item['note']})" if item.get("note") else ""
        lines.append(f"- {item.get('name')}{note}: {item.get('detail') or ''}".rstrip())
    lines.append(labels["threads"].upper())
    threads = _threads(session.get("threads"))
    if not threads:
        lines.append("None yet.")
    for thread in threads:
        lines.append(f"- {thread['id']} [{thread['status']}] {thread['name']}: {thread['stake']}")
    open_count = sum(1 for thread in threads if thread["status"] in {"open", "pressed"})
    lines.append(f"Open and pressed: {open_count}. Cap: {int(flow['max_open_threads'])}.")
    lines.append("FACTS")
    facts = _facts(session.get("facts"))
    lines.extend(f"- {fact}" for fact in facts) if facts else lines.append("None yet.")
    lines.append("CAST")
    people = _people(session.get("cast"))
    if people:
        lines.extend(f"- {person['id']}: {person['name']}. {person['note']}".rstrip() for person in people)
    else:
        lines.append("None yet.")
    lines.append(f"PRESSURE\n{session.get('pressure') or 'None.'}")
    lines.append(f"ACTION\n{action}")
    return "\n".join(lines)


def turn_messages(session: dict, action: str, flow: dict, turns: list | None = None) -> list[dict]:
    """Prefix order is instructions, then this list.

    The tale card and the transcript are append-only. The live state is last,
    so a change in health or the action does not invalidate the earlier tokens.
    """
    messages = [{"role": "user", "content": tale_card(session, flow)}]
    source = list(session.get("turns") or [] if turns is None else turns)
    # The line just typed is the ACTION below. Leaving it out of the transcript
    # keeps the cached prefix on completed turns only.
    if (
        source
        and isinstance(source[-1], dict)
        and source[-1].get("kind") == "player"
        and str(source[-1].get("text") or "").strip() == action.strip()
    ):
        source = source[:-1]
    for turn in source:
        if not isinstance(turn, dict):
            continue
        text = str(turn.get("text") or "").strip()
        if not text:
            continue
        role = "user" if turn.get("kind") == "player" else "assistant"
        messages.append({"role": role, "content": text})
    messages.append({"role": "user", "content": live_state(session, action, flow)})
    return messages


def render_turn_input(session: dict, action: str, flow: dict) -> str:
    return "\n".join(message["content"] for message in turn_messages(session, action, flow))


def apply_inventory(existing: list, updates, drops) -> list:
    """Omitted items stay. drop_items is the only way out of the pack."""
    items = normalize_inventory(existing, [])
    by_id = {item["id"]: dict(item) for item in items}
    order = [item["id"] for item in items]
    dropped = {slug(str(item)) for item in (drops or []) if str(item).strip()}
    for update in updates or []:
        if not isinstance(update, dict):
            continue
        name = str(update.get("name") or "").strip()
        ident = slug(str(update.get("id") or name))
        if not ident or ident in dropped:
            continue
        item = by_id.get(ident, {"id": ident, "name": name or ident, "detail": "", "note": None})
        if name:
            item["name"] = name
        if str(update.get("detail") or "").strip():
            item["detail"] = str(update["detail"]).strip()
        if "note" in update:
            note = update.get("note")
            item["note"] = str(note).strip() if note not in (None, "") else None
        if ident not in by_id:
            order.append(ident)
        by_id[ident] = item
    return [by_id[ident] for ident in order if ident not in dropped]


def apply_turn(session: dict, parsed: dict, flow: dict) -> dict:
    updated = dict(session)
    place = dict(session.get("place") or {})
    if str(parsed.get("place_name") or "").strip():
        place["name"] = str(parsed["place_name"]).strip()
    if str(parsed.get("place_note") or "").strip():
        place["note"] = str(parsed["place_note"]).strip()
    updated["place"] = place
    vitals = dict(session.get("vitals") or {})
    # A turn may spend or restore. It may not quietly resize the scales.
    health_max = _bounded(vitals.get("health_max"), 1, 1, 999)
    stamina_max = _bounded(vitals.get("stamina_max"), 1, 1, 999)
    updated["vitals"] = {
        "health": _bounded(parsed.get("health", vitals.get("health")), int(vitals.get("health") or 0), 0, health_max),
        "health_max": health_max,
        "stamina": _bounded(parsed.get("stamina", vitals.get("stamina")), int(vitals.get("stamina") or 0), 0, stamina_max),
        "stamina_max": stamina_max,
    }
    updates = parsed.get("item_updates")
    if not isinstance(updates, list):
        updates = parsed.get("inventory") if isinstance(parsed.get("inventory"), list) else []
    updated["inventory"] = apply_inventory(session.get("inventory") or [], updates, parsed.get("drop_items"))
    updated["threads"] = apply_threads(
        session.get("threads") or [],
        parsed.get("thread_updates"),
        int(flow["max_open_threads"]),
    )
    updated["facts"] = apply_facts(
        session.get("facts") or [],
        parsed.get("new_facts"),
        parsed.get("drop_facts"),
        int(flow["max_facts"]),
    )
    updated["cast"] = apply_cast(session.get("cast") or [], parsed.get("cast_updates"), int(flow["max_cast"]))
    pressure = str(parsed.get("pressure") or "").strip()
    if pressure:
        updated["pressure"] = pressure
    return updated


def _bounded(value, fallback: int, low: int, high: int) -> int:
    try:
        number = int(value)
    except (TypeError, ValueError):
        number = fallback
    return max(low, min(high, number))


def session_from_opening(premise: str, parsed: dict, flow: dict) -> dict:
    title = str(parsed.get("title") or premise).strip()[:80] or "Untitled"
    vitals_in = {
        "health_max": parsed.get("health_max") or 20,
        "stamina_max": parsed.get("stamina_max") or 20,
    }
    health_max = _bounded(vitals_in["health_max"], 20, 1, 999)
    stamina_max = _bounded(vitals_in["stamina_max"], 20, 1, 999)
    threads = _threads(parsed.get("threads"))
    open_threads = []
    for thread in threads:
        if thread["status"] in {"open", "pressed"} and sum(
            1 for item in open_threads if item["status"] in {"open", "pressed"}
        ) >= int(flow["max_open_threads"]):
            thread = dict(thread)
            thread["status"] = "quiet"
        open_threads.append(thread)
    return {
        "id": unique_id(title),
        "title": title,
        "premise": premise.strip(),
        "voice": str(parsed.get("voice") or "").strip() or flow["voice_hint"],
        "labels": _labels(parsed.get("labels")),
        "place": {
            "name": str(parsed.get("place_name") or "Here").strip(),
            "note": str(parsed.get("place_note") or "").strip(),
        },
        "vitals": {
            "health": _bounded(parsed.get("health"), health_max, 0, health_max),
            "health_max": health_max,
            "stamina": _bounded(parsed.get("stamina"), stamina_max, 0, stamina_max),
            "stamina_max": stamina_max,
        },
        "inventory": normalize_inventory(parsed.get("inventory"), []),
        "threads": open_threads,
        "facts": apply_facts([], parsed.get("facts"), [], int(flow["max_facts"])),
        "cast": apply_cast([], parsed.get("cast"), int(flow["max_cast"])),
        "pressure": str(parsed.get("pressure") or "").strip(),
        "image_response_id": None,
        "turns": [],
        "narration": str(parsed.get("narration") or "").strip(),
        "image_prompt": str(parsed.get("image_prompt") or "").strip(),
    }
