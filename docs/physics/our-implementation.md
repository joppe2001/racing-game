# Handling Implementation

How the Trackmania model from [tm-research-findings.md](tm-research-findings.md) is built in this
Godot 4 project. Replaced the old Pacejka tire + drivetrain sim on 2026-06-02.

## Architecture (`src/car/`)

| File | Role |
|---|---|
| `car.gd` (`Car : RigidBody3D`) | Owns the physics tick; applies ALL forces centrally (TM sums wheel forces into one body). Drive, lateral-grip cap, drift, stability, steering, air control, speed cap, reverse, cosmetic engine. |
| `wheel.gd` (`Wheel : Node3D` ×4) | Raycast **suspension + ground/surface probe only** — spring/damper normal force + contact point/normal/surface. No tire forces (those are central). Reports a 0..1 skid amount for FX. |
| `tm_grip.gd` (`TMGrip`, static) | The reverse-engineered force **shapes**: `drive_factor(kmh)` (band curve) + `grip_factor(kmh)` (lateral falloff). Testable, pure. |
| `tuning/car_tuning.gd` (`CarTuning`) + `default_tune.tres` | Every tunable dial. Magnitudes are **accelerations** (m/s², ×mass→force) so they're mass-independent. |
| `src/surface/surface_type.gd` (`SurfaceType`) | Per-surface lateral grip, drive traction, and bog-down drag. |

Physics runs at **120 Hz** (`project.godot`). TM is 100 Hz, but 100/60fps samples unevenly → visible
judder; 120 is an exact 2× of 60 → smooth. Behaviour is rate-independent (all accelerations).

Physics **backend: Jolt** (`physics/3d/physics_engine="Jolt Physics"`). An A/B harness (`_ab/`, run
headless, diff with `tools/ab_diff.py`) proved Jolt vs GodotPhysics is **bit-identical for normal
driving** (the force-summed model + per-tick velocity writes bypass the solver; `inertia.y` reads back
unchanged) — it only changes **chassis-on-wall contact**, where Jolt's friction model glances/redirects
instead of dead-stopping. `collision_friction` was lowered 0.4→0.05 to suit Jolt (it saturates above
~0.4 and grabs above ~0.1; ≤0.05 keeps the clean wallbang glance).

## Force model (per tick, `car.gd._physics_process`)

1. Read inputs → `wheel.update_suspension()` on all 4 (fresh contact) → steering.
2. **Grounded** (any wheel): `_update_drift_factor` → `_apply_drive` → `_apply_lateral_grip` →
   `_apply_drift_carve` → `_apply_stability` → `_limit_drift_angle` → `_apply_speed_cap` →
   low-speed stiction.  **Airborne:** `_air_control`. Then cosmetic engine (HUD/audio).

- **Drive** (`_apply_drive`): `a = drive_accel · TMGrip.drive_factor(v_kmh) · surface_drive · align · drive_cut · throttle`, along the ground-forward (blending toward travel-direction as you slide so throttle maintains a drift, not collapses it). Light quadratic drag + per-surface bog-down set the natural top. Brake decelerates; brake at standstill (no throttle) = reverse; throttle while reversing = full brake of the reverse.
- **Lateral grip** (`_apply_lateral_grip`): per grounded wheel, force = `clamp(-mass/4 · v_lat · grip_bite / dt, ±cap)`, `cap = lateral_grip · grip_factor(v) · surface · mass/4`. Below cap → cancels sideways velocity (rails); at cap → slides. Rear cap × `drift_grip_min`, front × `drift_front_grip` during a drift. **Applied at COM height** (keeps the yaw moment, drops the roll moment → no per-tick chassis rock = no vibration).

## Drift system (the hard-won part)

- **Trigger** (`_update_drift_factor`): `brake×|steer|×drift_brake_gain + handbrake` sheds rear grip
  → the back steps out → the car rotates in. Speed-gated (`drift_floor_speed`..`drift_min_speed`).
