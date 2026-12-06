# Persistent Vehicle Engineering Game — Original Design Brief

(Verbatim intent of the user's brief, lightly condensed. Where DESIGN_DECISIONS.md differs, DESIGN_DECISIONS.md wins.)

## 1. Core concept
Single-player, physics-based engineering adventure. The player draws, constructs, drives, tests and progressively modifies ONE vehicle across the whole campaign. General-audience PC game (not educational). Prioritise satisfying gameplay, creative freedom, experimentation, scientifically grounded physics. Encourage unconventional inventions.
**Present problems, not prescribed solutions. Simulate physical laws rather than programming specific solutions.**

## 2. Technical direction
Godot 4, 2D side view, desktop PC. Real-time rigid-body physics. Consistent physical units. Separate construction, physics, environment, mission logic and rendering. Architecture should allow later 2.5D/3D but do not implement it.

## 3. Core loop
Objective → examine route → draw/modify vehicle → attach components → test in lab → drive mission → observe failures → back to workshop → complete and continue with same vehicle. Unlimited retries.

## 4. Construction editor (side view)
- Draw arbitrary closed shapes with the mouse, including concave (scoops, containers, hooks).
- Multiple independent shapes, attached rigidly to each other.
- Move, rotate, resize, edit shapes. Erase parts of a shape. Undo/redo.
- Wheels at arbitrary valid locations; adjust size/position; choose driven wheels.
- Attach/reposition engine. Structural supports, cargo compartments. Duplicate/delete.
- Drawings become real collision geometry. No single convex hull for concave drawings — decompose.
- Validate geometry; prevent invalid/disconnected constructions; clear visual feedback for invalid connections.
- Vehicle need not resemble a car.

## 5. Physics
Gravity, mass, center of mass, rotational inertia, momentum, engine torque, wheel traction, rolling resistance, surface friction, suspension, collisions, weight transfer, ground clearance, cargo weight/movement, tipping, aerodynamic drag.
Mass and COM computed from geometry + materials + components. Drawn bodies are shells/panels, not solid blocks. Cargo has real mass and collision. No bonuses for resembling real designs. No exploits (unlimited accel, massless structures, perpetual motion, unlimited torque). Label approximations as estimates.

## 6. Materials & components
Materials: Steel (heavy, strong), Aluminum (lighter), Wood (cheap, light), Rubber (high friction). Realistic relative density & friction.
Initial components: wheels, engines, axles, rigid connectors, springs, suspension.
Later unlocks: hinges, powered rotational joints (prototype scope; pistons/sliders/winches deferred).
No premade scoops/cranes — provide fundamentals.

## 7. Testing laboratory (from workshop)
Wind tunnel: airflow display; estimate drag coefficient, drag force vs speed, estimated max speed, lift/downforce if modelled, power to hold speed. Must respond to actual geometry (front, rear, height, underbody). Document 2D width assumption. Label illustrative airflow.
Other tests: acceleration, max speed, incline, rough terrain, braking, cargo loading. Concise numeric feedback. Compare current vs previous version.

## 8. Persistent progression (MOST IMPORTANT)
Keep exact geometry, components, configuration, appearance after each mission; record stats; unlock next; allow modification. Never auto-reset. Player may redesign freely; later missions re-require earlier capabilities through environment and physics, not artificial rules.

## 9. Campaign (5 missions)
1. **The Race** — straight-line race on mostly flat road vs a fixed-design opponent. Shape, drag, mass, traction, power matter. Beatable without a hyper-optimised sports car. Introduces workshop + lab.
2. **Supply Delivery** — carry 5 physical boxes to a settlement, generous time limit. Any solution (compartment, trailer, push, drag). Cargo can slide/bounce/fall. Speed still matters somewhat.
3. **Roadside Collection** — collect scattered objects of varied size/shape/mass, deliver to an area. Push/scoop/trap/drag/lift. No special recognition of scoops. Hinges/powered joints introduced. Objects against walls, on slopes, in shallow dips.
4. **Mountain Expedition** — cargo across steep inclines, uneven, low-friction surfaces, small gaps, rocks, elevation steps, narrow passages, low overhangs. Multiple routes where practical.
5. **Combined Expedition** — continuous: high-speed road → cargo loading area → scattered collection → rough mountains → low narrow passage → final delivery. No workshop between sections; mechanisms operable while driving.

## 10. Trade-offs
Capacity adds mass/drag; tall raises COM; long reduces clearance; front scoop hurts climbing; big wheels affect gearing/stability; strong materials heavier; mechanisms use energy; hard acceleration destabilises loose cargo; low clearance helps aero, hurts off-road. No single optimal vehicle.

## 11. Controls
A/D or ←/→ drive fwd/rev; Space brake; configurable keys for player mechanisms; R restart; Esc pause. Smooth camera with auto zoom-out for big vehicles; manual zoom/inspect.

## 12. Workshop UI
Drawing tools, component placement, material selection, geometry editing, undo/redo, vehicle stats, COM visualisation, wheel/axle indicators, connection visualisation, Test button, Mission start, mission preview, vehicle history, toggleable technical overlays. Creative lab feel, not CAD. Fast iteration.

## 13. Vehicle history
Auto-snapshot after each completed mission: appearance, geometry/components, mass, max speed, acceleration, mission time, cargo capacity, achievements. Compare versions; timeline; load older version without deleting later ones. Name and colour the vehicle.

## 14. World
Campaign map connecting levels as a journey toward a distant destination. Workshops are checkpoints. No open world.

## 15. Scoring
Completion separate from optional ratings (time, cargo delivered, energy, mass, cost). Slow unusual solutions are valid.

## 16. Developer tools
All missions/components unlocked, unlimited materials, collision view, COM view, velocity/force vectors, traction indicators, joint forces, pause/single-step, sim speed, restart, quick editor access, repeatable automated tests.
Test especially: concave scoops vs objects; cargo staying in containers; COM change with cargo; different masses/shapes → different performance; stable wheels/suspension; persistence across missions; save/load accuracy; extreme drawings; high-speed tunneling; thin-geometry / extreme mass-ratio instability.

## 17. Out of scope
Multiplayer, open world, 3D construction, fluid sim/CFD, structural deformation, economy, leaderboards, story/NPC dialogue.

## 18. Priority order
1 drawing editor + geometry; 2 wheels/engine/vehicle physics; 3 workshop→drive; 4 basic testing; 5 race; 6 persistence; 7 cargo/delivery; 8 collection; 9 mountain; 10 combined; 11 history/comparisons; 12 polish/balance.

## 19. Goal
Two players with identical resources finish with dramatically different vehicles that both complete the expedition. The vehicle is the main character.
