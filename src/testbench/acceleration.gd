extends Node3D

# Acceleration testbench: hold full throttle, log time-to-100 / 200 km/h, peak speed.
# Plan target (Phase 14 reference): 0→100 km/h in 4-6s for a sports car.

@export var test_max_seconds: float = 15.0
@export var quit_speed_kmh: float = 260.0

var _car: Car
var _cam: Camera3D
var _t: float = 0.0
var _t_100: float = -1.0
var _t_200: float = -1.0
var _peak_speed: float = 0.0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame  # let car _ready run + settle one tick
	_car.set_inputs(1.0, 0.0)

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var car_pos := _car.global_position
	# Behind (+Z) and above; car forward = -Z so this is a chase-cam position.
	_cam.global_position = car_pos + Vector3(0.0, 3.0, 8.0)
	_cam.look_at(car_pos + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _physics_process(delta: float) -> void:
	_t += delta
	# Use absolute longitudinal velocity along chassis forward (-Z) so the car must
	# actually go forward, not just glide. Phase 5 has no engine reverse so this is
	# safe; magnitude would be equivalent here, but using forward keeps the metric
	# semantically correct for Phase 6+ when lateral motion is possible.
	var forward := -_car.global_transform.basis.z
	var speed: float = _car.linear_velocity.dot(forward)
	if speed > _peak_speed:
		_peak_speed = speed
	var kmh := speed * 3.6
	if _t_100 < 0.0 and kmh >= 100.0:
		_t_100 = _t
		print("0→100 km/h: %.2fs" % _t_100)
	if _t_200 < 0.0 and kmh >= 200.0:
		_t_200 = _t
		print("0→200 km/h: %.2fs" % _t_200)
	if _t >= test_max_seconds or kmh >= quit_speed_kmh:
		_finish()

func _finish() -> void:
	print("--- ACCELERATION TESTBENCH RESULTS ---")
	print("t_total=%.2fs peak_speed=%.2f km/h" % [_t, _peak_speed * 3.6])
	print("0→100 km/h: %s" % ("%.2fs" % _t_100 if _t_100 > 0 else "not reached"))
	print("0→200 km/h: %s" % ("%.2fs" % _t_200 if _t_200 > 0 else "not reached"))
	get_tree().quit()
