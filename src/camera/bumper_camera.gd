extends Camera3D

# Phase 11: bumper camera — low at the front of the car, narrower base FOV for a stronger
# sense of speed, and more shake than the chase cam (it's closer to the road). Rigidly
# attached so it inherits the car's pitch/roll.

@export var offset: Vector3 = Vector3(0.0, 0.35, -2.0)  # front bumper, low
@export var base_fov: float = 70.0
@export var max_fov: float = 88.0
@export var speed_for_max_fov: float = 75.0
@export var shake_frequency: float = 26.0
@export var shake_max: float = 0.10

var _target: Node3D
var _noise_x: FastNoiseLite
var _noise_y: FastNoiseLite
var _time: float = 0.0

func set_target(t: Node3D) -> void:
	_target = t

func _ready() -> void:
	_noise_x = FastNoiseLite.new()
	_noise_y = FastNoiseLite.new()
	_noise_y.seed = 4242

func _process(delta: float) -> void:
	if _target == null:
		return
	_time += delta
	global_transform = _target.global_transform * Transform3D(Basis(), offset)

	# Shake in the car's local right/up plane (more sensitive than chase).
	var lat_g := 0.0
	var roughness := 0.0
	if _target is RigidBody3D:
		lat_g = absf(_target.linear_velocity.length() * _target.angular_velocity.y) / 9.81
	if _target.has_method("surface_roughness"):
		roughness = _target.surface_roughness()
	var amp := lerpf(0.0, shake_max, clampf(lat_g / 1.5, 0.0, 1.0)) + roughness * 0.08
	var basis := global_transform.basis
	var shake := (basis.x * _noise_x.get_noise_1d(_time * shake_frequency) \
		+ basis.y * _noise_y.get_noise_1d(_time * shake_frequency)) * amp
	global_position += shake

	var spd: float = _target.linear_velocity.length() if _target is RigidBody3D else 0.0
	fov = lerpf(base_fov, max_fov, clampf(spd / speed_for_max_fov, 0.0, 1.0))
