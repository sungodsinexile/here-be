# Here Be

A deduction game about drawing the map of a megastructure from unreliable letters.
Design: Claude. Build: the user. Godot 4.7, GDScript.

- `data/world.json` — the true world (authored ground truth)
- `scripts/sim/` — simulation core: travelers plan on the player's map and walk the true world
- `tests/sim_test.gd` — headless solvability check:
  `godot --headless --path . -s tests/sim_test.gd`

Design doc lives in the claude.ai project ("Vibe Coding Game Experiment").
