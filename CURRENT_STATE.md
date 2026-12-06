# Current State

## Status
Playable five-mission prototype (Phases A–C) in Godot 4.6.2 / GDScript / GodotPhysics2D. Main scene `ui/main.tscn`. Live Web build in `docs/` (GitHub Pages).

## What exists
- **Campaign map**: five missions unlocked in sequence, with a vehicle thumbnail, Vehicle Timeline and the workshop. F1 developer mode unlocks everything and shows overlays (P pause, O step, [ ] time scale).
- **Workshop**: freehand/polygon drawing (concave OK), move/rotate/scale/vertex edit, circle eraser (splits and holes), duplicate/delete, undo/redo, wheels (size, driven, suspension), engine, materials, name/colour, hinges/powered hinges (key pairs 1/2, 3/4, 5/6, Q/E, Z/X)/springs (unlock after Mission 2), validation with reasons, COM and stats, history list.
- **Physics**: shell-model mass/COM/inertia, convex-decomposed concave collision, multi-body vehicles via hinge joints, groove+spring suspension, power-limited drivetrain, rolling resistance, braking, Cd-estimate drag, CCD at 120 Hz. Powered hinges are bounded servos with a 60 kJ battery, recharged by 10 % of engine power taken from the wheels.
- **Missions**: 1 Race (rival), 2 Supply Delivery (5 boxes), 3 Roadside Collection (6/8 objects), 4 Mountain (gravel, ice, gaps, fork, low overhang; 2/3 boxes), 5 Combined (24 s gate, load, collect, mountain, deliver; no workshop). Completion and optional ratings are shown separately.
- **Test lab**: wind tunnel (silhouette-shaped illustrative flow + estimate table), acceleration, top speed, incline, braking; latest vs previous comparison.
- **Persistence**: `user://save.json` holds the current design (drafts too), unlocks, bests, lab results, and history snapshots (completed missions only).
- **Presentation**: parallax sky/ridges/posts backdrop, earth-filled terrain, delivery flags.

## How to run
Open `project.godot` in Godot 4.6.2 and press F5, or play the Web build.
```
npm run import      # first time / after adding files
npm test            # 23 headless physics + data tests
npm run build:web   # -> docs/
```
Visual capture tool (windowed): `node tools/run-godot.js --path . -s res://tests/capture.gd -- <out_dir> [core|missions|lab|draw]`. It writes to the tool-local save under `.godot/tool-user/`.

## Known issues / limits
- Mission balance (time limits, gate deadline, object placement) has been checked by spawn tests and short scripted drives, not by full human playthroughs. Mission completion has not been played end to end for 2–5.
- Lab rough-terrain and cargo-loading tests are deferred. No structural failure. Aero is an estimate.
- Race: the rival has 8 % more power and 6 % more torque; the starter loses narrowly (about 19 m at 600 m).
- Overlapping panels each keep their own mass. The Web build is single-threaded.

## Next steps
1. Human playtest of Missions 2–5. Tune time limits, object placement, the dock height and the Mission 5 gate.
2. Cargo-loading and rough-terrain lab tests; force/traction vectors in developer mode.
3. Onboarding hints in the workshop (first-run tips for drawing and hinges).

## Delegated work
None in flight. Phase B was finished by Claude after the Codex run hit its usage limit.
