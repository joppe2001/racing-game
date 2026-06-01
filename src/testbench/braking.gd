extends Node3D

# Braking testbench: throttle until ≥100 km/h, then release + full brake.
# Plan target: 100→0 in 35-45m for a sports car on dry asphalt, ~1G peak decel.

@export var trigger_speed_kmh: float = 100.0
@export var test_max_seconds: float = 30.0

var _car: Car
var _cam: Camera3D
var _t: float = 0.0
var _phase: int = 0  # 0=accel, 1=brake, 2=done
var _brake_start_pos: Vector3
var _brake_start_speed: float = 0.0
var _peak_decel: float = 0.0
var _last_speed: float = 0.0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(1.0, 0.0)

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var car_pos := _car.global_position
	_cam.global_position = car_pos + Vector3(0.0, 3.0, 8.0)
	_cam.look_at(car_pos + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _physics_process(delta: float) -> void:
	_t += delta
	var forward := -_car.global_transform.basis.z
	var speed: float = _car.linear_velocity.dot(forward)
	var kmh := speed * 3.6
	if _phase == 0:
		if kmh >= trigger_speed_kmh:
			_phase = 1
			_brake_start_pos = _car.global_position
			_brake_start_speed = speed
			_last_speed = speed
			_car.set_inputs(0.0, 1.0)
			print("reached %.1f km/h at t=%.2fs — applying brake" % [kmh, _t])
	elif _phase == 1:
		var decel: float = (_last_speed - speed) / delta
		if decel > _peak_decel:
			_peak_decel = decel
		_last_speed = speed
		if speed < 0.1:
			var dist: float = _car.global_position.distance_to(_brake_start_pos)
			print("--- BRAKING TESTBENCH RESULTS ---")
			print("brake_start_speed=%.2f km/h" % (_brake_start_speed * 3.6))
			print("stopping_distance=%.2f m" % dist)
			print("peak_decel=%.2f m/s² (%.2f G)" % [_peak_decel, _peak_decel / 9.81])
			_phase = 2
			get_tree().quit()
	if _t >= test_max_seconds and _phase != 2:
		printerr("braking testbench timeout — phase=%d kmh=%.2f" % [_phase, kmh])
		get_tree().quit()
