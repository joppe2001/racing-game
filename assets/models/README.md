# Models

Drop a car model here and tell me the filename — I'll wire it into `src/car/car.tscn`
(scale it to fit, orient the front to −Z, align the wheels so they still spin/compress, hook
up materials, and remove the primitive body). Physics/collision are untouched; the model is
purely cosmetic.

## What to download (all CC0 = safe to ship)
- **poly.pizza** — search "car", filter to CC0, hit **Download → GLB**. Easiest, single file.
- **Kenney Car Kit** — https://kenney.nl/assets/car-kit (CC0). Pick a car; use the `.glb`.
- **Quaternius** — https://quaternius.com (CC0 vehicle packs).

## Format
- **GLB preferred** (single self-contained file, native Godot import).
- glTF (`.gltf` + `.bin` + textures) also fine — keep all the files together.
- OBJ works but has no node hierarchy (harder to separate wheels). FBX needs extra setup — avoid if you can.

## Fits best
A sports/race-car shape roughly **~1.9 m wide × ~4 m long** drops in cleanly (that's the
current footprint). I'll scale whatever you pick to match, so don't sweat it.

## Steps
1. Put the file here, e.g. `assets/models/car.glb`.
2. Open the project in the Godot editor once so it imports (creates the `.import` sidecar).
3. Tell me the filename. A screenshot of it in the editor helps me get the orientation/scale
   right first try (some models face +Z or +X, or are in cm not metres).

## License
CC0 / public-domain is safest. If a model needs attribution, note its source + author here.

## Current model
- `sports_car.glb` — "Sports Car 3D Model" (user-provided). ~1.87 × 1.20 × 3.93 m, sits on the
  ground at the origin, FRONT faces +Z (rotated 180° in car.tscn to our −Z forward). Body +
  separate front wheels + a combined rear-wheel mesh. Wired in `src/car/car.tscn` as `CarModel`
  (instance, scale 1.0, y = −1.24 to ground it); the primitive body + primitive wheel visuals
  are hidden. Physics (collision box + raycast wheels) is unchanged.
  > Confirm the source's licence before shipping and add attribution here if required.
