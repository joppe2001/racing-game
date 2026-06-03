extends Node3D

# Full drift-lifecycle diagnostic: induce a LEFT drift, then HOLD it (maintain), then COUNTERSTEER
# out. Logs signed sideslip the whole time so we can see: does it hold a stable angle (maintain),
# and does countersteer smoothly bring it back to ~0 (cancel)? + = drifting left.

var _car: Car
var _cam: Camera3D
var _phase: int = 0
var _phase_t: float = 0.0
var _hold_min: float = 999.0
var _hold_max: float = -999.0
var _hold_samples: Array = []
var _counter_start_ss: float = 0.0
var _counter_end_ss: float = 0.0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(1.0, 0.0, 0.0, 0.0)

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var p := _car.global_position
	_cam.global_position = p + Vector3(0.0, 9.0, 17.0)
	_cam.look_at(p + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _ss() -> float:  # signed, folded for reverse; + = velocity left of nose (drifting left)
	var v := _car.linear_velocity
	v.y = 0.0
	if v.length() < 3.0: return 0.0
	var fwd := -_car.global_transform.basis.z
	fwd.y = 0.0
	var a := rad_to_deg(fwd.normalized().signed_angle_to(v.normalized(), Vector3.UP))
	if a > 90.0: a -= 180.0
	elif a < -90.0: a += 180.0
	return a

func _kmh() -> float:
	return -_car.linear_velocity.dot(_car.global_transform.basis.z) * 3.6

func _physics_process(delta: float) -> void:
	var kmh := _kmh()
	match _phase:
		0:
			if kmh >= 150.0:
				_phase = 1; _phase_t = 0.0
				_car.set_inputs(0.3, 0.5, 1.0, 0.0)  # induce LEFT drift (throttle + brake + full left)
				print("induce left drift @ %.0f km/h" % kmh)
		1:
			_phase_t += delta
			if _phase_t >= 1.0:
				_phase = 2; _phase_t = 0.0
				_car.set_inputs(1.0, 0.0, 0.8, 0.0)  # MAINTAIN: throttle + hold left steer
				print("maintain (throttle + steer-in), sideslip now %.0f deg" % _ss())
		2:
			_phase_t += delta
			var s := _ss()
			_hold_min = minf(_hold_min, s); _hold_max = maxf(_hold_max, s)
			if _hold_samples.size() < 4 and fmod(_phase_t, 0.5) < delta:
				_hold_samples.append(roundi(s))
			if _phase_t >= 2.0:
				_phase = 3; _phase_t = 0.0
				_counter_start_ss = s
				_car.set_inputs(1.0, 0.0, -0.9, 0.0)  # COUNTERSTEER: throttle + steer RIGHT
				print("maintain held: sideslip min=%.0f max=%.0f samples=%s" % [_hold_min, _hold_max, str(_hold_samples)])
		3:
			_phase_t += delta
			_counter_end_ss = _ss()
			if _phase_t >= 1.5:
				print("--- DRIFT CONTROL ---")
				print("countersteer: sideslip %.0f -> %.0f deg (should fall toward 0 = cancels smoothly)" % [_counter_start_ss, _counter_end_ss])
				print("maintain verdict=%s" % ("HOLDS a steady angle" if _hold_max - _hold_min < 20.0 and _hold_max > 10.0 else "unstable (grows/decays/oscillates)"))
				print("countersteer verdict=%s" % ("CANCELS" if absf(_counter_end_ss) < absf(_counter_start_ss) * 0.6 else "doesn't respond well"))
				get_tree().quit()
