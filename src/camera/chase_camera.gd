extends Camera3D

# Phase 11: damped chase camera. Follows the car's heading (yaw only, stays upright),
# leads the look point into turns, widens FOV with speed, and adds noise-based shake
# scaled by lateral G + surface roughness. Set the target via set_target() (the manager).

@export var follow_distance: float = 6.0
@export var follow_height: float = 2.5
@export var look_height: float = 1.0
@export var position_smooth: float = 8.0   # rate /s for the chase position
@export var look_smooth: float = 12.0      # faster than position so we don't see the car's back
@export var yaw_lead: float = 2.0          # metres the look point leads the steering
@export var base_fov: float = 80.0
@export var max_fov: float = 95.0
@export var speed_for_max_fov: float = 75.0  # m/s (~ top speed)
@export var velocity_follow: float = 0.75  # cam tracks travel direction vs the car's nose at speed (0 = nose, 1 = pure velocity) → slides/drifts stay readable instead of whipping with the yaw
@export var velocity_follow_speed: float = 10.0  # m/s at which velocity-follow reaches full weight
@export var shake_frequency: float = 18.0
@export var shake_max: float = 0.08
@export var corner_shake: float = 0.35  # fraction of shake_max that steady cornering G adds (low = calm cam in corners; bumps still shake it)

var _target: Node3D
var _base_pos: Vector3
var _look_point: Vector3
var _noise_x: FastNoiseLite
var _noise_y: FastNoiseLite
var _time: float = 0.0
var _initialized: bool = false

func set_target(t: Node3D) -> void:
	_target = t
	_initialized = false

func _ready() -> void:
	_noise_x = FastNoiseLite.new()
	_noise_y = FastNoiseLite.new()
	_noise_y.seed = 9001

func _process(delta: float) -> void:
	if _target == null:
		return
	_time += delta

	# Heading blends the car's nose with its DIRECTION OF TRAVEL (velocity), weighted by speed.
	# So in a corner/drift the cam follows where you're GOING — staying locked on the racing line
	# — instead of whipping around with the car's yaw, which reads as "hard" and hides the track.
	var nose := -_target.global_transform.basis.z
	nose.y = 0.0
	nose = nose.normalized() if nose.length() > 0.01 else Vector3.FORWARD
	var vel: Vector3 = _target.linear_velocity
	vel.y = 0.0
	var fwd := nose
	if vel.length() > 1.0:
		var vdir := vel.normalized()
		var w := velocity_follow * clampf(vel.length() / velocity_follow_speed, 0.0, 1.0)
		if vdir.dot(nose) < 0.0:
			w = 0.0  # reversing → keep the nose so the cam doesn't flip around
		fwd = nose.lerp(vdir, w).normalized()
	var car_pos := _target.global_position
	var desired := car_pos - fwd * follow_distance + Vector3.UP * follow_height

	if not _initialized:
		_base_pos = desired
		_look_point = car_pos + Vector3.UP * look_height
		_initialized = true
	else:
		_base_pos = _base_pos.lerp(desired, 1.0 - exp(-position_smooth * delta))

	# Look point leads into the turn (toward the steered direction), scaled by speed sign.
	var fwd_speed := _forward_speed()
	var horiz_right := fwd.cross(Vector3.UP).normalized()  # car's right on the ground plane
	# steer_input: +1 = left, so leading left means moving the point along -right.
	var lead := -horiz_right * (_steer() * yaw_lead * signf(fwd_speed))
	var look_target := car_pos + Vector3.UP * look_height + lead
	_look_point = _look_point.lerp(look_target, 1.0 - exp(-look_smooth * delta))

	# Shake offset (world space): subtle in normal driving, grows with cornering G + bumps.
	var shake_amp := lerpf(0.0, shake_max, clampf(_lateral_g() / 3.0, 0.0, 1.0)) * corner_shake + _roughness() * 0.05
	var nx := _noise_x.get_noise_1d(_time * shake_frequency)
	var ny := _noise_y.get_noise_1d(_time * shake_frequency)
	var shake := (horiz_right * nx + Vector3.UP * ny) * shake_amp

	global_position = _base_pos + shake
	look_at(_look_point, Vector3.UP)
	fov = lerpf(base_fov, max_fov, clampf(_speed() / speed_for_max_fov, 0.0, 1.0))

func _speed() -> float:
	return _target.linear_velocity.length() if _target is RigidBody3D else 0.0

func _forward_speed() -> float:
	if _target is RigidBody3D:
		return _target.linear_velocity.dot(-_target.global_transform.basis.z)
	return 0.0

func _lateral_g() -> float:
	if _target is RigidBody3D:
		return absf(_target.linear_velocity.length() * _target.angular_velocity.y) / 9.81
	return 0.0

func _steer() -> float:
	return _target.steer_input() if _target.has_method("steer_input") else 0.0

func _roughness() -> float:
	return _target.surface_roughness() if _target.has_method("surface_roughness") else 0.0
