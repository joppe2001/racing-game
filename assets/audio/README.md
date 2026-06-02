# Audio assets

The game synthesizes placeholder audio in code, but `src/audio/car_audio.gd` will **load
real samples automatically** if you drop them here. Each is optional — anything missing
falls back to the synth. After adding a file, open the project in the Godot editor once so
it imports (creates the `.import`), then it'll be used at runtime. Files are force-looped in
code, so you don't need to set loop in the import settings.

## Expected files (all loops)

| Path | What | Notes |
|---|---|---|
| `engine/rpm_low.ogg`  | engine at low RPM   | pitched by RPM in-game; a steady idle/low loop |
| `engine/rpm_mid.ogg`  | engine at mid RPM   | crossfaded in around 2000–5000 RPM |
| `engine/rpm_high.ogg` | engine at high RPM  | dominant above 5000 RPM |
| `wind.ogg`            | wind / air rush     | volume rises with speed |
| `tires/screech.ogg`   | tire screech / skid | plays when a wheel slips (drift/lock-up) |
| `tires/surface_asphalt.ogg` | tarmac roll hum | optional; per-surface bed |
| `tires/surface_dirt.ogg`    | gravel/dirt rumble | optional |
| `tires/surface_grass.ogg`   | grass swish | optional |
| `tires/surface_ice.ogg`     | faint ice hiss | optional |

A single decent engine loop copied to all three `rpm_*.ogg` already sounds far better than
the synth — the RPM crossfade + pitch shift do the rest.

## Free (CC0) sources
- **freesound.org** — filter to Creative Commons 0; search "engine loop", "tire screech", "wind loop"
- **kenney.nl** — free game asset packs (some engine/car audio), CC0
- **itch.io** — many free SFX packs (check each pack's license)

Mind the license: CC0 / public-domain is safest. Keep attribution notes here if a sound
requires it.

## Current sources (added by the user)
- `engine/rpm_{low,mid,high}.ogg` — three segments of "Mini Cooper S 2019 Gear Shift
  Recording" across its first-gear rev sweep (low/mid/high RPM).
- `wind.ogg` — "Wind Loop by Kevin Klang".
- `tires/screech.ogg` — "Chrysler LHS Tire Squeal".
> Verify each source's license before shipping and add proper attribution here if required.
> The engine loops are arbitrary 2.5s cuts — re-trim to cleaner steady-RPM loops if they click.
