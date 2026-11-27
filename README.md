# Folio

A Mac shell for text adventures. It reads like a terminal. The current beat can carry a picture, and the words on the shell change with the world.

## Tales

Folio opens on whatever is already in `sessions/`. Click a tale to resume it. The line at the bottom starts a new one from a single sentence. Command-N, or Folio in the title bar, comes back here.

![The tale list. The Mill and The Skiff are on disk. The prompt asks for a place, a trouble, and who has it.](docs/ux/tales.png)

## A tale in play

The log stays above the current beat. The words arrive first. If the turn needs a picture, the marker says `painting` until the plate is ready. The rail keeps where you are, the pressure, the two vitals, the open questions, and what you carry. Click an item to draft `examine …`. Click a question to draft `look into …`. Return sends the line. Escape, or Folio in the title bar, goes back to the list.

![The Mill. A dusk plate of the mill house, Health and Stamina, two open threads, and a pack.](docs/ux/the-mill.png)

## The same shell, another world

Labels are part of the tale, not the app. The Skiff says Hull, Charge, Leaks, and Locker, and the prompt is "Your move."

![The Skiff. Hull 9/12, Charge 4/10, the last berth pressed, and a locker.](docs/ux/the-skiff.png)

On The Mill, with the engine down, the corner says `sample tale` and a local stand-in answers. On any other tale the corner says `no engine`: your line stays in the log, and the reply waits. A new tale needs the engine too. When it is up, the corner reads `muse-spark-1.3-contributor`.

## Run

```bash
make run
```

That opens the shell on `sessions/` in this repo. For a model:

```bash
withmeta python3 backend/app.py
```

`make engine` is the same command. The key stays in that process. The app never reads `MODEL_API_KEY`. Plates come from `muse-image-1.0`.

Each Muse call puts the standing rules first, then the tale card, then the transcript, and the live state last. That is the prefix Meta caches. Play turns share the cache key `folio-narrator`, openings share `folio-opening`, and plates share `folio-image`, kept for up to 24 hours. A long transcript is counted before it is sent, and trimmed only if it crowds the context window.

## What you can edit

`backend/flow.json` is read again on every turn. It holds the opening question and the rules for threads, facts, and cast.

Each tale is a folder. `sessions/the-mill/tale.json` is the record: premise, voice, the shell's words, place, vitals, pack, threads, facts, cast, and one sentence of pressure. The model proposes a change. The engine keeps a thread the model forgot to mention, clamps the vitals, and will not add a ninth person.
