extends Node3D

# High-speed steer testbench: accelerate to a high speed, then apply FULL steer with NO brake.
# The car must stay PLANTED — full steer at speed should grip into a controlled turn (low sideslip),
# NOT whip sideways. Validates that grip-limited steering prevents a spin-out from a tap at speed.

@export var entry_speed_kmh: float = 180.0
@export var hold_seconds: float = 3.0

var _car: Car
var _cam: Camera3D
var _phase: int = 0
var _phase_t: float = 0.0
var _max_sideslip: float = 0.0
var _max_yaw_rate: float = 0.0
var _max_lat_g: float = 0.0
var _radius: float = 0.0
var _max_skid: float = 0.0
var _entry_speed: float = 0.0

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
			_entry_speed = kmh
			_car.set_inputs(1.0, 0.0, 1.0, 0.0)  # full throttle + FULL steer, NO brake
			print("entry %.0f km/h — full steer, no brake" % kmh)
		return
	if _phase == 1:
		_phase_t += delta
		var spd: float = _car.linear_velocity.length()
		var yr: float = absf(_car.angular_velocity.y)
		_max_sideslip = maxf(_max_sideslip, _sideslip_deg())
		_max_yaw_rate = maxf(_max_yaw_rate, yr)
		_max_lat_g = maxf(_max_lat_g, spd * yr / 9.81)
		var w0: Object = _car.wheels()[0]
		_max_skid = maxf(_max_skid, w0.skid_amount())
		if yr > 0.02:
			_radius = spd / yr
		if _phase_t >= hold_seconds:
			print("--- HIGH-SPEED STEER RESULTS ---")
			print("entry_speed=%.0f km/h" % _entry_speed)
			print("max_sideslip=%.1f deg  (planted ≲20; whips out if ≳45)" % _max_sideslip)
			print("cornering=%.2f G   turn_radius=%.0f m  (tighter = grips harder)" % [_max_lat_g, _radius])
			print("max_skid=%.2f  (0 = no marks/screech while gripping; >0 only when sliding)" % _max_skid)
			print("verdict=%s" % ("PLANTED (good)" if _max_sideslip < 25.0 else "WHIPS SIDEWAYS (bad)"))
			get_tree().quit()
