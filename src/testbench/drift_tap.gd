extends Node3D

# Brake-TAP initiation testbench: accelerate to entry speed, TAP brake + full steer briefly,
# then RELEASE the brake and just HOLD the steer (commit, no throttle). Measures how FAST the rear
# breaks loose — a real TM brake-tap drift develops in a fraction of a second, it must NOT need
# 1-2s of held brake — and whether the committed slide then HOLDS instead of re-gripping at once.

@export var entry_speed_kmh: float = 200.0
@export var tap_seconds: float = 0.4
@export var commit_seconds: float = 2.5

var _car: Car
var _cam: Camera3D
var _phase: int = 0
var _phase_t: float = 0.0
var _tap_clock: float = 0.0       # time since the tap began
var _t20: float = -1.0            # latency from tap-start to 20 deg sideslip
var _t30: float = -1.0            # latency from tap-start to 30 deg sideslip
var _max_sideslip: float = 0.0
var _end_sideslip: float = 0.0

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
	var fwd := -_car.global_transform.basis.z
	var kmh: float = _car.linear_velocity.dot(fwd) * 3.6
	if _phase == 0:
		if kmh >= entry_speed_kmh:
			_phase = 1
			_phase_t = 0.0
			_car.set_inputs(0.0, 1.0, 1.0, 0.0)  # TAP: full brake + full-left steer
			print("entry %.0f km/h — TAP brake+full steer for %.2fs" % [kmh, tap_seconds])
		return
	if _phase == 1:
		_phase_t += delta
		_tap_clock += delta
		_track(kmh)
		if _phase_t >= tap_seconds:
			_phase = 2
			_phase_t = 0.0
			_car.set_inputs(0.0, 0.0, 1.0, 0.0)  # RELEASE brake, HOLD full steer (commit, no throttle)
			print("released brake at %.0f km/h, sideslip=%.0f deg — now just holding steer (commit)" % [kmh, _sideslip_deg()])
		return
	if _phase == 2:
		_phase_t += delta
		_tap_clock += delta
		_track(kmh)
		if _phase_t >= commit_seconds or kmh < 40.0:
			_end_sideslip = _sideslip_deg()
			_finish()

func _track(kmh: float) -> void:
	if kmh < 40.0: return
	var ss := _sideslip_deg()
	_max_sideslip = maxf(_max_sideslip, ss)
	if _t20 < 0.0 and ss >= 20.0: _t20 = _tap_clock
	if _t30 < 0.0 and ss >= 30.0: _t30 = _tap_clock

func _finish() -> void:
	print("--- BRAKE-TAP INITIATION RESULTS ---")
	print("latency_to_20deg=%s  (from a %.2fs tap — snappy is < ~0.5s, sluggish is > 1s)" % [("%.2fs" % _t20 if _t20 >= 0.0 else "NEVER"), tap_seconds])
	print("latency_to_30deg=%s" % ("%.2fs" % _t30 if _t30 >= 0.0 else "NEVER"))
	print("max_sideslip=%.0f deg  (the tap should kick a real slide, ~30-55)" % _max_sideslip)
	print("end_sideslip=%.0f deg  (after %.0fs just holding steer — did the committed slide HOLD vs re-grip/spin?)" % [_end_sideslip, commit_seconds])
	get_tree().quit()