- **Initiation (brake-TAP, snappy):** `_drift` ramps in FAST (`drift_engage_rate`) so even a brief tap
  kicks the rear loose, and re-grips at `drift_release_rate` so an *uncommitted* tap is just a normal
  brake tap. The stability assist also fades by **drift intent** (`_drift`), not only sideslip — so
  committing drops the assist at once (the assist used to pin yaw to the clean-corner rate below 12°
  sideslip, a barrier a tap couldn't punch through). Reaches ~20° in ~0.5 s vs the old 1–2 s.
- **Self-limiting hold:** the off-brake sustain is full below `drift_hold_target` (the slide BUILDS)
  but tapers to 0 above it (rear re-grips). This gives the slide an **equilibrium** — it settles at
  the target instead of running away to a spin, and a shallow speedslide isn't forced deeper. (A
  constant commit had no equilibrium → every committed slide blew out to 70–90°.) An *active*
  brake-slide bypasses the taper, so you can still steer a drift deeper with the brake.
- **Carve** (`_apply_drift_carve`): rotates the velocity toward the nose at `drift_carve` rad/s → the
  path follows the rotation → the drift **carves a corner** instead of sliding wide.
- **Sustain (maintain off-brake):** the slide holds from `max(commit, momentum, power)` —
  **commit** = holding steer INTO the slide (the TM "brake-tap, then hold the angle"), **momentum** =
  a developed slide carries itself (∝ sideslip × speed), **power** = throttle power-oversteer. All
  speed-gated. Lift/countersteer/straighten → sideslip < `drift_hold_deg` → re-grip → cancel.
- **Speedslide** (in `_apply_lateral_grip`): a controlled slide near `speedslide_angle` at speed gets
  a forward `speedslide_boost` that overcomes the lateral-grip drag at that angle → **maintains/gains
  speed**; off-optimal/overcooked just scrubs (`slide_scrub`, ∝ sideslip²).
- **Anti-donut** (`_spin_risk`): 0 for a controlled high-speed slide → 1 for low-speed
  (`drift_power_min_kmh`) or over-angled (`drift_overcook_deg`). Gates `drift_drive_cut` (kills
  throttle-fed donuts) + `drift_yaw_scrub` (rotation bleeds speed). `_limit_drift_angle` is the hard
  >90° anti-180°-spin safety. `drive_align_floor` cuts forward power when sideways.

