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
