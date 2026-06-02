class_name InputController extends RefCounted

# Phase 8: raw input → smoothed driver commands. Keyboard action strengths are digital
# (0/1), so without shaping the car snaps to full lock / full throttle instantly. This
# applies a center-desensitizing curve + rate smoothing to steering and asymmetric ramps
# to throttle/brake. Analog (controller) input flows through the same path; a small
# deadzone guards stick drift. All feel constants come from the CarTuning resource.

const DEADZONE := 0.08
const ANALOG_STEER_RATE := 30.0  # near-instant: an analog stick already provides the ramp, so don't add keyboard-rate lag

var _tuning: CarTuning
var _trigger_signed: Dictionary = {}  # axis → true once seen resting negative (a -1..1 trigger)

# Smoothed driver commands, read by the car each tick.
var throttle: float = 0.0
var brake: float = 0.0
var steer: float = 0.0  # normalized -1..1, curved + smoothed (+ = left)

func _init(tuning: CarTuning) -> void:
	_tuning = tuning

func update(delta: float) -> void:
	# Steering value comes from the actions (combines stick axis + keyboard correctly).
	var raw_throttle := Input.get_action_strength("throttle")
	var raw_brake := Input.get_action_strength("brake")
	var raw_steer := Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	# Read pad triggers DIRECTLY so the FULL pull is analog throttle/brake, regardless of whether
	# the controller reports triggers as 0..1 or -1..1 (the InputMap binding only catches the top
	# half of a -1..1 trigger → feels barely-there). Keyboard still wins via max() when pressed.
	var analog := false
	for dev in Input.get_connected_joypads():
		raw_throttle = maxf(raw_throttle, _read_trigger(JOY_AXIS_TRIGGER_RIGHT, Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT)))
		raw_brake = maxf(raw_brake, _read_trigger(JOY_AXIS_TRIGGER_LEFT, Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)))
		if absf(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)) > DEADZONE:
			analog = true  # stick is steering → track near-instantly (its travel is the ramp)
	process_raw(delta, raw_throttle, raw_brake, raw_steer, analog)

# Normalize a raw trigger reading to 0..1 across its FULL physical travel. Pads report triggers
# as either 0..1 (rest 0) or -1..1 (rest -1); we flag the signed kind the first time we see a
# clearly-negative value (which happens immediately at rest on such a pad) and remap it so a
# half-pull gives ~50% — not 0% as the naive binding would.
func _read_trigger(axis: int, raw: float) -> float:
	if raw < -0.1:
		_trigger_signed[axis] = true
	if _trigger_signed.get(axis, false):
		return clampf((raw + 1.0) * 0.5, 0.0, 1.0)
	return clampf(raw, 0.0, 1.0)

# Shape raw [-1..1] inputs into smoothed commands. Split out from update() so the feel
# math is verifiable without live Input. analog=true (controller stick) tracks near-instantly;
# keyboard uses the slower tuning rate so digital 0/1 input isn't twitchy.
func process_raw(delta: float, raw_throttle: float, raw_brake: float, raw_steer: float, analog: bool = false) -> void:
	# Throttle/brake ramp toward the raw target, releasing faster than they apply.
	throttle = _ramp(throttle, raw_throttle, delta)
	brake = _ramp(brake, raw_brake, delta)

	# Steering: deadzone → curve (soft center) → rate smoothing (fast for stick, slow for keys).
	var dz := _apply_deadzone(raw_steer)
	var target := signf(dz) * pow(absf(dz), _tuning.steer_curve_exponent)
	var rate := ANALOG_STEER_RATE if analog else _tuning.steer_smoothing_rate
	steer = move_toward(steer, target, rate * delta)

func _ramp(current: float, target: float, delta: float) -> float:
	var rate := _tuning.throttle_ramp_up if target > current else _tuning.throttle_ramp_down
	return move_toward(current, target, rate * delta)

static func _apply_deadzone(v: float) -> float:
	if absf(v) < DEADZONE:
		return 0.0
	# Rescale so output ramps from 0 just past the deadzone (no step at the edge).
	return signf(v) * (absf(v) - DEADZONE) / (1.0 - DEADZONE)

const WHEELBASE := 3.4   # front-to-rear axle spacing (wheels at z = ±1.7)
const AIR_DENSITY := 1.225

# GRIP-LIMITED steering: full steer = the tightest turn the tires can actually hold at this
# speed, so the front never gets commanded past its grip peak and washed out. The grip-able
# Ackermann angle for radius R is atan(L/R) where R = v² / a_lat_max; a_lat_max rises with
# downforce, so you can carve harder the faster you go. Capped by the mechanical lock at low
# speed. Shared by the live + testbench paths and the yaw assist's target.
static func steer_angle_rad(steer_cmd: float, speed: float, tuning: CarTuning) -> float:
	var peak_lat := 1.4
	if tuning.tire_model != null:
		peak_lat = tuning.tire_model.peak_lat_grip
	var downforce_g := 0.5 * AIR_DENSITY * tuning.downforce_area_cl * speed * speed / (tuning.mass * 9.81)
	var a_lat_max := peak_lat * 9.81 * (1.0 + downforce_g)  # m/s² of lateral grip incl. downforce
	# Kinematic angle for the grip-limited radius + the working slip the front needs to make
	# near-peak force. So full steer drives the front to ~peak grip (carves hard) without
	# pushing past it into washout.
	var grip_angle := atan(WHEELBASE * a_lat_max / maxf(speed * speed, 1.0)) + deg_to_rad(4.0)
	var max_angle := minf(deg_to_rad(tuning.steer_max_angle_lowspeed_deg), grip_angle)
	return steer_cmd * max_angle
