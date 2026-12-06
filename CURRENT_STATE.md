# Current State

## Status
Phase A foundation implemented in Godot 4.6.2 / GDScript / GodotPhysics2D. Main scene: `ui/main.tscn`.

## What exists
- Campaign map, persistent wooden starter cart, and Mission 1: an 800 m race against a fixed design built with the same vehicle physics. Winning unlocks the Mission 2 checkpoint; Missions 2–5 are previews only.
- Workshop: blueprint grid, freehand/polygon tools, move/rotate/scale, vertex editing, circle erasing with splits/interior holes, duplicate/delete, undo/redo, material/name/color controls, wheel/engine properties, validity feedback, COM/stats, and loadable history.
- JSON-only vehicle data, connectivity/mount validation, shell mass/COM/inertia, true concave collision decomposition, circle wheels with groove/spring suspension, power-limited drivetrain, friction, braking, rolling resistance, drag and CCD at 120 Hz.
- Drive HUD and follow/zoom camera; pause/restart/workshop flow. F1 enables overlays and all previews, P pauses, O steps, brackets change time scale.
- Instrumented acceleration/100 m and top speed tests, previous-version comparisons, estimated wind tunnel table and illustrative airflow.
- Atomic `user://save.json`, including invalid workshop drafts, mission bests/unlocks, lab results and append-only history. Loading an old design retains later snapshots.
- Single-threaded Web export in `docs/`, Windows preset, and seven headless tests.

## How to run
Open `project.godot` in Godot 4.6.2 and press F5. No addons, C#, external assets or npm dependencies.

```
npm run import
npm test
npm run build:web
npm run build:win
```

`GODOT` overrides executable discovery. Matching Godot export templates must be installed. Windows npm commands isolate settings and user data under ignored `.godot/tool-user/`, copying installed export templates there on demand. Direct Godot launches use standard application data; Web uses browser storage. Serve `docs/` over HTTP(S), such as GitHub Pages.

Drive: A/D or arrows, Space brake, R restart, Esc pause. Lab throttle is automatic. Workshop: wheel zoom, middle-drag pan, Enter/double-click closes polygons, Ctrl+Z/Y undo/redo, Ctrl+D duplicate, Delete removes. Select parts to edit properties.

## Validation
- `npm run import`: passed after fixing an inherited property name collision.
- `npm test`: **7 passed, 0 failed**. Actual physics checks cover a ball resting in a U-scoop, different 0–60 times (2.07 s light / 3.13 s heavy), 10 s over bumps, and a 40 m/s box against a 0.1 m wall; data checks cover JSON, mass/COM changes and save/load including invalid drafts.
- `npm run build:web`: passed; `docs/index.html`, JS, WASM and PCK produced.
- Initial test acceleration via time_scale incorrectly enlarged solver timesteps. Restoring actual 1/120 s ticks fixed the initial suspension/CCD failures without changing physics to satisfy tests.

## Known issues / limits
- Godot emits a sandbox certificate-store warning; required commands still succeed. The game makes no network requests.
- Interactive playthrough, browser testing, screenshots and aesthetic review were not performed. Race balance uses 8% greater rival power and 6% greater torque; the intended narrow advantage needs hands-on review. Windows export was configured but not built.
- Stability tests cover the starter cart, not every combination across the supported wheel/mass bounds.
- Aero and top speed are estimates; airflow is illustrative. Reverse uses the same Cd. No CFD or lift/downforce.
- Overlapping panels retain separate mass. Interior eraser partitions conservatively add mass along shared boundaries. No weld or structural failure simulation.
- Race rigs share road physics but do not collide with each other. Race timeout is 180 s; lab timeout is 90 s, labelled as a peak if top speed has not converged.

## Next steps — Phase B
Missions 2–5, physical cargo, hinges separating shape groups into bodies, and powered joints. Preserve the design/build separation and single campaign vehicle/history. Tune race balance and obtain Claude's aesthetic review.
