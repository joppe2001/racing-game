# Trackmania Physics — Reverse-Engineering Findings

What real Trackmania (Stadium car) actually does, from the community's reverse-engineering. This is
the *spec* we recreated; how we implemented it is in [our-implementation.md](our-implementation.md);
what's still missing is in [roadmap-unimplemented.md](roadmap-unimplemented.md).

> **Caveat:** Nadeo never published the car's physics constants. Everything quantitative here was
> reverse-engineered from the game binary / live memory by the community. The drift/grip *shapes*
> are solid (two independent ports agree); absolute scales, gravity, and mass are best-effort.

## Scope: the Stadium car only

One car, one physics set. The TM2020 Stadium, TM² Stadium, and TMNF/TMUF Stadium share the same
model — the community treats reverse-engineered TMNF/TMUF constants as valid for TM2020 Stadium. We
deliberately ignore the other environment cars (Desert / Rally / Snow / Island / Bay / Coast).

## Sources

| Source | What it gives |
|---|---|
| **TMInterface** (Donadigo) — [structs.py](https://github.com/donadigo/TMInterfaceClientPython/blob/master/tminterface/structs.py), [docs](https://tminterface.readthedocs.io) | The reconstructed in-memory physics state layout (the authoritative variable list) |
| **donadigo.com/tmx1** | 100 Hz deterministic tick (`CHmsZoneDynamic::PhysicsStep2`) |
| **TM-AlgoCrack** — [speedslide_crack.py](https://github.com/TomashuTTTT7/TM-AlgoCrack) | The reverse-engineered grip + drive-force math (the load-bearing numbers) |
| **Linesight** (RL) — [repo](https://github.com/Linesight-RL/linesight) | Ported constants, contact-material list, state ranges, `ms_per_tm_engine_step=10` |
| **Openplanet** — [CSceneVehicleVisState](https://next.openplanet.dev/Scene/CSceneVehicleVisState), [VehicleState](https://openplanet.dev/docs/reference/vehiclestate) | TM2020 live vehicle state (FrontSpeed/SideSpeed, turbo, per-wheel) |
| **Trackmania Wiki** — Surfaces, Speedslide, Drift, Neoslide, Noseboost | Surface speed caps, slide thresholds, techniques |
| **Liquipedia Glossary** | Countersteer, wallbang, speedslide, wiggle definitions |
| **SilasDo Speed-Drift Trainer** | Reverse-engineered optimal-drift-angle relationship |

## Core model

- **Simulation:** ONE rigid body (chassis) with a full inertia tensor + **4 raycast/contact wheels**
  (suspension probes, not collision bodies) feeding forces into the body. Same family as Bullet
  `btRaycastVehicle` / Godot `VehicleBody3D`. NOT a Pacejka tire sim.
- **Tick:** fixed **100 Hz (10 ms)**, fully deterministic (basis of press-forward tracks + replay
  validation). Decoupled from render.
- **Units:** velocity stored in **m/s**; the speedometer km/h is just `×3.6`. ~1 game unit ≈ 1 m.
- **Local frame:** x = sideways, y = up, z = forward.

## The two signature mechanics

### 1. Drive force tapers by speed band (the acceleration curve)
Forward drive force is **piecewise-constant per forward-speed band** (TM-AlgoCrack, raw units):

| Speed (km/h) | 0–100 | 100–200 | 200–400 | 400–800 | 800+ |
|---|---|---|---|---|---|
| Drive force | 16 | 11 | 7 | 5.5 | 1 |

Strong off the line, progressively weaker, almost nothing past 800 — why the Stadium car launches
hard then crawls toward top speed (~400 km/h natural on flat; higher via slopes/boost/slides).
**Sliding force is a constant ≈10**, so above ~400 km/h a slide can out-accelerate normal driving
(the basis of the speedslide).

### 2. Lateral grip is a speed-dependent CAP (the cornering signature)
Each wheel can deliver lateral force up to a **cap that shrinks with forward speed**. Below it the
tire kills sideways velocity (the car *rails*); above it the wheel slides (the drift). It's a hard
friction clamp, not a smooth slip curve — why TM cars carve hard then *snap* into a slide.

```
MaxSideFriction(v_kmh) = interp([0,100,200,300,400,500] → [80,80,75,67,60,55]) × surface_mult
side_friction_demand    = 20 × |sideways_speed_m/s|
slides when demand > MaxSideFriction
```
Surface multipliers (lateral grip): **road/platform 1.0, dirt 0.25, grass 0.15, air 0.0.**

## Drift / slide mechanics

- **Brake-slide:** brake while steering **> ~191 km/h** breaks grip into a drift. Below that you
  need a **neoslide** (steer → release → steer+brake together) to break loose on asphalt.
- **Autoslide:** pure steering breaks grip on flat road at **~598 km/h** (lower with sharper steer /
  slopes). On dirt/grass/plastic, slides work from **~200 km/h**.
- **Speedslide:** holding the **optimal slide angle** *accelerates* you (or loses ~nothing) — faster
  than gripping. The optimal angle is **inversely proportional to the max slide friction** at that
  speed; over- or under-angling both cost speed. The "ideal drift line" = `velocity × surface_normal`.
- **Countersteer:** steer opposite the rotation to arrest/cancel the slide.
- **Power slide:** hold accelerate + brake together to maintain speed through a slide.
- **Wiggle:** rapid small steering inputs chain micro-speedslides for faster accel on loose surfaces.

## Air control
When all wheels lose contact: **angular momentum is preserved**; **steer → yaw torque** (rotate
left/right, countersteer to cancel spin); **tap brake → "airbrake"** locks/damps pitch & roll (land
flat); **no translational thrust** (gravity only). Reactor boosts are the exception (extra air turn).

## Walls
Largely **velocity-redirecting / sliding**, not bouncy — the "wallbang" deliberately hits a wall to
redirect direction (clamps/reflects velocity along the wall rather than killing or bouncing it).

## Steering
**Analog**, applied to the **front wheels**, range `[-65536, +65536]` with **no speed-based clamp** —
you keep full steering authority at all speeds; the **grip cap** (not the steering) is what makes the
front understeer/slide at speed. Gas/brake are **binary**. State exposes `turning_rate` and an
`AngularVelocityLimit` (the body's yaw is capped → smooth, can't spike).

## Gravity
A single scalar, **markedly stronger-feeling than 9.81** (heavy, snappy fall) and moddable — no
public numeric value. Community/clones use ~12–30 m/s².

## Surface speed caps (per-surface hard ceilings)
Road/Asphalt/Platform **1000 km/h**, Dirt **900**, Grass **500 (TMNF) / 800 (TM2020)**, Plastic
**999**, Ice lowest grip. (We currently use one global cap; see roadmap.)

## Physics state variables (per 10 ms tick)
**Chassis:** position, linear_speed, angular_speed, quat/rotation, force, torque, inverse inertia,
`add_linear_speed` / `not_tweaked_linear_speed` (the velocity-"tweak" layer that glues the car).
**Vehicle:** input_gas/brake/steer, speed_forward/sideward (FrontSpeed/SideSpeed), is_sliding,
is_freewheeling, turning_rate, gear/rpm, turbo state, has_any_lateral_contact, max_linear_speed.
**Per wheel ×4:** has_ground_contact, is_sliding, contact_material_id, damper_absorb (~0.005–0.15 m),
steerable, steer_angle, slip_coef. **Contact materials** enum: Concrete=0, Grass=2, Ice=3, Metal=4,
Sand=5, Dirt=6, Turbo=7, Asphalt=16, Snow=21, … (31 total).
