# Driving-Physics Roadmap — Not Yet Implemented

TM driving mechanics we found in the research but haven't built yet (gameplay/track features like
UI, ghosts, and menus are out of scope here — this is *driving physics* only). Roughly ordered by
impact on the core feel. See [tm-research-findings.md](tm-research-findings.md) for the source facts.

## High impact (closest to the core TM feel)

### 1. Boosters / turbo pads + speed pads — ✅ DONE (2026-06-03)
TM has boost pads (contact materials **Turbo=7 / Turbo2=26 / TurboRoulette=30**) and turbo levels
**None / Normal / Super / Ultra (+ Roulette)** with a `TurboPercent` ramp; TM2020 adds the **Reactor**
(sustained forward boost + extra air control, `ReactorBoostLvl` / `ReactorAirControl`). Magnitudes
aren't public.
- *Implemented:* `src/track/boost_pad.gd` is an **Area3D** turbo pad (a pure trigger — the wheel
  raycasts ignore areas, so the car keeps riding the road under it). `body_entered` → the car's
  `apply_boost_level(level)` (`car.gd`). Three tiers (Normal/Super/Ultra) map to
  `boost_accel_normal/super/ultra` in `CarTuning`; the kick is applied along horizontal **travel**
  (adds speed without yawing; nose-aligned from a near stop) and **tapers full→0** over
  `boost_duration`. Cleared on respawn; `is_boosting()` telemetry exposed for HUD/FX. Placed in the
  in-game track editor (Mode button cycles POINTS → RAMPS → BOOST Normal/Super/Ultra), persisted to
  `user://track_boosts.json` exactly like ramps. Validated headless (`src/testbench/boost.tscn`):
  gains rank Normal +88 < Super +123 < Ultra +167 km/h, and an Ultra pad slings the car from its
  486 km/h flat-out top to **654 km/h** — boosters exceed natural top speed as intended.
- *Not done (later):* the TM2020 **Reactor** (sustained while-on-pad force + raised air-yaw
  authority) — the current pad is a single decaying impulse on entry, not a sustained zone.

### 2. True speedslide curve (surface-specific optimal angle)
We approximate the speedslide as a fixed-angle boost (`speedslide_angle` 17°). The real optimal angle
is **inversely proportional to the surface's max slide friction** (so dirt/grass want a *shallower*
angle than road) and the gain/loss is a smooth curve around it.
- *Implement:* make `speedslide_angle` a function of speed + surface (`∝ 1/μ_slide`); shape the gain
  as the reverse-engineered `speedslide_quality` curve rather than a triangle. Reference: SilasDo's
  trainer (the "ideal line" = `velocity × surface_normal`).

### 3. Off-brake indefinite drift hold (the maintain tradeoff)
Today a held slide re-grips because the **carve** (which corners + speedslides) also re-aligns the
velocity — exposed as the `drift_carve` tradeoff dial. A cleaner solution that decouples them:
**explicit drift-angle control** — the rear tires *target* a non-zero sideways velocity (the chosen
angle) while the stability rotates the nose through the corner.
- *Status: attempted 3 ways (2026-06-03), all reverted — hold and carve are genuinely coupled here.*
  (a) **rear-target-velocity**: held the angle but the nose didn't rotate through the corner → slid
  wide (~6° carve) + broke the speedslide. (b) **offset-carve + shed grip on BOTH axles**: held a bit
  longer but the car slid STRAIGHT (front shed too → nothing pulled the velocity around → no turn-in)
  + over-boosted the speedslide. (c) **asymmetric shed (rear 0.2 / front 0.7)**: too much oversteer →
  spun. Kept the **carve model** (carve ~40° + speedslide + countersteer + holds *through a corner*);
  `drift_carve` is the hold⟷carve dial. A real fix likely needs a combined-slip tire model (friction
  opposing the full slip vector) instead of the "kill lateral velocity" cap — bigger than a tuning
  pass. **Bug fixed during this:** scrub + speedslide were applied TWICE (duplicate block); after
  de-duping, `slide_scrub`/`speedslide_boost` were doubled (24/22) to preserve the feel.

### 4. Per-surface speed caps
We use one global `max_speed` (~1000 km/h). TM caps per surface: road 1000, dirt 900, grass 500–800,
plastic 999, ice low.
- *Implement:* `SurfaceType.max_speed(t)`; clamp horizontal speed to the avg of the grounded wheels'
  surface caps in `_apply_speed_cap`.

## Medium impact (surface character + techniques)

### 5. Ice + special low-grip surfaces
Ice (`contact_material` 3) is near-zero grip with its own "iceslide" technique; we model it only as a
low `GRIP_MULT` (0.12). TM ice has distinct behaviour (you must iceslide at a specific angle to
accelerate; old wiggle exploits were patched).
- *Implement:* very low lateral grip + low drag + an ice-specific slide-accel; possibly its own
  `is_icing` flag per wheel (Openplanet exposes `Icing`).

### 6. Neoslide (sub-191 km/h asphalt slide initiation)
TM lets you break grip below the normal brake-slide threshold with a steer→release→steer+brake
sequence. We just have brake×steer + handbrake. A neoslide-style low-speed initiation (and the
grip-snap-back speed burst on release) would add depth.

### 7. Wiggle (micro-speedslide chaining)
Rapid small left-right inputs chain micro-slides for faster accel on loose surfaces. Would emerge
naturally once the surface-specific speedslide (#2) is in, but worth verifying.

### 8. Wallbang / wall contact (proper)
We set low collision friction + zero bounce so walls roughly slide. TM's wallbang deliberately
redirects velocity along the wall to turn sharply. A dedicated wall-contact handler (detect lateral
contact via the chassis collider normal, reflect/redirect the tangential velocity, expose
`has_any_lateral_contact`) would make wall-riding/redirect techniques work.

## Lower impact (advanced glitches / niche)

### 9. Noseboost / nosebug
Above ~390 km/h, the nose touching ground while holding bug-slide inputs nets acceleration; below
~80 km/h it doesn't trigger. A TAS-level technique — only worth it for authenticity.

### 10. Bobsleigh / banked special modes
TM winter bobsleigh had a specific steering optimum (~35–40% of lock pre-2022 patch). Niche.

### 11. Uberbug and other collision-launch glitches
Bugs, not features — intentionally skip for a clean game.

## Engine / drivetrain
The gears + RPM are currently **cosmetic** (drive a tachometer/audio, derived from speed). TM's
gearing is largely automatic and the force model is band-based (which we replicate), so a real
drivetrain isn't needed for feel — only add one if you want gear-dependent acceleration nuance or
engine-braking. (We deliberately deleted the old Pacejka/gearbox sim.)

## Determinism / replays
TM's 100 Hz determinism enables ghosts/replays and TAS. We run 120 Hz with `linear_velocity`
manipulation (speed cap, drift carve, stiction) which is *not* bit-deterministic. If ghosts/replays
or press-forward validation are ever wanted, that needs a fixed 100 Hz deterministic step with no
`Date/random` and recorded inputs — a separate effort from feel.

## Terrain interaction (partially there)
Slopes/ramps: gravity along the surface already lets you gain speed downhill and bleed it uphill
(the drive direction projects onto the ground normal). Loops / wallrides / bank transitions mostly
"just work" via the raycast suspension + the upright tendency, but haven't been stress-tested — worth
a pass once tracks have verticality.
