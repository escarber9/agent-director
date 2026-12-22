---
name: guardar-progreso
description: Saves progress in PLAN.md (phase map) and PROGRESO.md (current phase) so work can resume in a new session. Use it when starting a long job (create PLAN.md), when finishing a phase or important task, when the 5-hour limit passes 80%, or when the user types /guardar-progreso. When a new session starts with "continue" ("continúa"), read PLAN.md and PROGRESO.md.
---

# Save progress

Two files in the project root. Neither contains pasted code. The file names PLAN.md and PROGRESO.md stay as they are.

## PLAN.md — the map (long jobs only)
Written once at the start. Afterwards only tick boxes or adjust phases.

```
# Plan: <name of the job>

Goal: <one line>

- [x] Phase 1: <name> — <one line>
- [ ] Phase 2: <name> — <one line>   ← current
- [ ] Phase 3: <name> — <one line>
```

Each phase must fit in a single session. If a phase is large, split it.

## PROGRESO.md — the current phase (always short, max ~15 lines)
Replaced entirely each time.

```
# Progress — <date and time>

Current phase: <number and name>

## Done in this phase
- ...

## Left in this phase
- ...

## Key files
- path/file — what for

## Next step
<the first thing to do when resuming>
```

## When finishing a phase
1. Tick the box in PLAN.md and move "← current" to the next one.
2. Replace PROGRESO.md with the new (empty) phase.
3. Make a git commit: `Phase N: <name>`.
4. If PLAN.md goes over ~15 phases, move the finished phases to HISTORIAL.md (one line each) and leave in PLAN.md only a single line "Phases 1-N finished: see HISTORIAL.md". HISTORIAL.md is not read when resuming.
5. If the project has no remote (`git remote -v` empty), remind the user in one line that it is worth pushing it to a private GitHub repo as a backup. Never push unless asked.
6. Tell the user in one line that the phase was saved. Only suggest opening a new session if the chat memory passes ~80% of the compaction limit (or if it was saved because of the 5-hour limit); otherwise continue in this chat.

## During the 5-hour limit pause
Save only the essentials: PLAN.md / PROGRESO.md and the commit. Leave everything else (moving phases to HISTORIAL.md, other files, checks) for later.

## When resuming
If the user opens a new session and says "continue" ("continúa"), read PLAN.md and PROGRESO.md, and go on from "Next step" without re-exploring the whole project. Work only on the current phase.

Write your report in the same language as the request you received.
