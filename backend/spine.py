"""The editable spine of a tale.

flow.json says how a premise becomes a tale, and what a turn is allowed to change.
Each tale folder is the deterministic record: labels, threads, facts, cast, pressure.
The model proposes a patch. This module decides what is kept.
"""

from __future__ import annotations

import json
import os
import random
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
    "refusal_hint": "If the facts forbid the action, refuse it in the narration. A refusal still changes one thing.",
    "card_hint": "Update a place card or a person card only when this turn changed it.",
    "ending_hint": "Set ending only when the trouble is finished.",
    "pace_hint": "Press one live thread. Do not resolve two in one turn.",
    "names_hint": "Do not invent a new named person unless the action demands it.",
    "opening_hint": "Begin inside the trouble. Carry two to four things. Open one to three threads.",
    "image_hint": "The picture matches this tale's period and materials. No text in the picture.",
    "max_open_threads": 4,
    "max_facts": 12,
    "max_cast": 8,
    "style": "Wide 16-bit pixel-art plate, limited palette, no readable text, no letters, no captions.",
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


_TALE_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{0,80}$")
_PLATE_BYTES = 8_000_000
_BUNDLED_PLATES = {"mill-dusk": ROOT / "Sources" / "Folio" / "Resources" / "mill-dusk.jpg"}


def recent_plate_paths(tale_id: str, folder: Path | None = None, limit: int = 2) -> list[Path]:
    """The last distinct plates on disk, older first. Used as style references."""
    if not isinstance(tale_id, str) or not _TALE_ID.fullmatch(tale_id) or limit <= 0:
        return []
    root = (folder or sessions_dir()).resolve()
    tale_dir = (root / tale_id).resolve()
    if root != tale_dir and root not in tale_dir.parents:
        return []
    tale = load_tale(tale_id, root)
    if not tale:
        return []
    ordered: list[Path] = []
    for turn in tale.get("turns") or []:
        if not isinstance(turn, dict):
            continue
        path = _plate_path(tale_dir, turn)
        if path is None or path.name in {"bible.img", "portrait.img"}:
            continue
        if path in ordered:
            ordered.remove(path)
        ordered.append(path)
    return ordered[-limit:]


def canon_plate(tale_id: str, filename: str) -> Path | None:
    """bible.img and portrait.img live beside the scene plates and are not scenes."""
    if filename not in {"bible.img", "portrait.img"}:
        return None
    if not isinstance(tale_id, str) or not _TALE_ID.fullmatch(tale_id):
        return None
    return sessions_dir() / tale_id / "plates" / filename


def _plate_path(tale_dir: Path, turn: dict) -> Path | None:
    rel = turn.get("plate_file")
    if isinstance(rel, str) and rel:
        relative = Path(rel)
        if not relative.is_absolute() and ".." not in relative.parts:
            candidate = (tale_dir / relative).resolve()
            root = tale_dir.resolve()
            try:
                inside = candidate == root or root in candidate.parents
                if inside and candidate.is_file() and candidate.stat().st_size <= _PLATE_BYTES:
                    return candidate
            except OSError:
                return None
    bundled = _BUNDLED_PLATES.get(str(turn.get("plate") or ""))
    if bundled is not None and bundled.is_file():
        return bundled.resolve()
    return None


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
            if not isinstance(value, str) or not value.strip():
                continue
            word = value.strip()
            if word.lower() in {key, key.replace("_", " ")}:
                continue
            labels[key] = word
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
        people.append(
            {
                "id": ident,
                "name": name,
                "note": str(item.get("note") or "").strip(),
                "look": str(item.get("look") or "").strip(),
                "want": str(item.get("want") or "").strip(),
                "last": str(item.get("last") or "").strip(),
            }
        )
    return people


def _places(raw) -> list[dict]:
    places = []
    if not isinstance(raw, list):
        return places
    for item in raw:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        ident = slug(str(item.get("id") or name))
        if not ident or not name:
            continue
        places.append(
            {
                "id": ident,
                "name": name,
                "light": str(item.get("light") or "").strip(),
                "materials": str(item.get("materials") or "").strip(),
                "fixed": str(item.get("fixed") or "").strip(),
            }
        )
    return places


