extends Node3D

# Skidpad testbench: accelerate to entry speed, then hold full steer and coast.
# Measures steady-state lateral grip via centripetal accel a_lat = speed · yaw_rate.
# Plan target (Phase 6 / Phase 14 reference): ~1.0-1.3 G lateral for a sports car.

@export var entry_speed_kmh: float = 50.0
@export var steer_command: float = 1.0  # +1 = full left lock
@export var settle_seconds: float = 1.5  # ignore transient before sampling grip
@export var test_max_seconds: float = 12.0

var _car: Car
var _cam: Camera3D
var _t: float = 0.0
var _phase: int = 0  # 0=accel, 1=corner, 2=done
var _corner_start_t: float = 0.0
var _yaw_integral: float = 0.0
var _peak_lat_g: float = 0.0
var _peak_lat_g_speed: float = 0.0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(1.0, 0.0, 0.0)

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var car_pos := _car.global_position
	_cam.global_position = car_pos + Vector3(0.0, 6.0, 12.0)
	_cam.look_at(car_pos + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _physics_process(delta: float) -> void:
	_t += delta
	var forward := -_car.global_transform.basis.z
	var speed: float = _car.linear_velocity.dot(forward)
	var kmh := speed * 3.6
	if _phase == 0:
		if kmh >= entry_speed_kmh:
			_phase = 1
			_corner_start_t = _t
			# Coast (no throttle) so longitudinal grip isn't competing for the
			# friction ellipse — this isolates steady-state lateral grip.
			_car.set_inputs(0.0, 0.0, steer_command)
			print("reached %.1f km/h at t=%.2fs — applying full steer" % [kmh, _t])
		return
	if _phase == 1:
		var yaw_rate: float = _car.angular_velocity.y
		_yaw_integral += yaw_rate * delta
		# Sample grip only after the transient settles.
		if _t - _corner_start_t >= settle_seconds:
			var lat_accel: float = absf(speed * yaw_rate)
			var lat_g := lat_accel / 9.81
			if lat_g > _peak_lat_g:
				_peak_lat_g = lat_g
				_peak_lat_g_speed = speed
		if _t - _corner_start_t >= test_max_seconds:
			_finish(speed)

func _finish(speed: float) -> void:
	var radius: float = 0.0
	if absf(_car.angular_velocity.y) > 0.001:
		radius = absf(speed / _car.angular_velocity.y)
	print("--- SKIDPAD TESTBENCH RESULTS ---")
	print("peak_lateral_g=%.2f G (at %.1f km/h)" % [_peak_lat_g, _peak_lat_g_speed * 3.6])
	print("yaw_swept=%.1f deg  steady_radius=%.1f m" % [rad_to_deg(_yaw_integral), radius])
	print("turned=%s" % ("yes" if absf(_yaw_integral) > 0.5 else "NO — car did not corner"))
	_phase = 2
	get_tree().quit()
