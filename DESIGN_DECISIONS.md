# Design Decisions

This file records meaningful product, UX, visual, architectural, or behavioral decisions for this project.

For each significant decision, record:

- Date
- What was decided or changed
- Why
- Previous approach, if relevant
- Rejected alternatives, if useful

Only record decisions that may be useful to understand later.

Do NOT record:
- trivial UI adjustments
- routine bug fixes
- formatting changes
- mechanical refactors with no design consequence
- every individual code modification

Git is the source of truth for detailed code-change history.

A useful rule:

> If a future developer or AI could reasonably ask, "Why is it designed this way?", record the answer here.

---

## 2026-12-06 — Founding decisions (from the original design brief, reviewed by Claude)

Source brief: `docs-design/BRIEF.md` (the full original plan). Accepted in full except where noted below.

- **Engine / platform:** Godot 4.6.2, GDScript, 2D side view, built-in Godot Physics 2D. Architecture separates `vehicle/` (data model + builder), `physics/` (forces: drivetrain, aero, rolling resistance), `world/` (levels, terrain, cargo), `missions/` (objectives, scoring), `ui/` (workshop, HUD, lab). The vehicle *design* is a pure data model (serialisable dict) built into physics bodies by a builder, so a future 2.5D/3D builder can consume the same data.
- **Units:** SI internally. Rendering scale 1 m = 50 px. Gravity 9.81 m/s². Physics tick fixed 120 Hz; CCD enabled on wheels, cargo and chassis to prevent tunneling.
- **Engine model:** torque at the wheel = min(T_max, P_max / ω) through a fixed gear ratio; power-limited. Prevents unlimited acceleration without special-case caps. Rejected: flat constant torque (gives unrealistic top-end acceleration).
- **Drawn geometry mass:** shell model — mass = perimeter × panel thickness × assumed depth (1.8 m vehicle width) × material density, plus a small fill fraction. Collision uses convex decomposition of the drawn polygon (multiple convex shapes), never a single convex hull, so scoops/hooks/containers work physically.
- **Aerodynamics:** 2D estimate. Frontal area = projected height × assumed width 1.8 m. Cd derived from silhouette features (nose slope, tail taper, underbody gap, protrusions) — never from "looks like a sports car". Drag F = ½ρCdAv² applied in-sim. Wind-tunnel streamlines are labelled *illustrative*; numbers labelled *estimate*.
- **Scope cut for prototype:** hinges, powered hinges (motor joints) and springs ship. Pistons, sliders, winches, adjustable suspension deferred (brief §17 favours a playable core over many partial features). Structural failure not simulated.
- **"Live" target:** besides desktop, a Web export to `docs/` served by GitHub Pages (same pattern as sibling Godot games). Web build is single-threaded; desktop remains the design target.
- **Developer mode:** toggle F1; unlocks everything, overlays, pause/step, time scale.

## 2026-12-06 — Phase A implementation decisions

- **Phase boundary:** this order supersedes the founding prototype scope for hinges/powered joints. Shapes, wheels and engines ship now; kind-dispatched data and the separate builder preserve future body-group/joint extension points.
- **Data and shell model:** geometry is JSON numeric pairs in metres, positive Y downward. Mass uses perimeter × 0.01 m × 1.8 m × density, plus area × 0.008 × 1.8 m × density as sparse fill. Edge-integrated shell COM/inertia and polygon fill inertia combine with engines and disk wheels through the parallel axis theorem. Overlapping panels retain independent mass.
- **Suspension:** vertical GrooveJoint2D plus DampedSpringJoint2D, no chassis/wheel contact. Stiffness is bounded by reduced mass × 45² for the 120 Hz solver. Damping N·s/m converts to ratio c/(2√(km)). Effective wheel mass has a chassis/30 floor, reflected in stats; extreme ratios warn in validation.
- **Drivetrain and losses:** fixed 6:1 gear, engine omega = wheel omega × gear, output torque = min(Tmax, Pmax/engine omega) × gear, shared across driven wheels. Crr 0.018, air density 1.225 kg/m³. Friction supplies traction; grounded rolling/braking torque opposes rotation and cannot reverse it within a tick. SI converts to pixels/pixels² at the rigid-body boundary.
- **Cd estimate:** frontal area is projected total silhouette height × 1.8 m. Cd = clamp(0.95 − 0.30 × nose slope − 0.20 × tail taper + 0.12 × underbody gap, 0.30, 1.40), with features normalized/clamped in the model. Wind tunnel solves power = speed × (drag + rolling) numerically. No resemblance classifier; reverse uses the same estimate. Streamlines are illustrative.
- **Interior eraser holes:** clip_polygons performs circle subtraction. Interior loops are partitioned into adjacent simple polygons by circle exterior half-planes so collision retains the empty space. Shared partition boundaries conservatively contribute shell mass rather than introducing a convex fill.
- **Race/lab:** rival is the starter with 8% greater power and 6% greater torque, with identical builder and force rules. Vehicles are ghosted relative to each other on a shared road. Race timeout 180 s. Lab settles suspension for 1.5 s before automatic throttle; top speed requires five near-steady samples, otherwise the 90 s peak is unconverged. Flat track extends 10 km.
- **Persistence:** atomic replacement saves invalid editor drafts as well as valid vehicles. Construction validation is separate from save schema validation. Previous lab results compare design versions; rerunning one version retains the comparison. Developer unlocks are temporary.
- **Tooling:** tests use actual 1/120 s ticks; time_scale acceleration was rejected because it enlarged the solver timestep. Windows npm runs keep application data inside ignored `.godot/tool-user/`, copying installed platform export templates on demand. Direct launches keep normal user data. Web uses compatibility rendering with no threads/extensions.

