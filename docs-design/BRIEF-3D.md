# 3D direction brief: integrate the shared 2D-to-3D module (2026-12-08)

Condensed from the user's plan. Where DESIGN_DECISIONS.md differs,
DESIGN_DECISIONS.md wins. The original BRIEF.md (2D) still holds for gameplay
concepts.

## Direction
- Replace the pure 2D simulation with 2D drawing-based construction,
  procedural 3D geometry, full 3D vehicle physics and a 3D driving and testing
  environment, in Godot 4.
- Players build functional 3D machines without learning 3D modelling.
- Keep the central mechanic: one persistent vehicle that evolves through the
  whole campaign.

## Shared module (Apps/draw-to-3d)
- Inspect it and reuse what works. Never build a redundant converter inside the
  game.
- Add missing features to the module as reusable, backward-compatible
  improvements (versioned interfaces if needed). Document them.
- The module covers: outline clean-up and validation, meshes, extrusion and
  bevel, multi-view reconstruction, concave shapes and holes, collision
  generation, measurements (volume, area, mass, COM), attachment points and
  transforms, and export.
- The game covers: editor, assembly, vehicle physics, wheels, drivetrain,
  steering, suspension, joints, materials, aero, missions, persistence,
  rendering and UI.
- A dedicated adapter connects them. Runtime conversion must work in exported
  builds with no server, cloud AI or second computer, and not only through
  editor-time import.

## Construction
- Views: side (default), top, front and an interactive 3D preview.
- Simplest flow: draw shape → set width → generate → wheels + engine → drive.
- Top and front views are optional and control width, taper, nose and tail,
  cross-section, asymmetry, aero surfaces, cargo bays, scoops, blades and
  openings. Use multi-view reconstruction where available, with a clear preview
  and manual refinement.
- Many independent components, each keeping its source drawing, geometry,
  material and attachments. Components can be moved, rotated, resized,
  mirrored, duplicated, removed, recoloured and rebuilt from their drawings,
  and attached rigidly or by joints. Editing one component must not regenerate
  the whole vehicle.
- Construction types: solid, hollow shell (wall thickness), open container,
  structural panel, structural beam. A bus body must not be solid steel.
  Scoops and containers must really hold things. Visuals and collision must
  agree.

## Collision and mass
- No single convex hull. Use convex decomposition or compound shapes, and keep
  cavities, openings, gaps and clearances. Trimesh only for static bodies.
  Validate before building bodies.
- On a failed conversion, keep the last valid version and explain why. Provide
  an optional collision overlay.
- Compute volume, surface area, material volume, mass, COM, inertia, bounds,
  clearance, interior capacity and frontal area. Shell mass comes from the
  material, not the enclosed volume. Wheels, engine, mechanisms, passengers and
  cargo all count. Use SI units.

## Mechanisms and physics
- Now: wheels, axles, engines, steering, suspension, brakes, rigid
  connectors.
- Later: hinges, powered joints, linear actuators, pistons, sliders, winches,
  gears, adjustable suspension, propulsion.
- Drawn parts plus joints and motors must work, e.g. a drawn arm on a powered
  hinge. Function emerges from physics and is never recognised from shapes.
- Simulate gravity, torque and power limits, braking, steering, traction,
  rolling resistance, suspension, weight transfer, pitch, roll and yaw,
  rollover, cargo movement, friction, collisions, joint limits and aero.
- Allow any wheel count, axle positions, asymmetry and unusual bodies.

## Wind tunnel
- Frontal area, drag, drag against speed, top speed, power to hold speed, and
  later lift/downforce and crosswind.
- Use an approximate, scientifically grounded model. Never give bonuses for
  looking like a car, never claim engineering accuracy, and label illustrative
  flow as illustrative. Keep it a separate module so it can be upgraded later.

## Emergent inventions
- Flat blade, angled blade, V-plough, scoop, funnel and powered arm all work
  through collision forces alone.
- Mission logic may detect delivery, but must never script the interaction
  itself.

## Persistence
- Save the drawings, the geometry (or a reproducible representation), stable
  component ids, transforms, materials, walls, joints, wheels, engine,
  appearance, stats and mission history.
- Any drawing can be re-edited. Only the affected geometry is rebuilt, and
  attachments are preserved or broken ones are flagged.
- Use versioned saves and automatic history snapshots at milestones.

## Campaign (in 3D)
1. Race
2. Supply delivery (physical cargo)
3. Roadside collection (objects across the road width)
4. Mountain expedition (inclines, side slopes, rocks, narrow roads, tight
   turns, low overhangs, restricted width)
5. Combined expedition: one continuous run with no workshop, operating the
   installed mechanisms.

## UI, performance, testing
- An accessible workshop, not a CAD tool: tabs, preview, drawing tools,
  width/depth, materials, walls, hierarchy, joints, wheels, undo/redo,
  symmetry, validation, stats, COM and collision views, test drive, wind
  tunnel, mission preview and history. Advanced controls only on request.
- Desktop PC target. Geometry caching, incremental regeneration, configurable
  resolution, simplified collision, complexity limits, stable timestep, CCD,
  background processing where possible, progress for slow work, graceful
  handling of bad drawings, determinism, and no AI for ordinary shapes.
- Integration test scene (§17): rect, tapered, asymmetric, hollow container,
  scoop, V-plough, hook, thin panel, holes, hinged components, large vehicle,
  malformed drawings. Check rendering, collision, dimensions, mass and COM,
  cargo, scoops, blades, joints, editing, save/load, exported build, and no
  server.

## Order
1. Module integration
2. Basic construction
3. Functional geometry (containers, scoops, panels, cargo, hinges)
4. Advanced construction (top/front views, multi-view, materials, aero)
5. Campaign

Validate the basic build-to-drive loop first.