## Yaw stability (`_apply_stability`)
Desired-yaw tracker (bicycle model): nudges actual yaw toward `_input_steer · min(grip_yaw, geom_yaw)`
— **grip_yaw** = `lateral_grip·falloff/v` (grip limit), **geom_yaw** = `|v_fwd|·tan(steer)/wheelbase`
(geometry limit, →0 at standstill). The **min** fixes the low-speed/standstill spin (grip/v explodes
as v→0, geometry doesn't). Proportional to steer (not binary). Fades to `drift_fade_floor` during a
drift so the slide holds; inertia-scaled so it's responsive regardless of `inertia_tensor_scale`.

## Steering (`_apply_steering`)
GENEROUS, **not** grip-limited (TM keeps full authority; the grip cap does the limiting). Full lock
at low speed, gently tapered to `steer_max_high_deg` by `steer_taper_speed`. `steer_rate` eases the
wheel angle to its target (calmer = smoother, easier to hold a drift). Unlocks toward full lock only
when **countersteering** (steer sign == slide sign) — never when steering into the slide (that caused
a whip-out runaway).

**Keyboard vs controller input** (`input_controller.gd`): a stick is analog (proportional, passed
through near-instant); a keyboard key is digital (0/1) so it's faked analog by ramping. The ramp is
**ASYMMETRIC** like Trackmania — `steer_smoothing_rate` ramps INTO a turn slowly (progressive, feather
by tapping: a ~0.08 s tap ≈ 0.4 steer) but `steer_return_rate` returns to centre / flips to
countersteer FAST (straighten + catch slides with no lag). Symmetric ramping was the "hard to control
on keyboard" cause — corrections lagged as much as turn-in → oscillation. Analog input bypasses this.

## Surfaces (`surface_type.gd`)
Three independent scalings: **GRIP_MULT** (lateral slide cap) asphalt 1.0 / dirt 0.45 / grass 0.35 /
ice 0.12; **DRIVE_MULT** (engine traction) grass 0.5 / dirt 0.7 / ice 0.75; **SURFACE_DRAG** (speed
bog-down) grass 0.3 / dirt 0.12. Steering is surface-independent (you point the car the same
everywhere — surfaces only change how much you slide and how fast you go). Grass tops ~72 km/h.

## Boosters / turbo pads (`boost_pad.gd` + `car.apply_boost_level` / `_apply_boost`)
A **BoostPad** is an `Area3D` lying flat on the road (`src/track/boost_pad.gd`). It's a pure
**trigger** — the wheel suspension raycasts ignore areas (`collide_with_areas` is false), so the pad
never disturbs the car; the wheels keep riding the asphalt under it. On `body_entered`, the pad calls
the car's `apply_boost_level(level)` with its tier (0 = Normal, 1 = Super, 2 = Ultra).

The car maps the tier to `boost_accel_normal/super/ultra` and arms a timer. Each tick `_apply_boost`
pushes a forward force that **tapers full→0** over `boost_duration` (a punch that fades, not a step),
applied along horizontal **travel** so it adds speed without yawing the car (nose-aligned from a near
stop). Overlapping/chained pads keep the stronger kick and restart the window. The existing
`_apply_speed_cap` (277 m/s) still bounds the result, and natural drag pulls speed back down after —
so a pad can briefly push you well **past your flat-out top** (the point of speed maps). Cleared on
respawn. `is_boosting()` is exposed for HUD / camera FOV kick / boost FX.

Placed in the in-game editor (the Mode button cycles POINTS → RAMPS → BOOST Normal/Super/Ultra;
left-click places, right-click deletes the nearest) and persisted to `user://track_boosts.json`
(`[x, z, level]` per pad), loaded + spawned in `track_path.gd` exactly like ramps. *Not yet:* the
TM2020 Reactor (a sustained while-on-pad zone + raised air-yaw), which would be a continuous trigger
rather than this on-entry impulse.

## Air control (`_air_control`)
No wheels down → steer commands a yaw rate (`air_yaw_rate`/`air_yaw_accel`), brake damps pitch+roll
(`air_brake_damp`, the airbrake), no thrust, strong gravity only.

## Tuning reference (current values, all in `car_tuning.gd`)

```
# Chassis
mass 1000 · inertia_tensor_scale (1, 1.6, 0.9)  # y = yaw weight: higher = smoother/calmer rotation
gravity 20  · collision_friction 0.05 · collision_bounce 0  # 0.05 for Jolt (was 0.4 on GodotPhysics)
# Suspension (per axle)
wheel_radius 0.34 · rest_length 0.5 · max_length 0.7
front/rear_stiffness 48000/52000 · front/rear_damping 6200/6600
# Drive / brake
drive_accel 13 · reverse_accel 7 · brake_decel 26
drag_coef 0.0002 · rolling_resist 0.4 · max_speed 277 (m/s, ~1000 km/h cap)
drive_align_floor 0.15
# Lateral grip (THE signature)
lateral_grip 42 (~4.3 g) · grip_bite 0.45
# Drift scrub / speedslide
slide_scrub 24 · drift_yaw_scrub 8 · drift_drive_cut 0.2
drift_power_min_kmh 100 · drift_overcook_deg 45
speedslide_angle 17 · speedslide_falloff 22 · speedslide_min_kmh 120 · speedslide_boost 22
# Boosters / turbo pads (taper full→0 over boost_duration, applied along travel)
boost_accel_normal 40 · boost_accel_super 65 · boost_accel_ultra 95 · boost_duration 1.0
# Drift trigger / hold / INITIATION
drift_grip_min 0.35 · drift_front_grip 0.6 · drift_brake_gain 1.2 · drift_sustain 0.7
drift_floor_speed 12 · drift_min_speed 16 · drift_carve 0.8
drift_engage_rate 9 · drift_release_rate 4   # FAST shed on a brake-tap, moderate re-grip off it
drift_hold_target 32   # off-brake slide SETTLES here (self-limiting hold → no spin runaway)
# Yaw stability
stability_assist 5 · drift_fade_floor 0.22 · drift_hold_deg 12 · drift_max_deg 50
# Steering
steer_max_low_deg 34 · steer_max_high_deg 17 · steer_taper_speed 60
steer_countersteer_deg 14 · steer_rate 1.8
# Input feel (keyboard digital→analog, ASYMMETRIC): steer_smoothing_rate 5 (ramp in) · steer_return_rate 15 (return/counter) · throttle_ramp_up/down 6/9
# Skid FX: SKID_START_DEG 4 (const in car.gd) — marks appear as a slide starts
# Air
air_yaw_rate 2.2 · air_yaw_accel 5 · air_brake_damp 5
# Cosmetic engine (tach/audio only): engine_top_kmh 420 · gear_count 5 · idle/redline_rpm 1000/11000
```

### The most useful feel dials
- `lateral_grip` — cornering bite (higher = grips tighter corners at all speeds).
- `drive_accel` / `drag_coef` — launch + top speed.
- `gravity` — heaviness / jump feel.
- `drift_carve` — **drift tradeoff**: higher = sharper corner-carve + stronger speedslide but
  re-grips faster when held off-brake; lower = holds the slide longer but slides wider.
- `inertia_tensor_scale.y` + `steer_rate` — **smoothness** (higher inertia / lower rate = calmer).
- `drift_grip_min` / `drift_brake_gain` — how easily / how far the rear breaks loose.

## Verified (headless, 120 Hz)
0→100 **2.22 s** · 0→200 **5.6 s** · flat-out top **~486 km/h** (higher on slopes/boost) · braking
100→0 **~14 m** · full-steer @180 **0.5° sideslip, 2.7 G — planted** · low-speed cornering **~4 G,
nimble** · brake-drift **carves ~38–41° + scrubs, recovers** · speedslide **+28 km/h over 3 s** ·
countersteer **cancels** · grass top **~72 km/h** · donut/standstill-spin **prevented** · reverse
**throttle brakes it → drives forward**.

## Key lessons / gotchas (don't re-break these)
- **Don't grip-limit the steering angle** — TM doesn't; it makes the car un-nimble and kills drift
  rotation. The grip cap does the limiting.
- **Never use a steer-toward-velocity yaw term** — it fights turn-in (car won't turn).
- **Steering is surface-independent** — surface affects *sliding* (grip cap) + *speed* (drag), NOT
  how well you point the car. Surface-scaling the yaw target wrongly killed grass/dirt steering.
- **Yaw target = min(grip, geometry)** — using grip/v alone explodes at standstill → instant spin.
- **Apply lateral force at COM height** — at ground level it rocks the chassis = "vibration".
- **120 Hz, not 100** — avoids 60fps judder.
- **Drift maintain ⟷ carve/speedslide is a genuine tradeoff** (the carve that corners is the same
  thing that re-aligns a held slide). Exposed as `drift_carve`; don't chase "holds forever AND
  carves hard" — they're coupled. (See roadmap for the explicit-angle approach if revisited.)
- **Adding yaw torque does NOT make a drift — it makes a tighter GRIP corner.** A drift = the rear
  loses grip so the velocity keeps going while the nose turns. Rotating the nose faster just lets the
  front grip + carve drag the velocity around (velocity_swept ↑, sideslip ↓). Build slides by SHEDDING
  grip, never by torquing yaw. (Tried a drift-turn-in torque; it killed the slide. Reverted.)
- **A committed slide needs an EQUILIBRIUM or it spins.** A constant-high "commit" shed makes every
  drift run away to 70–90°. The `drift_hold_target` taper (loose below, re-grip above) gives it a
  stable angle. This also keeps the shallow speedslide shallow.
- **At speed the yaw is grip-capped** (`desired_yaw`), so a slide can't build from a short input until
  braking scrubs speed down. The fix that lets a brake-tap slide at speed: fade the stability assist
  by **drift intent** (release it when you commit), not only by the sideslip you haven't built yet.
- **Keyboard steering must be ASYMMETRIC** (slow ramp-in, fast return/counter). Symmetric digital→analog
  ramping is why keyboard "feels worse than controller" — corrections lag → oscillation. TM is a
  keyboard-first game precisely because Nadeo got this asymmetry right. Don't make the ramp symmetric.
- **Brake doubles as reverse at standstill** — a held-brake testbench looks like a 160° "spin"
  (it's just reversing). Measure drift behaviour only while moving forward.
- **Two Godot instances fight over `.godot/` import lock** — a headless run can hang while the editor
  is open (first run only). Kill + rerun, or close the editor.

## Testbenches (`src/testbench/`, run headless)
`"/Applications/Godot.app/Contents/MacOS/Godot" --headless --path . res://src/testbench/<name>.tscn`
- `acceleration` (0–100 / top), `braking`, `skidpad`, `corner90/150` + `highsteer` (grip vs whip),
  `drift` (carve + scrub), `drift_tap` (brake-TAP initiation latency + hold), `drift_control`
  (maintain + countersteer), `speedslide` (gain), `donut` (anti-donut), `reverse`,
  `grass_low` / `dirt_low` / `grass_accel` (surfaces), `boost` (turbo pads: per-tier gain ranks
  Normal<Super<Ultra; Ultra pushes past the flat-out top).
