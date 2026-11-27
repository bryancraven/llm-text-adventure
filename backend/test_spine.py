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

    print("spine ok")
    print(json.dumps({"opening_ask": flow["opening_ask"], "tales_on_disk": [item["id"] for item in spine.list_tales()]}, indent=2))


if __name__ == "__main__":
    main()
