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

**In use — `porsche_992_gt3_r.glb`:** "Porsche 992 GT3 R" by **vecarz** (https://www.vecarz.com),
model by **MattDoesBlender**, via Sketchfab. Licensed **CC BY-NC-SA 4.0** — attribution required,
**non-commercial only**, modified versions must keep the same licence. Used here for a private,
non-distributed hobby build (confirmed 2026-06-03). ⚠️ It's also a Porsche trademark/design — do
**not** publish or sell it with the Porsche name attached. Swap to a CC0 / original car before any
public release.

## Current model
- `porsche_992_gt3_r.glb` — Porsche 992 GT3 R (see **License** above for credits/terms). Authored at
  true real-world scale but shrunk 100× on import (Sketchfab cm→m); model origin sits at the tyre
  contact plane and FRONT faces +Z. Wired in `src/car/car.tscn` as `CarModel`:
  `Transform3D(-92,0,0, 0,92,0, 0,0,-92, 0,-1.26,0)` — scale ×92 (→ 1.89 W × 1.15 H × 4.39 L m,
  matching the old footprint), 180° yaw (→ front to our −Z, left wheels to −X), y = −1.26 to ground
  it. Grounding verified headless via `src/testbench/grounding.tscn` (tyres rest on the road, ≈5 mm
  sink). ~489k tris — heavy but fine for a single car. Physics (collision box + raycast wheels) is
  unchanged; the primitive `Body` + raycast wheel visuals stay hidden.

  **Livery + wheels** are fixed up at runtime by `src/car/car_cosmetics.gd` (the `CarCosmetics` node
  in `car.tscn`), because the GLB ships both broken:
  - *Livery:* `EXT_Carpaint_Inst` has no texture in the GLB (flat gray factor) — 45 of 89 materials
    are textureless, which is why the raw import was white. The #77 AO skin is the loose atlas
    `assets/models/textures/pink_EXT_Skin_1.png`, painted for the body's UV1 — whose V sits in [1,2]
    and is flipped vs Godot. CarCosmetics overrides a StandardMaterial3D (skin +
    `uv1_scale.y = -1, uv1_offset.y = 2`, metallic 0) onto the carpaint surfaces. The other 44
    textured materials (tyres, glass, lights, decals) import fine straight from the GLB.
  - *Wheels:* the model's `WHEEL_LF/RF/LR/RR` pivots are identity with geometry baked off-origin, so
    CarCosmetics rotates each about its measured centre — all four SPIN by road speed (local X axle),
    front two also STEER (local Y) from `car.steer_angle_rad()`. Motion-blur rim duplicates hidden.
    (Brake discs/calipers sit under MAIN_BODY, not the wheel pivots, so they don't follow — they're
    hidden behind the rim anyway.)
- `sports_car.glb` — previous placeholder, kept in the repo (no longer referenced by `car.tscn`).
- Inspect/verify with the headless `tools/*.gd` probes — `measure_model` (AABB + node tree),
  `orient_model` (forward axis, L/R, wheelbase/track, ground), `inspect_materials`, `glb_json`,
  `uv_probe`, `wheel_probe`. Run: `Godot --headless --path . --script res://tools/<x>.gd -- <glb>`.
- See it rendered (headless can't): `Godot --path . res://tools/shoot.tscn` saves `tools/_shot.png`;
  add `-- <steer_deg>` to force a steer/spin close-up pose.
