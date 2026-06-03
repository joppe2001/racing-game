class_name InputController extends RefCounted

# Raw input → smoothed driver commands. Keyboard action strengths are digital (0/1), so without
# shaping the car snaps to full lock / full throttle instantly. This applies rate smoothing to
# steering and asymmetric ramps to throttle/brake. Analog (controller) input flows through the
# same path; pad triggers are read directly so the full pull is analog regardless of 0..1 vs
# -1..1 reporting. The TM grip model handles how steering translates to cornering, so there is
# no grip-limited steering here anymore — just clean, smoothed commands.

const DEADZONE := 0.08
const ANALOG_STEER_RATE := 30.0  # near-instant: an analog stick already provides its own ramp

var _tuning: CarTuning
var _trigger_signed: Dictionary = {}  # axis → true once seen resting negative (a -1..1 trigger)

# Smoothed driver commands, read by the car each tick.
var throttle: float = 0.0
var brake: float = 0.0
var steer: float = 0.0  # normalized -1..1 (+ = left)

func _init(tuning: CarTuning) -> void:
	_tuning = tuning

func update(delta: float) -> void:
	var raw_throttle := Input.get_action_strength("throttle")
	var raw_brake := Input.get_action_strength("brake")
	var raw_steer := Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	var analog := false
	for dev in Input.get_connected_joypads():
		raw_throttle = maxf(raw_throttle, _read_trigger(JOY_AXIS_TRIGGER_RIGHT, Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT)))
		raw_brake = maxf(raw_brake, _read_trigger(JOY_AXIS_TRIGGER_LEFT, Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)))
		if absf(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)) > DEADZONE:
			analog = true
	process_raw(delta, raw_throttle, raw_brake, raw_steer, analog)

# Normalize a raw trigger reading to 0..1 across its FULL travel (pads report 0..1 or -1..1).
func _read_trigger(axis: int, raw: float) -> float:
	if raw < -0.1:
		_trigger_signed[axis] = true
	if _trigger_signed.get(axis, false):
		return clampf((raw + 1.0) * 0.5, 0.0, 1.0)
	return clampf(raw, 0.0, 1.0)

# Shape raw [-1..1] inputs into smoothed commands. Split out so feel is testable without Input.
func process_raw(delta: float, raw_throttle: float, raw_brake: float, raw_steer: float, analog: bool = false) -> void:
	throttle = _ramp(throttle, raw_throttle, delta)
	brake = _ramp(brake, raw_brake, delta)
	var target := _apply_deadzone(raw_steer)
	var rate: float
	if analog:
		rate = ANALOG_STEER_RATE  # an analog stick already provides its own ramp
	else:
		# ASYMMETRIC keyboard ramp (the TM feel): slow when BUILDING into a turn (same direction,
		# growing magnitude) but FAST when returning to centre or flipping to countersteer — so
		# straightening and slide-catching are immediate while turn-in stays smooth/feather-able.
		var building := absf(target) > absf(steer) and (steer == 0.0 or signf(target) == signf(steer))
		rate = _tuning.steer_smoothing_rate if building else _tuning.steer_return_rate
	steer = move_toward(steer, target, rate * delta)

func _ramp(current: float, target: float, delta: float) -> float:
	var rate := _tuning.throttle_ramp_up if target > current else _tuning.throttle_ramp_down
	return move_toward(current, target, rate * delta)

static func _apply_deadzone(v: float) -> float:
	if absf(v) < DEADZONE:
		return 0.0
	return signf(v) * (absf(v) - DEADZONE) / (1.0 - DEADZONE)
