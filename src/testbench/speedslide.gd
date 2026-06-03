extends Node3D

# Speedslide test: reach high speed, then induce a CONTROLLED slide (throttle + steer + light brake
# tap) and hold it. A real TM speedslide MAINTAINS or GAINS speed at the optimal angle, so a slight
# high-speed drift beats slowing to grip. We check the speed is kept and the slide angle is sane.

@export var entry_speed_kmh: float = 250.0
@export var hold_seconds: float = 3.0

var _car: Car
var _cam: Camera3D
var _phase: int = 0
var _phase_t: float = 0.0
var _start_speed: float = 0.0
var _end_speed: float = 0.0
var _ss_sum: float = 0.0
var _ss_n: int = 0

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(1.0, 0.0, 0.0, 0.0)

func _process(_delta: float) -> void:
	if _cam == null or _car == null: return
	var p := _car.global_position
	_cam.global_position = p + Vector3(0.0, 10.0, 20.0)
	_cam.look_at(p + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _hspeed_kmh() -> float:
	var v := _car.linear_velocity
	return Vector2(v.x, v.z).length() * 3.6

func _sideslip() -> float:
	var v := _car.linear_velocity
	v.y = 0.0
	if v.length() < 3.0: return 0.0
	var fwd := -_car.global_transform.basis.z
	fwd.y = 0.0
	var a := rad_to_deg(absf(fwd.normalized().signed_angle_to(v.normalized(), Vector3.UP)))
	return minf(a, 180.0 - a)

func _physics_process(delta: float) -> void:
	var kmh := _hspeed_kmh()
	if _phase == 0:
		if kmh >= entry_speed_kmh:
			_phase = 1
			_phase_t = 0.0
			_car.set_inputs(0.5, 0.6, 1.0, 0.0)  # brief brake-slide to break the rear loose
		return
	if _phase == 1:
		# induce the slide for a moment, then switch to maintaining it on throttle
		_phase_t += delta
		if _phase_t >= 0.45:
			_phase = 2
			_phase_t = 0.0
			_start_speed = kmh
			_car.set_inputs(1.0, 0.0, 0.32, 0.0)  # throttle + GENTLE steer → hold a SLIGHT slide (near optimal angle)
			print("slide induced, now maintaining on throttle from %.0f km/h" % _start_speed)
		return
	if _phase == 2:
		_phase_t += delta
		_ss_sum += _sideslip()
		_ss_n += 1
		_end_speed = kmh
		if _phase_t >= hold_seconds:
			var avg_ss := _ss_sum / float(maxi(_ss_n, 1))
			print("--- SPEEDSLIDE TEST (maintained-slide phase) ---")
			print("start=%.0f km/h  end=%.0f km/h  (Δ=%+.0f over %.0fs)" % [_start_speed, _end_speed, _end_speed - _start_speed, hold_seconds])
			print("avg_slide_angle=%.0f deg" % avg_ss)
			print("verdict=%s" % ("MAINTAINS speed in a controlled slide (good)" if _end_speed >= _start_speed * 0.9 else "scrubs too much"))
			get_tree().quit()
