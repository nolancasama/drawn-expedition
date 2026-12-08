# Current State

## Status
Godot 4.6.2, GDScript.
- **3D direction (2026-12-08):** Phases 1–2 and the functional-geometry core of
  Phase 3 are done (`docs-design/BRIEF-3D.md`). The basic loop works: draw →
  width → 3D → wheels and engine → drive.
- The original 2D five-mission campaign (Phases A–C) is still playable from the
  hub.
- Live Web build in `docs/` (GitHub Pages).
- Main scene: `ui/main.tscn` → `ui/app.gd` hub.

## What exists (3D)
- **Shared geometry:** `addons/draw_to_3d/` is vendored from Apps/draw-to-3d
  (`VERSION` names the module commit; never edit it, re-run
  `npm run sync:draw-to-3d`). Profiles become meshes, convex compound
  collision and mass properties at runtime, including in exported builds.
- **Data:** `vehicle3d/design3d.gd`
  - Schema (`drawn-expedition-vehicle3d` v1) and starter.
  - 2D migration, validation, and stats (mass, COM, inertia tensor, calculated
    frontal area, Cd estimate, top speed).
  - `vehicle3d/geometry_cache.gd` caches per request and keeps the last valid
    result per component.
- **Physics:** `vehicle3d/vehicle3d.gd`
  - Jolt RigidBody3D built from convex pieces.
  - Raycast wheels with suspension, drivetrain, brakes, friction circle, rear
    steer and drag.
  - Shared visual and collision overlay builders.
- **Garage:** `ui3d/garage.gd`, `view_canvas.gd`, `preview3d.gd`
  - Side view for drawing: freehand or polygon, corner editing, wheels, engine.
  - Top and front placement views.
  - Inspector: construction, width, wall, material, colour, offset, yaw,
    mirror, wheel and engine settings.
  - Undo/redo, collision and COM toggles, live 3D preview, stats and
    validation.
  - Save version, history, wind tunnel.
- **Proving ground:** `world3d/proving_ground.gd`
  - Course: object field, bumps, ramp, hill, low bar, gate, delivery pad.
  - Keys: `L` drops cargo, `R` recovers, `C` cycles cameras, `V` shows
    collision.
- **Persistence:** save schema 3 adds `design3d`, `history3d` and `aero3d`.
  A 2D-only save migrates on load.

## How to run / test
```
npm run import        # first time / after adding files
npm test              # 23 headless 2D checks
npm run test:3d       # 26 headless 3D checks (brief §17); -- --only=<name> for one group
npm run build:web     # -> docs/
npm run build:win     # needs build/win/ to exist; then:
build/win/DrawnExpedition.exe --headless -- --d3d-selftest   # prints D3D_SELFTEST OK
```
- Visual capture (windowed, GPU):
  `node tools/run-godot.js --path . --resolution 1920x1080 -s res://tests/capture.gd -- <out_dir> 3d`.
- Module conformance lives in Apps/draw-to-3d (`npm test`,
  `npm run test:godot`).

## Verified 2026-12-08 (NolanPC, GTX 1080)
- 26/26 3D checks and 23/23 2D checks pass.
- Windows export self-test OK.
- Web build loads, opens the garage and drives in hardware Chromium
  (ANGLE D3D11, Compatibility renderer).
- Desktop captures reviewed (Vulkan Forward+).

## Known issues / limits
- Not yet human-playtested. Driving feel (grip, steering rate, suspension
  defaults) is only checked by scripted tests.
- Hinges, powered joints and multi-body vehicles are not in 3D yet (2D only).
  All 3D components fuse into one rigid body.
- No 3D missions yet. The proving ground stands in.
- Top and front views only place parts; there is no multi-view drawing or
  reconstruction.
- Inertia uses only the tensor diagonal. Wheels have no colliders. Wall slabs
  overlap slightly at sharp corners (mitred, with square fallback).
- Visuals are functional: flat materials, no wheel arches, simple terrain.
- Freehand outlines can produce 150–250 convex pieces. That's fine for one
  vehicle; watch it with several AI vehicles.
- The 2D and 3D designs are edited separately until the 3D campaign replaces
  the 2D one.

## Next steps
1. Human playtest of the garage and proving ground; tune tyre grip, steering
   rate and suspension defaults.
2. Phase 3 remainder: 3D hinges and powered joints (split rigid groups into
   bodies, like 2D), then a drawn arm on a powered hinge.
3. Phase 5 start: Mission 1 race in 3D (rival = starter with the same physics),
   then Supply Delivery using the proving ground's cargo and zone pieces.
4. Phase 4: top-view drawing → multi-view reconstruction. Add it to the module
   first: intersect side and top extrusions piece by piece; both are convex
   compounds.
5. Visual pass: materials, wheel arches, terrain detail, lighting.

## Delegated work
None in flight. This pass was done by Claude directly. The router was not
consulted (Codex had a saved usage-limit record until 2026-12-10). Future
substantial work should go through `delegate.js`.