def apply_place_card(existing: list, place_name: str, light: str, materials: str, fixed: str) -> list[dict]:
    """Empty fields leave the card. A new place keeps the cards of the places left behind."""
    cards = _places(existing)
    name = str(place_name or "").strip()
    if not name:
        return cards
    ident = slug(name)
    by_id = {card["id"]: dict(card) for card in cards}
    order = [card["id"] for card in cards]
    card = by_id.get(ident, {"id": ident, "name": name, "light": "", "materials": "", "fixed": ""})
    card["name"] = name
    if str(light or "").strip():
        card["light"] = str(light).strip()
    if str(materials or "").strip():
        card["materials"] = str(materials).strip()
    if str(fixed or "").strip():
        card["fixed"] = str(fixed).strip()
    if ident not in by_id:
        order.append(ident)
    by_id[ident] = card
    return [by_id[ident] for ident in order]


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
    previous = {thread["id"]: thread["status"] for thread in current}
    for update in updates or []:
        if not isinstance(update, dict):
            continue
        name = str(update.get("name") or "").strip()
        ident = slug(str(update.get("id") or name))
        if not ident:
            continue
        if ident not in by_id and name:
            for held_id, held in by_id.items():
                if held["name"].lower() == name.lower() or held_id == slug(name):
                    ident = held_id
                    break
        thread = by_id.get(ident, {"id": ident, "name": name or ident, "status": "open", "stake": ""})
        if name and ident not in by_id:
            thread["name"] = name
        elif name and thread["name"] == thread["id"]:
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
    newly_done = [
        ident for ident in order if by_id[ident]["status"] == "done" and previous.get(ident) != "done"
    ]
    for ident in newly_done[1:]:
        by_id[ident]["status"] = previous.get(ident, "open")
    pressed = [ident for ident in order if by_id[ident]["status"] == "pressed"]
    if len(pressed) > 1:
        keep = next((ident for ident in pressed if previous.get(ident) == "pressed"), pressed[0])
        for ident in pressed:
            if ident != keep:
                by_id[ident]["status"] = "open"
    return [by_id[ident] for ident in order]


def apply_facts(existing: list, new_facts, drop_facts, limit: int, settled: list | None = None) -> tuple[list[str], list[str]]:
    """The newest facts stay on the rail. The oldest move to settled, and are not deleted."""
    facts = _facts(existing)
    kept = _facts(settled)
    dropped = {str(fact).strip() for fact in (drop_facts or [])}
    facts = [fact for fact in facts if fact not in dropped]
    kept = [fact for fact in kept if fact not in dropped]
    for fact in _facts(new_facts):
        if fact not in facts and fact not in kept:
            facts.append(fact)
    while len(facts) > limit:
        kept.append(facts.pop(0))
    return facts, kept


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
        if ident not in by_id and name:
            for held_id, held in by_id.items():
                if held["name"].lower() == name.lower() or held_id == slug(name):
                    ident = held_id
                    break
        if ident not in by_id and len(by_id) >= limit:
            continue
        person = by_id.get(
            ident,
            {"id": ident, "name": name or ident, "note": "", "look": "", "want": "", "last": ""},
        )
        # A name already on the card stays. The player may have corrected it.
        if ident not in by_id and name:
            person["name"] = name
        for key in ("note", "look", "want", "last"):
            if str(update.get(key) or "").strip():
                person[key] = str(update[key]).strip()
        if ident not in by_id:
            order.append(ident)
        by_id[ident] = person
    return [by_id[ident] for ident in order]


