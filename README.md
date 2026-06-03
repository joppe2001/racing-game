<h1 align="center">Racing Game</h1>

<p align="center">An arcade racer built in Godot 4, with handling reverse-engineered from Trackmania's Stadium car.</p>

<p align="center">
  <img src="screenshots/car.png" width="680" alt="The car, a Porsche 992 GT3 R in a pink livery">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Godot-4.6-478CBF?logo=godotengine&logoColor=white" alt="Godot 4.6">
  <img src="https://img.shields.io/badge/language-GDScript-355570" alt="GDScript">
  <img src="https://img.shields.io/badge/physics-Jolt-E8743B" alt="Jolt physics">
  <img src="https://img.shields.io/badge/status-in%20development-yellow" alt="Status">
</p>

## About

I wanted a racer that feels like Trackmania: instant, weighty, forgiving at the limit, and rewarding to master. The handling is not a generic vehicle node. It is a custom model where every force is summed into a single `RigidBody3D` at a fixed 120 Hz tick, which is the same shape the real game uses. The drift is not a button and not a state. It emerges when the lateral grip cap runs out for the speed and angle you are asking for.

Everything here is built from scratch: the physics, an in-game track editor, the cameras, the audio, the HUD, and the visual effects.

## Features

- Custom arcade physics, no `VehicleBody3D`. Speed-banded drive force, a speed-dependent grip cap, brake-slide and handbrake drift, speedslide, and air control.
- Draw your own tracks in-game. A spline-based editor builds a smooth road with collision, lane markings, and kerbs as you place points. You can drop ramps and boost pads on it too.
- Four surfaces with their own grip and drag: asphalt, dirt, grass, ice.
- Three cameras (chase, hood, bumper) with speed-reactive FOV and G-force shake.
- Engine, tire, and wind audio driven by RPM and slip.
- Time-trial loop with checkpoints and lap timing.
- Speed effects: zoom blur, chromatic aberration, speed lines, tire smoke, and skid marks.
- A real car model (Porsche 992 GT3 R) with suspension travel on the wheels.

## The physics

The model is ported from the Trackmania community's reverse-engineering work (TMInterface, TM-AlgoCrack, Linesight, Openplanet, and the wikis). Two things define the feel:

1. **Drive force tapers by speed band.** Strong off the line, then progressively weaker, almost nothing near the top. That is the arcade acceleration curve.
2. **Lateral grip is a hard cap that shrinks with speed.** Below it the car rails. Above it the wheel slides. That is why the car carves hard and then snaps into a drift instead of washing out gradually.

It runs on the Jolt physics backend. I validated the move off the default backend with an A/B harness (in `_ab/`) that records the car state every physics tick and diffs two runs. Normal driving came out bit-identical between backends, which makes sense: the feel lives in the force code, not the solver. The headless testbenches hit the targets I was aiming for:

| Metric | Result |
| --- | --- |
| 0 to 100 km/h | 2.22 s |
| Top speed | about 486 km/h |
| Braking 100 to 0 km/h | about 14.5 m |

The full writeup lives in [`docs/physics/`](docs/physics): the research findings, how it is implemented, and what is still on the list.

## Getting started

You need Godot 4.6 (standard build, no C#).

```bash
git clone https://github.com/joppe2001/racing-game.git
cd racing-game
godot --path .
```

Or open the folder in the Godot editor and press Play.

## Controls

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Throttle | W | Right trigger |
| Brake and reverse | S | Left trigger |
| Steer | A and D | Left stick |
| Handbrake | Space | A |
| Shift up and down | E and Q | Bumpers |
| Switch camera | Tab | Y |
| Look back | C | B |
| Reset to last checkpoint | R | X |

## Testing

The handling is checked with headless testbenches that print their numbers, so you do not have to drive to verify a change:

```bash
godot --headless --path . res://src/testbench/acceleration.tscn
godot --headless --path . res://src/testbench/braking.tscn
godot --headless --path . res://src/testbench/skidpad.tscn
```

More of them cover drift, speedslide, donuts, and each surface. The physics A/B harness is in `_ab/`, with a diff tool at `tools/ab_diff.py`.

## Project layout

```
src/car/        car.gd (the model), wheel.gd (raycast suspension), tm_grip.gd (force curves), tuning/
src/track/      track editor, spline road builder, checkpoints, lap timer, ramps, boost pads
src/camera/     chase, hood, bumper, manager
src/audio/      engine, tire, wind
src/fx/         screen effects, tire smoke, skid marks
src/ui/         HUD, tachometer
src/testbench/  headless handling tests
docs/physics/   research, implementation, roadmap
```

## Roadmap

Done so far: the core handling, the four surfaces, drift and speedslide, air control, the in-game track editor, ramps, and boost pads.

Next up:

- Ghost replays for time trial, recorded as transform playback (the sim is not bit-deterministic across machines, so input replay is off the table for now)
- Per-surface speed caps
- A proper ice slide and the low-speed neoslide initiation
- Wall redirect (wallbang) handling

## Notes on assets and IP

This is a personal, non-commercial project I built to learn. The handling is inspired by Trackmania but uses no Nadeo code or assets. The car model and audio belong to their original creators and keep their own licenses. Trackmania and Porsche are trademarks of their respective owners.

## License

No open license. All rights reserved. You are welcome to read the code and learn from it. Please ask before reusing it.
