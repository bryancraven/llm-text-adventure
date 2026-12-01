"""Startup and spine checks that do not call Muse."""

import json
import tempfile
from pathlib import Path

import spine


def main() -> None:
    flow = spine.load_flow()
    assert "place" in flow["opening_ask"].lower()

    with tempfile.TemporaryDirectory() as raw:
        folder = Path(raw)
        assert spine.list_tales(folder) == []

        mill = {
            "id": "the-mill",
            "title": "The Mill",
            "premise": "A still wheel and a map that lost its river.",
            "voice": "quiet",
            "labels": spine.DEFAULT_LABELS,
            "place": {"name": "The mill house", "note": "dusk"},
            "vitals": {"health": 18, "health_max": 24, "stamina": 11, "stamina_max": 20},
            "inventory": [],
            "threads": [
                {"id": "missing-river", "name": "The missing river", "status": "open", "stake": "The river was torn out."}
            ],
            "facts": ["The wheel is stopped."],
            "cast": [],
            "pressure": "Night has been sent for.",
            "turns": [{"kind": "narrator", "text": "The wheel is still."}],
        }
        spine.save_tale(mill, folder)
        found = spine.list_tales(folder)
        assert [item["id"] for item in found] == ["the-mill"], found

        skiff = {
            "id": "the-skiff",
            "title": "The Skiff",
            "premise": "A courier boat with one berth left.",
            "labels": {"condition": "Hull", "reserve": "Charge", "pack": "Locker", "threads": "Leaks", "prompt": "Your move.", "empty_pack": "The locker is empty."},
            "place": {"name": "The cabin", "note": "low power"},
            "vitals": {"health": 9, "health_max": 12, "stamina": 4, "stamina_max": 10},
            "threads": [{"id": "last-berth", "name": "The last berth", "status": "pressed", "stake": "The dock goes dark after this orbit."}],
            "facts": [],
            "cast": [{"id": "harbor", "name": "Harbor", "note": "Heard, not seen."}],
            "pressure": "The charge is already thin.",
            "turns": [{"kind": "narrator", "text": "The cabin ticks."}],
        }
        spine.save_tale(skiff, folder)
        assert {item["id"] for item in spine.list_tales(folder)} == {"the-mill", "the-skiff"}

        prompt = spine.render_turn_input(skiff, "look at the locker", flow)
        assert "Hull" in prompt
        assert "last-berth" in prompt
        assert "Harbor" in prompt
        assert "look at the locker" in prompt

        first = spine.turn_messages(skiff, "look at the locker", flow)
        changed = dict(skiff)
        changed["vitals"] = {"health": 1, "health_max": 12, "stamina": 4, "stamina_max": 10}
        changed["pressure"] = "The dock lamps are going out."
        changed["turns"] = list(skiff["turns"]) + [{"kind": "player", "text": "look at the locker"}]
        second = spine.turn_messages(changed, "climb", flow)
        assert first[0] == second[0]
        assert "Hull" in first[0]["content"]
        assert "last-berth" not in first[0]["content"]
        assert "look at the locker" in first[-1]["content"]
        assert all("climb" not in message["content"] for message in second[:-1])
        assert second[-2] == {"role": "user", "content": "look at the locker"}
        repeated = spine.turn_messages(changed, "look at the locker", flow)
        assert repeated[-2]["role"] == "assistant"
        assert "ACTION\nlook at the locker" in repeated[-1]["content"]

        patched = spine.apply_turn(
            mill,
            {
                "narration": "You climb.",
                "health": 99,
                "thread_updates": [
                    {"id": "the-wick", "name": "The trimmed wick", "status": "open", "stake": "Someone was here."}
                ],
                "new_facts": ["The stair complains."],
                "cast_updates": [{"id": "miller", "name": "The miller", "note": "Absent."}],
            },
            flow,
        )
        assert patched["vitals"]["health"] == 24
        assert {thread["id"] for thread in patched["threads"]} == {"missing-river", "the-wick"}
        assert "The wheel is stopped." in patched["facts"]
        assert "The stair complains." in patched["facts"]
        assert patched["cast"][0]["id"] == "miller"
        assert patched["pressure"] == "Night has been sent for."

        kept = spine.apply_inventory(
            [
                {"id": "lantern", "name": "Lantern", "detail": "old", "note": "lit"},
                {"id": "iron-key", "name": "Iron key", "detail": "cold", "note": None},
                {"id": "torn-map", "name": "Torn map", "detail": "torn", "note": None},
            ],
            [{"id": "lantern", "name": "Lantern", "detail": "The flame leans.", "note": "lit"}],
            ["torn-map"],
        )
        assert [item["id"] for item in kept] == ["lantern", "iron-key"]
        assert kept[0]["detail"] == "The flame leans."

        scaled = spine.apply_turn(
            {
                "place": {"name": "The cabin", "note": "drifting"},
                "vitals": {"health": 9, "health_max": 12, "stamina": 4, "stamina_max": 10},
                "inventory": [],
                "threads": [],
                "facts": [],
                "cast": [],
            },
            {"health": 8, "health_max": 2, "stamina_max": 3, "narration": "You wait."},
            flow,
        )
        assert scaled["vitals"]["health"] == 8
        assert scaled["vitals"]["health_max"] == 12
        assert scaled["vitals"]["stamina_max"] == 10
        assert "Begin inside the trouble" in spine.render_instructions(flow, opening=True)

        bare = {"turns": [{"kind": "player", "text": "look"}], "image_response_id": None}
        assert spine.due_for_plate(bare)
        plated = {
            "turns": [{"kind": "narrator", "text": "You arrive.", "plate": "mill-dusk"}]
            + [{"kind": "player", "text": f"act {n}"} for n in range(1, 5)],
            "image_response_id": None,
        }
        assert not spine.due_for_plate(plated)
        plated["turns"].append({"kind": "player", "text": "act 5"})
        assert spine.due_for_plate(plated)
        soon = {
            "has_plate": True,
            "actions_since_plate": 1,
            "plate_gap": 1,
            "turns": [{"kind": "narrator", "text": "You arrive.", "plate": "mill-dusk"}],
        }
        assert spine.due_for_plate(soon)
        soon["plate_gap"] = 3
        assert not spine.due_for_plate(soon)
        assert spine.roll_plate_gap() in {1, 2, 3, 4, 5}

        locked = spine.apply_turn(
            {"visual_lock": "a scar through the left brow", "place": {"name": "The mill house", "note": ""}, "places": []},
            {"visual_lock": "someone else", "place_light": "dusk", "place_materials": "wet timber", "place_fixed": "the stopped wheel"},
            flow,
        )
        assert locked["visual_lock"] == "a scar through the left brow"
        assert locked["places"][0]["light"] == "dusk"
        kept_card = spine.apply_turn(locked, {"place_name": "The mill house", "narration": "You wait."}, flow)
        assert kept_card["places"][0]["materials"] == "wet timber"
        named = spine.apply_turn(
            {"cast": [{"id": "miller", "name": "Mara", "note": "", "look": "flour on the cuffs", "want": "", "last": ""}]},
            {"cast_updates": [{"id": "miller", "name": "The miller", "look": "", "want": "the key"}]},
            flow,
        )
        assert named["cast"][0]["name"] == "Mara"
        assert named["cast"][0]["look"] == "flour on the cuffs"
        assert named["cast"][0]["want"] == "the key"
        closed = spine.apply_turn(
            {
                "ended": False,
                "ending": "",
                "pressure": "The wheel has to turn.",
                "threads": [{"id": "wheel", "name": "Will the wheel turn", "status": "pressed", "stake": "Night is here."}],
            },
            {
                "ending": "The wheel turns once, and the tale is done.",
                "thread_updates": [{"id": "wheel", "status": "done"}],
            },
            flow,
        )
        assert closed["ended"] is True
        assert closed["ending"].startswith("The wheel turns")
        early = spine.apply_turn(
            {
                "threads": [
                    {"id": "wheel", "name": "Will the wheel turn", "status": "pressed", "stake": "Night is here."},
                    {"id": "map", "name": "Where did the river go", "status": "open", "stake": "The tear was cut."},
                ]
            },
            {
                "ending": "Too soon.",
                "thread_updates": [
                    {"id": "wheel", "status": "done"},
                    {"id": "map", "status": "done"},
                    {"id": "gate", "name": "Who bars the gate", "status": "pressed", "stake": "The door."},
                ],
            },
            flow,
        )
        assert early["ended"] is False
        assert early["ending"] == ""
        assert sum(thread["status"] == "done" for thread in early["threads"]) == 1
        assert sum(thread["status"] == "pressed" for thread in early["threads"]) == 1
        full, settled = spine.apply_facts([f"fact {n}" for n in range(12)], ["a thirteenth"], [], 12)
        assert full[-1] == "a thirteenth"
        assert settled == ["fact 0"]
        assert "fact 0" not in full
        merged = spine.apply_cast(
            [{"id": "mara", "name": "Mara", "note": "", "look": "flour", "want": "", "last": ""}],
            [{"id": "the-miller", "name": "Mara", "want": "the key"}],
            8,
        )
        assert len(merged) == 1 and merged[0]["id"] == "mara" and merged[0]["want"] == "the key"
        same_room = spine.apply_turn(
            {
                "place": {"name": "The mill house", "note": ""},
                "places": [{"id": "the-mill-house", "name": "The mill house", "light": "dusk", "materials": "timber", "fixed": "the wheel"}],
            },
            {"place_name": "Inside the mill house"},
            flow,
        )
        assert same_room["place"]["name"] == "The mill house"
        quiet = spine.apply_turn(
            {
                "threads": [
                    {"id": "a", "name": "Will the wheel turn", "status": "pressed", "stake": "x"},
                    {"id": "b", "name": "Who trimmed the wick", "status": "quiet", "stake": "y"},
                ]
            },
            {"ending": "Done.", "thread_updates": [{"id": "a", "status": "done"}]},
            flow,
        )
        assert quiet["ended"] is False
        packed = spine.apply_inventory(
            [{"id": "bread", "name": "Half loaf", "detail": "rye", "note": None}],
            [{"id": "half-loaf", "name": "Half loaf", "detail": "a bite gone", "note": None}],
            [],
        )
        assert [item["id"] for item in packed] == ["bread"]
        assert packed[0]["detail"] == "a bite gone"
        untouched = spine.apply_turn(
            {"vitals": {"health": 18, "health_max": 24, "stamina": 11, "stamina_max": 20}, "visual_lock": ""},
            {"health": 0, "health_max": 1, "stamina": "unchanged", "visual_lock": "a scar through the left brow"},
            flow,
        )
        assert untouched["vitals"]["health"] == 18
        assert untouched["vitals"]["stamina"] == 11
        assert untouched["visual_lock"] == "a scar through the left brow"
        assert spine._labels({"prompt": "prompt", "condition": "Hull"})["prompt"] == "What do you do?"
        assert spine._labels({"prompt": "prompt", "condition": "Hull"})["condition"] == "Hull"
        present = spine.live_state(
            {
                "place": {"name": "The mill house", "note": "dusk"},
                "places": [{"id": "the-mill-house", "name": "The mill house", "light": "thin dusk", "materials": "timber", "fixed": "the wheel"}],
                "cast": [
                    {"id": "miller", "name": "Mara", "note": "", "look": "flour on the cuffs", "want": "the key", "last": ""},
                    {"id": "other", "name": "Hess", "note": "", "look": "a red coat", "want": "", "last": ""},
                ],
                "turns": [{"kind": "narrator", "text": "Mara is at the wheel."}],
                "labels": spine.DEFAULT_LABELS,
                "vitals": {},
                "inventory": [],
                "threads": [],
                "facts": [],
                "pressure": "",
            },
            "look at Mara",
            flow,
        )
        assert "flour on the cuffs" in present
        present_names = present.split("PRESENT", 1)[-1].split("PRESSURE", 1)[0]
        assert "Hess" not in present_names
        assert "a red coat" in present
        assert "thin dusk" in present
        assert not spine._person_present({"id": "lena", "name": "Lena Ward"}, "you cannot go toward the stair.")
        mark = spine.character_mark({"place": {"name": "Here"}, "vitals": {"health": 2, "stamina": 2}, "inventory": [], "visual_lock": "a"})
        moved = spine.character_mark({"place": {"name": "There"}, "vitals": {"health": 2, "stamina": 2}, "inventory": [], "visual_lock": "a"})
        winded = spine.character_mark({"place": {"name": "Here"}, "vitals": {"health": 2, "stamina": 9}, "inventory": [], "visual_lock": "a"})
        assert mark != moved
        assert mark == winded

        crowded = dict(mill)
        crowded["threads"] = [
            {"id": f"t{i}", "name": f"Thread {i}", "status": "open", "stake": "x"} for i in range(4)
        ]
        held = spine.apply_turn(
            crowded,
            {"thread_updates": [{"id": "extra", "name": "Extra", "status": "open", "stake": "too many"}]},
            flow,
        )
        extra = next(thread for thread in held["threads"] if thread["id"] == "extra")
        assert extra["status"] == "quiet"
        assert all(thread["status"] == "open" for thread in held["threads"] if thread["id"] != "extra")

        plates = folder / "box" / "plates"
        plates.mkdir(parents=True)
        older = plates / "older.img"
        newer = plates / "newer.img"
        again = plates / "again.img"
        older.write_bytes(b"\xff\xd8older")
        newer.write_bytes(b"RIFF____WEBP")
        again.write_bytes(b"\x89PNGagain")
        outside = folder / "secret.img"
        outside.write_bytes(b"nope")
        spine.save_tale(
            {
                "id": "box",
                "title": "Box",
                "turns": [
                    {"kind": "narrator", "text": "First.", "plate_file": "plates/older.img"},
                    {"kind": "narrator", "text": "Same.", "plate_file": "plates/older.img"},
                    {"kind": "narrator", "text": "Second.", "plate_file": "plates/newer.img"},
                    {"kind": "narrator", "text": "Third.", "plate_file": "plates/again.img"},
                    {"kind": "narrator", "text": "Out.", "plate_file": "../secret.img"},
                    {"kind": "narrator", "text": "Bundled.", "plate": "mill-dusk"},
                ],
            },
            folder,
        )
        found = spine.recent_plate_paths("box", folder)
        assert [path.name for path in found] == ["again.img", "mill-dusk.jpg"], [path.name for path in found]
        assert spine.recent_plate_paths("../box", folder) == []
        assert spine.recent_plate_paths("no-such", folder) == []

    import app

    brief = app.reference_input(
        "A lantern on the mill table, the wheel stopped outside.",
        "Quiet, second person.\nOutside the mill, by the stopped wheel",
        True,
        [("sheet", b"\xff\xd8one"), ("room", b"RIFF____WEBP")],
    )
    text = "\n".join(part["text"] for part in brief[0]["content"] if part["type"] == "input_text")
    images = [part for part in brief[0]["content"] if part["type"] == "input_image"]
    assert len(images) == 2
    assert images[0]["image_url"].startswith("data:image/jpeg;base64,")
    assert images[1]["image_url"].startswith("data:image/webp;base64,")
    assert "reference sheet" in text
    assert "the room" in text
    assert "16-bit" in text
    assert "same place" in text
    assert "A lantern on the mill table" in text
    assert "Outside the mill" in text
    assert "Do not copy" in text
    assert "face" in app.bible_prompt("a scar through the left brow", "a mill at dusk").lower()
    assert "same person" in app.portrait_prompt("a scar", "the mill", "hurt", True).lower()
    moved = app.scene_context("The road past the mill.", "A period tale.", False, True)
    assert "may have left the place" in moved
    assert "The road past the mill." in moved

    print("spine ok")
    print(json.dumps({"opening_ask": flow["opening_ask"], "tales_on_disk": [item["id"] for item in spine.list_tales()]}, indent=2))


if __name__ == "__main__":
    main()
