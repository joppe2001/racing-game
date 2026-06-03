#!/usr/bin/env python3
"""A/B physics diff: compare two per-tick CSVs from the ab_* harnesses.

Usage:
    python3 tools/ab_diff.py BASELINE.csv OTHER.csv [--label "godot vs jolt"]

Reports, per channel, the max and mean absolute delta between aligned ticks, plus a
few headline trajectory numbers. Designed to be read against a same-backend
"noise floor" run first: any GodotPhysics-vs-Jolt delta should be judged relative to
the GodotPhysics-vs-GodotPhysics delta, not against zero.
"""
import csv
import sys
import math

CHANNELS = ["px", "py", "pz", "vx", "vy", "vz", "wx", "wy", "wz",
            "speed_kmh", "yaw", "sideslip", "susp", "inertiay", "drift"]


def load(path):
    with open(path, newline="") as fh:
        rows = list(csv.DictReader(fh))
    return rows


def fnum(row, key):
    try:
        return float(row[key])
    except (KeyError, ValueError):
        return float("nan")


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    base_path, other_path = sys.argv[1], sys.argv[2]
    label = "A vs B"
    if "--label" in sys.argv:
        label = sys.argv[sys.argv.index("--label") + 1]

    base = load(base_path)
    other = load(other_path)
    n = min(len(base), len(other))
    if len(base) != len(other):
        print(f"WARN: row count differs base={len(base)} other={len(other)} "
              f"-> comparing first {n} ticks (trajectories already diverged)")

    max_abs = {c: 0.0 for c in CHANNELS}
    sum_abs = {c: 0.0 for c in CHANNELS}
    max_tick = {c: 0 for c in CHANNELS}
    first_div_tick = None

    for i in range(n):
        b, o = base[i], other[i]
        # 3D position drift magnitude, used to mark first meaningful divergence
        dpos = math.dist(
            (fnum(b, "px"), fnum(b, "py"), fnum(b, "pz")),
            (fnum(o, "px"), fnum(o, "py"), fnum(o, "pz")),
        )
        if first_div_tick is None and dpos > 0.01:
            first_div_tick = i
        for c in CHANNELS:
            d = abs(fnum(b, c) - fnum(o, c))
            if not math.isnan(d):
                sum_abs[c] += d
                if d > max_abs[c]:
                    max_abs[c] = d
                    max_tick[c] = i

    print(f"\n=== A/B DIFF: {label} ===")
    print(f"baseline={base_path}")
    print(f"other   ={other_path}")
    print(f"aligned ticks={n}")
    if first_div_tick is not None:
        t = fnum(base[first_div_tick], "time")
        print(f"first >1cm position divergence: tick {first_div_tick} (t={t:.3f}s)")
    else:
        print("no >1cm position divergence over the whole run")
    print(f"\n{'channel':<10} {'max|Δ|':>14} {'mean|Δ|':>14} {'@tick':>8}")
    for c in CHANNELS:
        mean = sum_abs[c] / n if n else 0.0
        print(f"{c:<10} {max_abs[c]:>14.5f} {mean:>14.5f} {max_tick[c]:>8d}")

    # Headline endpoints
    def endpoint(rows, key):
        return fnum(rows[min(n, len(rows)) - 1], key)
    print("\nendpoint (last aligned tick):")
    print(f"  speed_kmh  base={endpoint(base,'speed_kmh'):.2f}  other={endpoint(other,'speed_kmh'):.2f}")
    print(f"  pos        base=({endpoint(base,'px'):.2f},{endpoint(base,'py'):.2f},{endpoint(base,'pz'):.2f})"
          f"  other=({endpoint(other,'px'):.2f},{endpoint(other,'py'):.2f},{endpoint(other,'pz'):.2f})")
    print(f"  inertiay   base={endpoint(base,'inertiay'):.4f}  other={endpoint(other,'inertiay'):.4f}"
          f"   {'<-- READBACK MATCHES' if abs(endpoint(base,'inertiay')-endpoint(other,'inertiay'))<1e-6 else '<-- READBACK DIFFERS!'}")


if __name__ == "__main__":
    main()
