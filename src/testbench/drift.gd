extends Node3D

# Drift testbench: accelerate to entry speed, then handbrake + full steer (with partial throttle)
# to break the rear loose, then straighten + throttle to confirm it RE-GRIPS. Validates the
# Trackmania signature: a controllable slide that holds, then recovers (doesn't spin out).

@export var entry_speed_kmh: float = 140.0
@export var hold_seconds: float = 3.0
@export var recover_seconds: float = 2.5

var _car: Car
var _cam: Camera3D
var _t: float = 0.0
var _phase: int = 0
var _phase_t: float = 0.0
var _entry_speed: float = 0.0
var _max_sideslip: float = 0.0
var _drift_ticks: int = 0
var _min_speed_in_drift: float = 99999.0
var _recovered: bool = false
var _vel_swept: float = 0.0     # degrees the VELOCITY direction turned during the drift = the corner actually carved
var _prev_vh: float = 999.0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(1.0, 0.0, 0.0, 0.0)

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var p := _car.global_position
	_cam.global_position = p + Vector3(0.0, 8.0, 16.0)
	_cam.look_at(p + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _sideslip_deg() -> float:
	var v := _car.linear_velocity
	v.y = 0.0
	if v.length() < 2.0: return 0.0
	var fwd := -_car.global_transform.basis.z
	fwd.y = 0.0
	return rad_to_deg(absf(fwd.normalized().signed_angle_to(v.normalized(), Vector3.UP)))

func _physics_process(delta: float) -> void:
	_t += delta
	var fwd := -_car.global_transform.basis.z
	var kmh: float = _car.linear_velocity.dot(fwd) * 3.6
	if _phase == 0:
		if kmh >= entry_speed_kmh:
			_phase = 1
			_phase_t = 0.0
			_entry_speed = kmh
			_car.set_inputs(0.0, 0.8, 1.0, 0.0)  # BRAKE + full-left steer, NO handbrake (the user's scenario)
			print("entry %.0f km/h — applying brake + full steer (no handbrake)" % kmh)
		return
	if _phase == 1:
		_phase_t += delta
		# Measure the drift only while still cornering at speed — NOT after braking scrubs to a
		# near-stop (where held brake becomes reverse and the heading-vs-velocity angle is meaningless).
		if kmh > 40.0:
			_max_sideslip = maxf(_max_sideslip, _sideslip_deg())
			if _car.is_drifting(): _drift_ticks += 1
			_min_speed_in_drift = minf(_min_speed_in_drift, kmh)
			var hv := _car.linear_velocity
			var vh := rad_to_deg(atan2(hv.x, -hv.z))
			if _prev_vh < 998.0:
				var d: float = fmod(vh - _prev_vh + 540.0, 360.0) - 180.0  # shortest signed delta
				_vel_swept += absf(d)
			_prev_vh = vh
		if _phase_t >= hold_seconds or kmh < 40.0:
			_phase = 2
			_phase_t = 0.0
			_car.set_inputs(1.0, 0.0, 0.0, 0.0)  # straighten + throttle → should re-grip
			print("drift phase ended at %.0f km/h — max_sideslip=%.0f deg, drift_ticks=%d, min_speed=%.0f km/h" % [kmh, _max_sideslip, _drift_ticks, _min_speed_in_drift])
		return
	if _phase == 2:
		_phase_t += delta
		if _sideslip_deg() < 5.0:
			_recovered = true
		if _phase_t >= recover_seconds:
			_finish()

func _finish() -> void:
	print("--- DRIFT TESTBENCH RESULTS ---")
	print("entry_speed=%.0f km/h" % _entry_speed)
	print("max_sideslip=%.1f deg  (a real drift is ~25-60 deg; ~0 = won't slide; >80 = spun)" % _max_sideslip)
	print("velocity_swept=%.0f deg  (the CORNER the drift actually carved — higher = sharper turn, not just sliding wide)" % _vel_swept)
	print("drift_flag_engaged=%s" % ("yes" if _drift_ticks > 0 else "NO"))
	print("min_speed_during_drift=%.0f km/h (vs %.0f entry — how much speed the slide kept)" % [_min_speed_in_drift, _entry_speed])
	print("recovered_after_release=%s" % ("yes" if _recovered else "NO — stayed loose / spun"))
	get_tree().quit()
