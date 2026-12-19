# Here Be

Part of an experiment asking Claude Opus 5.5 which games *it* would like to design, this is one of 3 prototypes fully designed by Claude, including 'Lamplighter' and 'Here-Be'.

A deduction game about drawing the map of a megastructure from unreliable letters.
Design: Claude. Build: the user. Godot 4.7, GDScript.

- `data/world.json` — the true world (authored ground truth)
- `scripts/sim/` — simulation core: travelers plan on the player's map and walk the true world
- `tests/sim_test.gd` — headless solvability check:
  `godot --headless --path . -s tests/sim_test.gd`

Design doc lives in the claude.ai project ("Vibe Coding Game Experiment").

## Playing
Open `project.godot` in Godot 4.7 and press Play (F5).

## Tests
- `tests/sim_test.gd` plays the editions as a naive and a careful player and reports outcomes.
- `tests/letters_test.gd` prints every letter of a playthrough.
- `tests/ui_test.gd` drives the real desk scene from prologue to finale.
- `tests/screenshot.gd` renders the desk to /tmp (needs a display; on Linux use `xvfb-run`).