def render_instructions(flow: dict, opening: bool) -> str:
    shape = """Reply with one JSON object and no other text.
{
  "narration": "at most 80 words, already in the scene, and not a question",
  "place_name": "the same place name until the player moves",
  "place_note": "a short qualifier, or empty to leave it",
  "health": "the number shown now, unless this turn changed it",
  "health_max": "unchanged",
  "stamina": "the number shown now, unless this turn changed it",
  "stamina_max": "unchanged",
  "item_updates": [{"id": "stable-id", "name": "Name", "detail": "one line", "note": null}],
  "drop_items": [],
  "thread_updates": [{"id": "stable-id", "name": "Name", "status": "open", "stake": "why it matters"}],
  "new_facts": [],
  "drop_facts": [],
  "cast_updates": [{"id": "stable-id", "name": "Name", "note": "one line", "look": "", "want": "", "last": ""}],
  "place_light": "",
  "place_materials": "",
  "place_fixed": "",
  "pressure": "one sentence, or empty to leave it",
  "ending": "",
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
  "health": 18,
  "health_max": 24,
  "stamina": 12,
  "stamina_max": 20,
  "inventory": [{"id": "", "name": "", "detail": "", "note": null}],
  "threads": [{"id": "", "name": "", "status": "open", "stake": ""}],
  "facts": [],
  "cast": [{"id": "", "name": "", "note": "", "look": "", "want": "", "last": ""}],
  "place_light": "",
  "place_materials": "",
  "place_fixed": "",
  "visual_lock": "face, build, clothes, and the home place, in visible words",
  "pressure": "",
  "narration": "the opening, already underway",
  "image_prompt": "the opening scene for a 16-bit painter, with no words in the picture"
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
            flow.get("card_hint") or "",
            flow.get("ending_hint") or "",
            flow.get("pace_hint") or "",
            flow.get("names_hint") or "",
            (flow.get("opening_hint") or "") if opening else "",
            flow.get("image_hint") or "",
            "Copy the current vital numbers unless this turn spent or restored them. Do not say a vital changed unless its number changed. Keep them inside their maximums."
            + ("" if opening else " Do not change the maximums. The words unchanged and the sample 0 and 1 are not a wound."),
            "Carried things stay until you change them. Use the id already under CARRIED. If it is used up, put that id in drop_items. Do not add a second item with the same name. An item you do not mention is still carried.",
            "Always fill image_prompt with the scene as it looks now. The shell draws the opening, then again after a short run of actions. illustrate is only a hint.",
            "image_edit is only the change when a plate of this same place already exists.",
            shape,
    ]
    return "\n".join(line for line in lines if line)


def stored_plate_gap(session: dict) -> int | None:
    gap = session.get("plate_gap")
    if isinstance(gap, bool):
        return None
    try:
        number = int(gap)
    except (TypeError, ValueError):
        return None
    if 1 <= number <= 5:
        return number
    return None


def roll_plate_gap() -> int:
    """How many player lines until the next picture. Rolled again after each one."""
    return random.randint(1, 5)


def actions_since_plate(session: dict) -> int:
    turns = session.get("turns") or []
    last = -1
    for index, turn in enumerate(turns):
        if isinstance(turn, dict) and (turn.get("plate") or turn.get("plate_file")):
            last = index
    count = 0
    for index, turn in enumerate(turns):
        if index <= last or not isinstance(turn, dict):
            continue
        if turn.get("kind") == "player" and str(turn.get("text") or "").strip():
            count += 1
    return count


def due_for_plate(session: dict, every: int = 5) -> bool:
    """The opening plate is separate. After that, the gap is a number from 1 to 5.

    The shell sends actions_since_plate, because the turns in the request do not
    carry picture files. A tale that has never had a plate still draws on the next action.
    """
    if "has_plate" in session and "actions_since_plate" in session:
        if not session.get("has_plate"):
            return True
        gap = stored_plate_gap(session) or every
        try:
            since = int(session.get("actions_since_plate"))
        except (TypeError, ValueError):
            since = 0
        return since >= max(1, gap)
    turns = session.get("turns") or []
    has_plate = bool(session.get("image_response_id")) or any(
        isinstance(turn, dict) and (turn.get("plate") or turn.get("plate_file"))
        for turn in turns
    )
    if not has_plate:
        return True
    gap = stored_plate_gap(session) or every
    return actions_since_plate(session) >= max(1, gap)


def character_mark(session: dict) -> str:
    """Changes when the portrait should. Health, place, pack, and the written look."""
    place = (session.get("place") or {}).get("name") or ""
    vitals = session.get("vitals") or {}
    items = ",".join(item["id"] for item in normalize_inventory(session.get("inventory"), []))
    lock = str(session.get("visual_lock") or "").strip()
    return f"{place}|{vitals.get('health')}|{items}|{lock}"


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
        + (
            [f"VISUAL LOCK\n{str(session.get('visual_lock') or '').strip()}"]
            if str(session.get("visual_lock") or "").strip()
            else []
        )
        + (
            ["SETTLED\n" + "\n".join(f"- {fact}" for fact in _facts(session.get("settled")))]
            if _facts(session.get("settled"))
            else []
        )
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
        lines.extend(_person_line(person) for person in people)
    else:
        lines.append("None yet.")
    if len(facts) >= int(flow["max_facts"]):
        lines.append("The live fact list is full. A new fact moves the oldest into settled.")
    lines.extend(scene_cards(session, action))
    lines.append(f"PRESSURE\n{session.get('pressure') or 'None.'}")
    if str(session.get("ending") or "").strip():
        lines.append(f"ENDING\n{session['ending']}")
    lines.append(f"ACTION\n{action}")
    return "\n".join(lines)


def scene_cards(session: dict, action: str) -> list[str]:
    """The current place, and only the people the scene actually names."""
    lines = []
    place = session.get("place") or {}
    name = str(place.get("name") or "")
    cards = _places(session.get("places"))
    current = next(
        (card for card in cards if card["id"] == slug(name) or card["name"].lower() == name.lower()),
        None,
    )
    if current and any(current[key] for key in ("light", "materials", "fixed")):
        lines.append("THIS PLACE")
        lines.append(f"light: {current['light'] or 'unchanged'}")
        lines.append(f"materials: {current['materials'] or 'unchanged'}")
        lines.append(f"fixed: {current['fixed'] or 'unchanged'}")
    blob = "\n".join(
        part
        for part in (
            action,
            name,
            str(place.get("note") or ""),
            _latest_narration(session),
        )
        if part
    ).lower()
    present = [person for person in _people(session.get("cast")) if _person_present(person, blob)]
    if present:
        lines.append("PRESENT")
        for person in present:
            bits = [person["name"]]
            if person["look"]:
                bits.append(f"look: {person['look']}")
            if person["want"]:
                bits.append(f"want: {person['want']}")
            if person["last"]:
                bits.append(f"last: {person['last']}")
            lines.append("- " + ". ".join(bits))
    return lines


def _person_line(person: dict) -> str:
    bits = [f"{person['id']}: {person['name']}"]
    if person.get("note"):
        bits.append(person["note"])
    if person.get("look"):
        bits.append(f"look: {person['look']}")
    if person.get("want"):
        bits.append(f"want: {person['want']}")
    if person.get("last"):
        bits.append(f"last: {person['last']}")
    return "- " + ". ".join(bits)


def _person_present(person: dict, blob: str) -> bool:
    name = person["name"].lower().strip()
    if len(name) < 2:
        return False
    return re.search(rf"(?<![a-z]){re.escape(name)}(?![a-z])", blob) is not None


def _latest_narration(session: dict) -> str:
    for turn in reversed(session.get("turns") or []):
        if isinstance(turn, dict) and turn.get("kind") != "player":
            return str(turn.get("text") or "")
    return ""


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
        if ident not in by_id and name:
            for held_id, held in by_id.items():
                if held["name"].lower() == name.lower() or held_id == slug(name):
                    ident = held_id
                    break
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
    proposed_name = str(parsed.get("place_name") or "").strip()
    if proposed_name and not _reworded_place(place.get("name") or "", proposed_name, session.get("places"), parsed):
        place["name"] = proposed_name
    if str(parsed.get("place_note") or "").strip():
        place["note"] = str(parsed["place_note"]).strip()
    updated["place"] = place
    vitals = dict(session.get("vitals") or {})
    # A turn may spend or restore. It may not quietly resize the scales.
    # The shape's sample 0 and 1 are not a wound.
    health_max = _bounded(vitals.get("health_max"), 1, 1, 999)
    stamina_max = _bounded(vitals.get("stamina_max"), 1, 1, 999)
    updated["vitals"] = {
        "health": _turn_vital(parsed, "health", "health_max", vitals.get("health"), health_max),
        "health_max": health_max,
        "stamina": _turn_vital(parsed, "stamina", "stamina_max", vitals.get("stamina"), stamina_max),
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
    updated["facts"], updated["settled"] = apply_facts(
        session.get("facts") or [],
        parsed.get("new_facts"),
        parsed.get("drop_facts"),
        int(flow["max_facts"]),
        session.get("settled") or [],
    )
    updated["cast"] = apply_cast(session.get("cast") or [], parsed.get("cast_updates"), int(flow["max_cast"]))
    place_name = str((updated.get("place") or {}).get("name") or "")
    updated["places"] = apply_place_card(
        session.get("places") or [],
        place_name,
        str(parsed.get("place_light") or ""),
        str(parsed.get("place_materials") or ""),
        str(parsed.get("place_fixed") or ""),
    )
    stored_lock = str(session.get("visual_lock") or "").strip()
    proposed_lock = str(parsed.get("visual_lock") or "").strip()
    updated["visual_lock"] = stored_lock or proposed_lock
    pressure = str(parsed.get("pressure") or "").strip()
    if pressure:
        updated["pressure"] = pressure
    ending, ended = _settle_ending(
        updated["threads"],
        str(parsed.get("ending") or "").strip(),
        str(updated.get("pressure") or "").strip(),
        bool(session.get("ended")),
        str(session.get("ending") or "").strip(),
    )
    updated["ending"] = ending
    updated["ended"] = ended
    return updated


def _turn_vital(parsed: dict, key: str, max_key: str, current, maximum: int) -> int:
    raw = parsed.get(key, current)
    if raw in (0, "0") and parsed.get(max_key) in (1, "1") and maximum != 1:
        raw = current
    try:
        fallback = int(current)
    except (TypeError, ValueError):
        fallback = 0
    return _bounded(raw, fallback, 0, maximum)


def _reworded_place(current: str, proposed: str, places, parsed: dict) -> bool:
    """A new wording with no new card is still the same place."""
    if not str(current).strip() or slug(proposed) == slug(current):
        return False
    known = set()
    for card in _places(places):
        known.add(card["id"])
        known.add(slug(card["name"]))
    if slug(proposed) in known:
        return False
    described = any(str(parsed.get(key) or "").strip() for key in ("place_light", "place_materials", "place_fixed"))
    return not described


def _settle_ending(threads: list, proposed: str, pressure: str, already: bool, previous: str) -> tuple[str, bool]:
    """End only when the model wrote an ending and every thread is done. Quiet is unfinished."""
    del pressure
    unfinished = any(thread.get("status") != "done" for thread in threads) if threads else True
    if unfinished or not proposed:
        if already:
            return previous, True
        return "", False
    return proposed, True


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
    pressed = [thread for thread in open_threads if thread["status"] == "pressed"]
    for thread in pressed[1:]:
        thread["status"] = "open"
    opening_facts, opening_settled = apply_facts([], parsed.get("facts"), [], int(flow["max_facts"]))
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
        "facts": opening_facts,
        "settled": opening_settled,
        "cast": apply_cast([], parsed.get("cast"), int(flow["max_cast"])),
        "pressure": str(parsed.get("pressure") or "").strip(),
        "places": apply_place_card(
            [],
            str(parsed.get("place_name") or "Here").strip(),
            str(parsed.get("place_light") or ""),
            str(parsed.get("place_materials") or ""),
            str(parsed.get("place_fixed") or ""),
        ),
        "visual_lock": str(parsed.get("visual_lock") or "").strip(),
        "ending": "",
        "ended": False,
        "plate_gap": roll_plate_gap(),
        "image_response_id": None,
        "turns": [],
        "narration": str(parsed.get("narration") or "").strip(),
        "image_prompt": str(parsed.get("image_prompt") or "").strip(),
    }
