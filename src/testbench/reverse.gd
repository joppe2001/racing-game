extends Node3D

# Reverse test: from a standstill, hold BRAKE to reverse for 2s, then hold THROTTLE — which should
# BRAKE the reverse and then drive forward (like every racing game). Also checks the car is NOT
# flagged as drifting while reversing straight.

var _car: Car
var _cam: Camera3D
var _t: float = 0.0
var _phase: int = 0
var _phase_t: float = 0.0
var _max_reverse_kmh: float = 0.0
var _drift_ticks_in_reverse: int = 0
var _forward_after: float = 0.0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(0.0, 1.0, 0.0, 0.0)  # brake → reverse

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var p := _car.global_position
	_cam.global_position = p + Vector3(0.0, 6.0, 12.0)
	_cam.look_at(p + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _physics_process(delta: float) -> void:
	_t += delta
	var fwd := -_car.global_transform.basis.z
	var v_fwd: float = _car.linear_velocity.dot(fwd)
	var kmh := v_fwd * 3.6
	if _phase == 0:
		_phase_t += delta
		_max_reverse_kmh = minf(_max_reverse_kmh, kmh)  # most negative
		if _car.is_drifting():
			_drift_ticks_in_reverse += 1
		if _phase_t >= 2.0:
			_phase = 1
			_phase_t = 0.0
			_car.set_inputs(1.0, 0.0, 0.0, 0.0)  # throttle → should brake the reverse then go forward
			print("reversed to %.0f km/h (drift_ticks_in_reverse=%d), now throttle" % [_max_reverse_kmh, _drift_ticks_in_reverse])
		return
	if _phase == 1:
		_phase_t += delta
		_forward_after = kmh
		if _phase_t >= 3.0:
			print("--- REVERSE TEST ---")
			print("max_reverse=%.0f km/h" % _max_reverse_kmh)
			print("drifting_while_reversing=%s" % ("YES (bad)" if _drift_ticks_in_reverse > 5 else "no (good)"))
			print("speed_3s_after_throttle=%.0f km/h  (positive = braked the reverse and drove forward = good)" % _forward_after)
			get_tree().quit()
