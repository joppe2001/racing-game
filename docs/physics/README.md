# Physics Documentation

This project recreates **Trackmania (Stadium car) driving physics** in Godot 4 — acceleration, top
speed, the speed-dependent grip, surfaces, drift, speedslide, air control, and the edge cases.

## Read in this order

1. **[tm-research-findings.md](tm-research-findings.md)** — *what real Trackmania does.* The
   reverse-engineered model + numbers + sources (TMInterface, TM-AlgoCrack, Linesight, Openplanet,
   the wikis). This is the spec.
2. **[our-implementation.md](our-implementation.md)** — *how we built it.* Architecture, the force
   model, the drift system, the full tuning reference, verified numbers, and the hard-won lessons.
3. **[roadmap-unimplemented.md](roadmap-unimplemented.md)** — *driving physics still to do* (boosters,
   per-surface speed caps, ice/neoslide, wallbang, the true speedslide curve, the off-brake-hold
   tradeoff, …).

## TL;DR — what's in

- 1 rigid body + 4 raycast wheels, forces summed centrally (TM's model), 120 Hz.
- **Drive force tapers by speed band** → snappy launch, ~486 km/h flat-out, more on slopes/boost.
- **Lateral grip = a speed-dependent cap** → rails below it, snaps into a drift above it.
- **Brake-slide / handbrake drift** that *carves* corners; **speedslide** that *gains* speed at the
  optimal angle; **countersteer** cancels.
- **Surfaces:** grass/dirt/ice are slippery + slow (drag) but still steerable.
- **Air control** (steer→yaw, brake→airbrake); **reverse**; strong TM gravity.
- Edge cases handled: no standstill spin, no free donuts, no stuck-in-reverse.

## Where the code lives
`src/car/car.gd` (the model) · `src/car/wheel.gd` (suspension probe) · `src/car/tm_grip.gd` (force
curves) · `src/car/tuning/car_tuning.gd` (+ `default_tune.tres`, all dials) · `src/surface/surface_type.gd`.

## Verifying / tuning
Headless testbenches in `src/testbench/`:
```
"/Applications/Godot.app/Contents/MacOS/Godot" --headless --path . res://src/testbench/<name>.tscn
```
Names: `acceleration`, `braking`, `skidpad`, `corner90`, `corner150`, `highsteer`, `drift`,
`drift_control`, `speedslide`, `donut`, `reverse`, `grass_low`, `dirt_low`, `grass_accel`.

Feel can't be judged headless — the dials in `car_tuning.gd` (see the implementation doc's "most
useful feel dials") are meant to be tuned by driving.