## 2026-12-06 — Phase B: mechanisms, cargo, missions 2–5

- **Multi-body vehicles:** shapes fused by overlap form a rigid *group*; each group is its own RigidBody2D. Hinges/powered hinges are PinJoint2D between two groups; springs are DampedSpringJoint2D between groups. Mass/COM/inertia are computed per body. Rejected: one body with fake animated sub-shapes (would not push objects physically).
- **Powered hinge = bounded servo:** PD-style torque toward a key-driven target angle, clamped to the part's max torque (≤ 5000 N·m), so it can stall under load. Holding still costs energy (actuator losses).
- **Mechanism energy:** each powered hinge adds a 60 kJ battery. The engine recharges it with 10 % of engine power at 80 % efficiency while it is below capacity, and that power is taken from the wheels. Mechanisms therefore cost speed — a real trade-off, not a free add-on. Rejected: a non-recharging 180 kJ battery (could strand long Mission 5 runs and offered no trade-off).
- **Unlocks:** hinges and springs after Mission 2; powered hinges from Mission 3; developer mode unlocks all.
- **Cargo:** plain RigidBody2D objects (boxes 40 kg, rocks, barrels, logs, crates). Delivery counts an object only when its COM is inside the zone and it has stayed under 0.5 m/s for 1 s. No shape recognition anywhere.
- **Levels:** profiles are metre-space polylines with per-segment friction (gravel 0.35, ice 0.10), drawn from the same data as the colliders. Mission 4 forks into an upper gap shortcut and a lower valley. Mission 5 has a 24 s time gate at 220 m and allows no mid-mission workshop.
- **History:** snapshots are appended only on *completed* missions (brief §13); failed attempts only update best results.

## 2026-12-06 — Phase C: presentation, lab, timeline (Claude, direct)

- **Drive scene backdrop:** a screen-space CanvasLayer (`world/backdrop.gd`) draws a vertex-coloured sky gradient, sun, three parallax ridge layers and roadside posts every 25 m (sense of speed). It is decorative only and never touches physics. Plains palette for missions 1–3, cooler mountain palette for 4–5. Terrain gets an earth fill with a topsoil band. Bridges and ramps render as thin decks so the open space beneath them (which is physically real) stays visible.
- **Wind tunnel airflow:** streamlines bend around the real upper/lower silhouette envelope of the drawn shapes, squeeze through the underbody gap, and leave a wake whose size scales with the estimated Cd. Wheels set the ground line but are left out of the envelope (narrow in 3D). Still labelled *illustrative*; the numbers come from the Cd estimate.
- **Lab tests added:** Incline (grade rises 0.2 % per metre; result = steepest grade still climbed at > 0.3 m/s) and Braking (auto-accelerate to 50 km/h, full brake, measure stopping distance). Rough-terrain and cargo-loading tests remain deferred; Missions 2 and 4 cover those situations in play.
- **Vehicle Timeline screen** (from the campaign map): a card per completed-mission snapshot plus "NOW", with a silhouette thumbnail, mass, power, Cd, lab results, deltas versus the previous card, and "Load this version" (later versions are kept).
- **Web glyphs:** Godot's bundled web font has no arrows or geometric symbols (→ ← ● ○ ×), and the web build has no system-font fallback, so UI text sticks to ASCII plus basic punctuation (• · – ° ²).
- **Map cards** show one-line mission summaries. The full briefing is the card tooltip, the workshop's bottom line, and the Drive button tooltip.

## 2026-12-08 — 3D direction: plan review and Phase 1–3 core (Claude, direct)

Source: `docs-design/BRIEF-3D.md`. The plan was accepted in its goals and phase
order. Changes:

