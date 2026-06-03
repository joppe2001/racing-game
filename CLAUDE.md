# Racing Game — Claude Code project notes

Godot **4.6** Trackmania-style arcade racer. Custom physics (NOT `VehicleBody3D`).

## Physics backend: Jolt — KEEP IT
- `project.godot` → `physics/3d/physics_engine="Jolt Physics"`. The **whole project** runs on Jolt
  (engine-wide; there is no per-scene override). Do NOT revert to GodotPhysics or assume GodotPhysics
  contact behavior.
- The switch was validated with an A/B harness (`_ab/`, diff via `tools/ab_diff.py`): normal driving is
  **bit-identical** to GodotPhysics, and all headline numbers reproduce (0→100 2.22s, top ~486 km/h,
  braking ~14.5m). Only **chassis-on-wall contact** differs (Jolt glances/redirects; GodotPhysics
  dead-stopped).
- `collision_friction` is tuned **for Jolt** (`car_tuning.gd`, currently 0.05): under Jolt, friction
  saturates above ~0.4 and the chassis "grabs"/over-rotates above ~0.1; ≤0.05 keeps the clean wallbang
  glance. If you change it, you're tuning Jolt — re-check with the wallbang bench.
- There is **no separate "Jolt API."** All physics uses the standard backend-agnostic Godot API
  (`RigidBody3D`, `apply_force`, `intersect_ray`, `PhysicsMaterial`); the global setting routes it to
  Jolt. The only Jolt-specific surface is the project setting (+ Jolt's own `physics/jolt_physics_3d/...`
  tuning settings, if ever needed).

## Where the physics lives (read `docs/physics/` before changing handling)
- `src/car/car.gd` — single `RigidBody3D` chassis; sums ALL forces centrally at **120 Hz**; writes
  `linear_velocity`/`angular_velocity` directly (speed cap, drift carve, low-speed stiction, anti-spin).
  Custom inertia tensor + custom `center_of_mass`.
- `src/car/wheel.gd` — raycast suspension probes (`intersect_ray`), NOT physics bodies.
- `src/car/tm_grip.gd` — reverse-engineered TM drive/grip force curves.
- `src/car/tuning/car_tuning.gd` + `default_tune.tres` — all tunables.
- `src/surface/surface_type.gd` — per-surface grip/drive/drag.
- Docs: `docs/physics/{tm-research-findings,our-implementation,roadmap-unimplemented}.md`.

## Determinism / replays
- 120 Hz fixed tick, but direct velocity writes ⇒ **not** bit-deterministic across platforms. Ghosts/
  replays are planned as **transform-playback** (record `Transform3D` per tick + interpolate), NOT
  input-replay. Do not assume input-replay determinism.

## Testing / running
- Headless testbenches: `src/testbench/*.tscn` (acceleration, braking, skidpad, drift, speedslide, …).
- Physics A/B + regression harness: `_ab/` (`ab_drive`, `ab_wallbang`, `straight`; outputs to
  `_ab/out/`, git/gdignored). Env knobs: `AB_TAG`, `AB_FRICTION`, `AB_WALL_DEG`, `AB_ROAD`.
- Run: `"/Applications/Godot.app/Contents/MacOS/Godot" --headless --path . res://<scene>.tscn`

## Known open items (not bugs in the car physics — verified clean on flat/box/trimesh ground)
- High-speed "pull" felt on the track = the hand-drawn Path3D road curvature / spawn-tangent alignment.
- High-speed visual "jitter" = rendering, not physics: `physics_interpolation` is OFF and cameras
  follow in `_process`. Fix path: enable `physics/common/physics_interpolation` AND have cameras follow
  `car.get_global_transform_interpolated()`.
