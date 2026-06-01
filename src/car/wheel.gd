class_name Wheel extends Node3D

# Phase 3-4: raycast suspension (Hooke spring + linear damper, one-sided spring).
# Phase 4: visual wheel mesh follows suspension compression.
# Tire forces (longitudinal / lateral, slip) arrive in Phase 5+.

@export var rest_length: float = 0.5
@export var max_length: float = 0.7
@export var stiffness: float = 35000.0
@export var damping: float = 4500.0
@export var wheel_radius: float = 0.34

@onready var _visual: Node3D = get_node_or_null("WheelVisual") as Node3D

var _body: RigidBody3D
var _grounded: bool = false
var _suspension_compression: float = 0.0
var _spring_force: float = 0.0
var _damper_force: float = 0.0
var _contact_point: Vector3
var _contact_normal: Vector3

func _ready() -> void:
	var parent := get_parent()
	assert(parent is RigidBody3D, "Wheel: parent must be a RigidBody3D")
	_body = parent as RigidBody3D

func _physics_process(_delta: float) -> void:
	if _body == null:
		return
	var up := global_transform.basis.y
	var origin := global_position
	var ray_length := max_length + wheel_radius
	var to := origin - up * ray_length

	var space := _body.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, to)
	query.exclude = [_body.get_rid()]
	var hit := space.intersect_ray(query)

	if hit.is_empty():
		_set_ungrounded()
		return

	var hit_pos: Vector3 = hit.position
	var ray_dist := origin.distance_to(hit_pos)
	var current_length := ray_dist - wheel_radius
	if current_length > max_length:
		_set_ungrounded()
		return

	_grounded = true
	_contact_point = hit_pos
	_contact_normal = hit.normal
	var compression := rest_length - current_length
	_suspension_compression = compression

	var com_world := _body.global_transform * _body.center_of_mass
	var v_at_wheel := _body.linear_velocity + _body.angular_velocity.cross(origin - com_world)
	var compression_velocity := -v_at_wheel.dot(up)

	# One-sided spring (coilover unloads in droop, droop-stop is rigid in v1).
	# Bidirectional damper while grounded — resists both compression and extension.
	var spring_force := stiffness * compression
	if spring_force < 0.0:
		spring_force = 0.0
	var damper_force := damping * compression_velocity
	_spring_force = spring_force
	_damper_force = damper_force

	var total := spring_force + damper_force
	_body.apply_force(up * total, origin - _body.global_position)

	if _visual != null:
		_visual.position.y = -current_length

func _set_ungrounded() -> void:
	_grounded = false
	_suspension_compression = 0.0
	_spring_force = 0.0
	_damper_force = 0.0
	if _visual != null:
		_visual.position.y = -max_length
