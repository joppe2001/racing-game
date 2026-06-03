class_name TMGrip extends RefCounted

# Reverse-engineered Trackmania force-SHAPE curves (Stadium car), normalized so a single
# master "accel" tuning scales the absolute magnitude. The shapes are the heart of the
# Trackmania feel and come from TM-AlgoCrack's reverse-engineered Stadium model, cross-verified
# by the Linesight RL project (both read TMInterface, Donadigo's tool, which exposes the game's
# raw physics state). Two facts define the feel:
#
#   1. DRIVE force tapers in speed BANDS — strong off the line, progressively weaker, almost
#      nothing past 800 km/h. This is why the car launches hard then crawls toward top speed.
#      TM raw units (force): 0-100→16, 100-200→11, 200-400→7, 400-800→5.5, 800+→1 km/h.
#      Piecewise-constant within each band (the engine quantizes it — not interpolated).
#
#   2. Max LATERAL grip is a CAP that shrinks with forward speed. Below it the tire kills
#      sideways velocity (the car rails); above it the wheel slides (the drift). TM-AlgoCrack
#      interpolates this one: MaxSideFriction(km/h) = interp([0,100,200,300,400,500],
#      [80,80,75,67,60,55]). Normalized to the low-speed value (80) below.
#
# Sources: github.com/TomashuTTTT7/TM-AlgoCrack (cracks/speedslide_crack.py),
#          github.com/Linesight-RL/linesight (trackmania_rl/reward_shaping.py).

# Drive-force factor by forward speed band (km/h lower edges → factor, relative to 0-100 = 1.0).
const DRIVE_BAND_SPEED := [0.0, 100.0, 200.0, 400.0, 800.0]
const DRIVE_BAND_FACTOR := [1.0, 0.6875, 0.4375, 0.34375, 0.0625]

# Lateral-grip falloff vs forward speed (km/h → factor, relative to the low-speed cap = 1.0).
const GRIP_SPEED := [0.0, 100.0, 200.0, 300.0, 400.0, 500.0]
const GRIP_FACTOR := [1.0, 1.0, 0.9375, 0.8375, 0.75, 0.6875]
const GRIP_FACTOR_FLOOR := 0.6  # flat-extrapolate past 500 km/h, never below this

# Piecewise-CONSTANT drive factor (TM quantizes the drive force per band).
static func drive_factor(speed_kmh: float) -> float:
	var s := absf(speed_kmh)
	var f := float(DRIVE_BAND_FACTOR[0])
	for i in DRIVE_BAND_SPEED.size():
		if s >= float(DRIVE_BAND_SPEED[i]):
			f = float(DRIVE_BAND_FACTOR[i])
		else:
			break
	return f

# INTERPOLATED lateral-grip falloff (TM-AlgoCrack interpolates the side-friction cap).
static func grip_factor(speed_kmh: float) -> float:
	return _interp(GRIP_SPEED, GRIP_FACTOR, absf(speed_kmh), GRIP_FACTOR_FLOOR)

static func _interp(xs: Array, ys: Array, x: float, floor_y: float) -> float:
	if x <= float(xs[0]):
		return float(ys[0])
	for i in range(1, xs.size()):
		if x < float(xs[i]):
			var x0 := float(xs[i - 1])
			var t := (x - x0) / (float(xs[i]) - x0)
			return lerpf(float(ys[i - 1]), float(ys[i]), t)
	return maxf(float(ys[ys.size() - 1]), floor_y)
