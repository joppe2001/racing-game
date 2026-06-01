class_name InputController extends RefCounted

# Phase 8: raw input → smoothed driver commands. Keyboard action strengths are digital
# (0/1), so without shaping the car snaps to full lock / full throttle instantly. This
# applies a center-desensitizing curve + rate smoothing to steering and asymmetric ramps
# to throttle/brake. Analog (controller) input flows through the same path; a small
# deadzone guards stick drift. All feel constants come from the CarTuning resource.

const DEADZONE := 0.08

var _tuning: CarTuning

# Smoothed driver commands, read by the car each tick.
var throttle: float = 0.0
var brake: float = 0.0
var steer: float = 0.0  # normalized -1..1, curved + smoothed (+ = left)

func _init(tuning: CarTuning) -> void:
	_tuning = tuning

func update(delta: float) -> void:
	process_raw(delta,
		Input.get_action_strength("throttle"),
		Input.get_action_strength("brake"),
		Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right"))

# Shape raw [-1..1] inputs into smoothed commands. Split out from update() so the feel
# math is verifiable without live Input.
func process_raw(delta: float, raw_throttle: float, raw_brake: float, raw_steer: float) -> void:
	# Throttle/brake ramp toward the raw target, releasing faster than they apply.
	throttle = _ramp(throttle, raw_throttle, delta)
	brake = _ramp(brake, raw_brake, delta)

	# Steering: deadzone → curve (soft center) → rate smoothing.
	var dz := _apply_deadzone(raw_steer)
	var target := signf(dz) * pow(absf(dz), _tuning.steer_curve_exponent)
	steer = move_toward(steer, target, _tuning.steer_smoothing_rate * delta)

func _ramp(current: float, target: float, delta: float) -> float:
	var rate := _tuning.throttle_ramp_up if target > current else _tuning.throttle_ramp_down
	return move_toward(current, target, rate * delta)

static func _apply_deadzone(v: float) -> float:
	if absf(v) < DEADZONE:
		return 0.0
	# Rescale so output ramps from 0 just past the deadzone (no step at the edge).
	return signf(v) * (absf(v) - DEADZONE) / (1.0 - DEADZONE)

# Speed-sensitive front lock, shared by the live and testbench input paths so both turn
# by the same angle at a given speed. speed in m/s; returns the steer angle in radians.
static func steer_angle_rad(steer_cmd: float, speed: float, tuning: CarTuning) -> float:
	var t := clampf(speed / tuning.steer_speed_full_ease, 0.0, 1.0)
	var max_deg := lerpf(tuning.steer_max_angle_lowspeed_deg, tuning.steer_max_angle_highspeed_deg, t)
	return steer_cmd * deg_to_rad(max_deg)
