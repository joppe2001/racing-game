extends Node3D

# Donut test: get to speed, then HOLD handbrake + full steer + some throttle (the classic donut
# attempt) for 6s. A Trackmania-ish car should NOT spin freely — the slide should scrub speed and
# break the rotation. If velocity_swept keeps climbing while speed stays up, it's a free donut (bad).

@export var entry_speed_kmh: float = 70.0
@export var hold_seconds: float = 6.0

var _car: Car
var _cam: Camera3D
var _phase: int = 0
var _phase_t: float = 0.0
var _swept: float = 0.0
var _prev_vh: float = 999.0
var _final_speed: float = 0.0
var _max_ss: float = 0.0
var _entry: float = 0.0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(1.0, 0.0, 0.0, 0.0)

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var p := _car.global_position
	_cam.global_position = p + Vector3(0.0, 12.0, 20.0)
	_cam.look_at(p + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _physics_process(delta: float) -> void:
	var fwd := -_car.global_transform.basis.z
	var kmh: float = _car.linear_velocity.dot(fwd) * 3.6
	if _phase == 0:
		if kmh >= entry_speed_kmh:
			_phase = 1
			_entry = kmh
			_car.set_inputs(0.4, 0.0, 1.0, 1.0)  # throttle + full steer + handbrake → try to donut
		return
	if _phase == 1:
		_phase_t += delta
		var hv := _car.linear_velocity
		var vh := rad_to_deg(atan2(hv.x, -hv.z))
		if _prev_vh < 998.0:
			var d: float = fmod(vh - _prev_vh + 540.0, 360.0) - 180.0
			_swept += absf(d)
		_prev_vh = vh
		_final_speed = Vector2(hv.x, hv.z).length() * 3.6
		# sideslip: is it actually SLIDING (real slide-donut, bad) or a tight GRIPPING circle (fine)?
		var fwd2 := -_car.global_transform.basis.z
		fwd2.y = 0.0
		var hvh := hv
		hvh.y = 0.0
		var ss := 0.0
		if hvh.length() > 2.0 and fwd2.length() > 0.01:
			ss = rad_to_deg(absf(fwd2.normalized().signed_angle_to(hvh.normalized(), Vector3.UP)))
		_max_ss = maxf(_max_ss, ss)
		if _phase_t >= hold_seconds:
			print("--- DONUT TEST ---")
			print("entry=%.0f km/h, held throttle+full-steer+handbrake %.0fs" % [_entry, hold_seconds])
			print("velocity_swept=%.0f deg   final_speed=%.0f km/h   max_sideslip=%.0f deg" % [_swept, _final_speed, _max_ss])
			print("verdict=%s" % ("SLIDE-DONUT (bad)" if _max_ss > 25.0 and _final_speed > 30.0 else "OK (gripping circle / scrubs out, not a free slide-spin)"))
			get_tree().quit()