- **Integration through a vendored GDScript port of the module, not an embedded
  JS runtime.** The module (Apps/draw-to-3d) is TypeScript, and nothing in an
  exported Godot game can run TS. The module gained a vector profile-solid API
  (solid, shell, open, panel; convex compound collision; shell-aware mass
  properties) with a line-for-line GDScript port in `godot/addons/draw_to_3d`,
  held to the TS reference by shared conformance fixtures.
  `tools/sync-draw-to-3d.js` vendors it into `addons/draw_to_3d` (never edit
  the copy).
  - Rejected: a QuickJS/V8 GDExtension (native binaries, and it breaks the
    single-threaded Web export).
  - Rejected: Web-only `JavaScriptBridge`.
  - Rejected: a geometry engine inside the game.
  - Verified: an exported Windows build converts at runtime
    (`DrawnExpedition.exe --headless -- --d3d-selftest`).
- **The 2D campaign stays playable** until the 3D missions reach parity. A hub
  screen leads to the 3D garage (front door) and the classic campaign map.
  Saves are schema 3: `design3d` and `history3d` are added and 2D data is kept.
  A 2D-only save migrates once: each shape becomes a side profile 1.8 m wide
  (y flipped to +Y up), and each 2D wheel (an axle) becomes a mirrored wheel
  pair with half the spring and damper each. The two designs are then edited
  separately; one vehicle again once the 3D campaign exists.
- **Frame:** +X forward, +Y up, +Z vehicle right. The side view looks from +Z.
  Components are side profiles in the vehicle frame (the drawing *is* the
  placement in X/Y) plus width, lateral offset z, yaw about the profile's
  centre, and a mirror flag (twin at −z, −yaw). Stable ids (`c#`, `w#`).
- **Construction types:** solid, hollow shell, open-top container, thin panel.
  Beams are drawn as thin solids or shells; no separate beam type yet. Default
  walls: steel 3 mm, aluminium 4 mm, wood 12 mm.
- **Physics:**
  - Jolt; every component converted into one RigidBody3D made of
    ConvexPolygonShape3D pieces (margin 2 mm).
  - Mass, COM and full inertia tensor from module properties, rotated by yaw,
    plus wheels and engine by the parallel axis theorem. Godot takes the
    tensor's diagonal; products of inertia are dropped (documented
    approximation).
  - Custom raycast wheels, any number, anywhere:
    - spring + damper + bump stop;
    - power-limited drivetrain (same 6:1 law as 2D);
    - rolling resistance; brakes;
    - lateral grip with a friction circle μN, μ = min(tyre, surface);
    - wheels ahead of the COM steer normally, wheels behind it steer the
      opposite way.
  - Wheels have no colliders; wheel mass is sprung mass.
  - Rejected VehicleBody3D: a fixed tyre model, and wheels tied to one body,
    which blocks hinged multi-body vehicles later.
- **Aero:** frontal area is *calculated* by rasterising every collision piece
  and wheel onto the YZ plane (4 cm grid). Cd stays the 2D silhouette estimate
  and is labelled as such. Drag acts at the COM. The wind tunnel shows the
  calculated projection and the Cd breakdown; there is no fake airflow. Lift is
  not modelled.
- **Editing:** a failed conversion during a drag, vertex edit or field change
  is reverted to the last valid state with the module's message. The geometry
  cache keys on the exact request, so only edited components reconvert.
  Freehand strokes are simplified to ~2 px at the current zoom, and profiles
  are simplified at 1 cm by the module (max 400 collision pieces).
- **Top/front views in this phase are placement views** (drag across the width,
  Q/E yaw, mirror). With yaw and mirror they already make angled blades and
  V-ploughs. Drawing in the top view (multi-view reconstruction) is deferred
  to Phase 4.
- **Proving ground instead of 3D missions for now.** It has a 700 m road, an
  object field across the road, bumps, a ramp, a 12 % hill, a 2.6 m low bar, a
  3 m gate and a delivery pad that only counts resting objects. `L` drops
  crates aimed at the roomiest open-top part, but holding them is pure
  physics. Completing the course saves a history snapshot.
- **Rendering:** Forward+ on desktop (MSAA, soft shadows, SSAO, fog);
  Compatibility on the Web build (`rendering_method.web`). Web is checked in
  hardware-GPU Chromium (ANGLE D3D11).
- **Findings from the tests (physics, not bugs):**
  - A 45° blade sheds objects sideways, but 35° barely does: tan 35° ≈ 0.70 is
    close to the ~0.55 combined friction.
  - A blade whose trailing end sits behind the vehicle's nose traps objects in
    the corner.
  - Full speed into the object field launches the car.
  - Players are expected to discover all of these.
