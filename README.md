# Folio

A Mac shell for text adventures. It reads like a terminal. The current beat can carry a picture, and the words on the shell change with the world.

## Tales

Folio opens on whatever is already in `sessions/`. Click a tale to resume it. The line at the bottom starts a new one from a single sentence. Command-N, Escape, or Folio in the title bar comes back to the list.

![The tale list. The Mill and The Skiff are on disk. The prompt asks for a place, a trouble, and who has it.](docs/ux/tales.png)

A new tale needs the engine. If it is not running, the sentence stays in the prompt and the list says so. The engine does not hang waiting for a connection.

## A tale in play

Every line, yours and the tale's, joins one log and moves up when the next line arrives. The newest picture stays in a pane that floats over the top of that log, so it does not scroll away.

While a reply is on the way, the prompt and the status line spin, the way a terminal does, and the word says `waiting`. A picture is drawn for the opening. After that, the next one waits a rolled number of actions, from one to five, and the roll happens again after each picture. A tale that never got one draws on the next look. While that plate is coming, the spinner says `painting`, and you can already read the beat.

The rail keeps a 16-bit portrait of you. It is drawn with the opening, and redrawn when your health, your place, or what you carry changes. The shell around it uses the same small dusk palette: hard frames, monospaced labels, and the story still set in a reading face.

When the tale already has pictures, the next plate is drawn with the last two as references. The prompt tells Muse those pictures are there to match the illustration style, and the setting only where the scene is still in that place. It then describes the tale and the new scene. The first plate of a tale has nothing to refer to, so it is drawn from the words alone.

Muse Spark thinks before it writes. Left alone it thinks at a high effort, which is why a short reply could sit there. Tale turns ask for `minimal`, the shortest pass it allows. The wait that remains is the API itself.

The rail keeps where you are, the one sentence of pressure, the two vitals, the open questions, and what you carry.

- Click an item to draft `examine …`.
- Click a question to draft `look into …`.
- Return sends the line. Shift-return starts another line. The up arrow recalls an earlier one.

![The Mill. A dusk plate of the mill house, Health and Stamina, two open threads, and a pack.](docs/ux/the-mill.png)

## The same shell, another world

Labels are part of the tale, not the app. The Skiff says Hull, Charge, Leaks, and Locker, and the prompt is "Your move."

![The Skiff. Hull 9/12, Charge 4/10, the last berth pressed, and a locker.](docs/ux/the-skiff.png)

The corner says `muse` while the engine is answering, `starting` while it boots, `sample tale` for The Mill offline, and `no engine` otherwise. The full model is `muse-spark-1.3-contributor`, on the shortest reasoning pass it allows. A turn is capped so it cannot think forever.

The rail says when the next picture is due. A picture stays on the beat that earned it, so later lines in the same place do not restart that count. Click the place name to draft `look around`. If health or stamina changes, the amount shows above the prompt. Threads, the pack, and the record scroll together under the portrait. The record lists the facts, the people, and the written look. Strike a fact with ×. Click a name to correct it. Click `look` to edit the written face and clothes. An edit made while a reply is on the way is kept. `step back`, or Shift-Command-Z, undoes the last exchange, record included, and still does so after you leave the tale and come back. A tale ends when every question is done and the reply includes a closing sentence. A quiet question still counts as unfinished. The prompt then closes on that line, and step back is the way into it again. While a picture is painting, the next line waits.

The corner tells you who is answering:

| Corner | What it means |
| --- | --- |
| `muse` | The engine is up. Turns and new tales go to Muse Spark. |
| `sample tale` | You are in The Mill and the engine is down. A local stand-in answers. |
| `no engine` | Any other tale, with the engine down. Your line stays in the log. The reply waits. |

An engine failure is a note above the prompt. It is not written into the tale.

## Run

```bash
make run
```

That opens the shell on `sessions/` in this repo. Opening Folio also starts the engine, using `withmeta` from your login shell. The app never reads `MODEL_API_KEY`. The corner says `starting` while that comes up, then `muse`. Quitting Folio, or closing the window, stops that engine. A program that is not this tale engine is left running.

You can still start the engine yourself:

```bash
withmeta python3 backend/app.py
```

`make engine` is the same command.

The narrator is `muse-spark-1.3-contributor`. Plates and the portrait are `muse-image-1.0`. The prose returns from `/act`. The picture is a later call to `/plate`, and the portrait is `/portrait`. The first plate also draws a reference sheet, the person and the home place on a plain ground, and keeps it. Later plates send that sheet, and the latest picture of the room only when the scene has not moved. Search stays off for that draw.

## What the engine keeps

The model proposes a change. The engine decides what is kept.

- Threads, facts, and people you did not mention stay. A fifth open thread is filed as quiet. A ninth person is ignored.
- Carried things stay unless the turn names them in `drop_items`.
- A turn may spend or restore health and stamina. It may not change their maximums.
- If the reply is raw JSON instead of narration, that blob is not shown.

`backend/flow.json` is read again on every turn. It holds the opening question and the rules: stay short, begin inside the trouble, refuse an action the facts forbid, press one thread at a time, and match the picture to the tale's period.

Each tale is a folder. `sessions/the-mill/tale.json` is the record: premise, voice, the shell's words, place, vitals, pack, threads, facts, cast, and pressure. Opening a tale does not rewrite that file. A save happens after a real turn.

## Cache

Each Muse call puts the standing rules first, then the tale card, then the finished transcript, and the live state last. The line you just typed is only in that last part, so it does not break the cached prefix. Play turns share `folio-narrator`, openings share `folio-opening`, and plates share `folio-image`, kept for up to 24 hours. A long transcript is counted before it is sent, and trimmed only if it crowds the context window. The engine logs `cached_tokens` and `input_tokens` for each response. The first turn of a prefix reports zero cached tokens. The next turn should cache most of the input.

The shell remembers for a few seconds whether the engine answered `/health`, so a turn does not pay for that check every time. A failure forgets the memory at once.
