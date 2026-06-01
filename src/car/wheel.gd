class_name Wheel extends Node3D

# Phase 3-4: raycast suspension (Hooke spring + linear damper, one-sided spring).
# Phase 5: longitudinal tire forces (Pacejka via TireModel), wheel angular dynamics,
#          drive + brake torques.
# Lateral tire forces / slip angle / steering arrive in Phase 6.

const MIN_VEL_FOR_SLIP := 1.0  # plan task 5: min-velocity clamp avoids /0 in slip math

# Suspension
@export var rest_length: float = 0.5
@export var max_length: float = 0.7
@export var stiffness: float = 35000.0
@export var damping: float = 4500.0
@export var wheel_radius: float = 0.34

# Tire / drivetrain (set per-tick by car.gd; tire_model + is_driven set in car._ready)
@export var tire_model: TireModel
@export var is_driven: bool = false
var drive_torque: float = 0.0
var brake_torque: float = 0.0
var wheel_inertia: float = 1.2

@onready var _visual: Node3D = get_node_or_null("WheelVisual") as Node3D

var _body: RigidBody3D
var _grounded: bool = false
var _suspension_compression: float = 0.0
var _spring_force: float = 0.0
var _damper_force: float = 0.0
var _contact_point: Vector3
var _contact_normal: Vector3
var _wheel_angular_velocity: float = 0.0
var _slip_ratio: float = 0.0
var _long_force: float = 0.0

func _ready() -> void:
	var parent := get_parent()
	assert(parent is RigidBody3D, "Wheel: parent must be a RigidBody3D")
	_body = parent as RigidBody3D

func _physics_process(delta: float) -> void:
	if _body == null:
		return

	var up := global_transform.basis.y
	var forward := -global_transform.basis.z
	var origin := global_position
	var ray_length := max_length + wheel_radius
	var to := origin - up * ray_length

	var space := _body.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, to)
	query.exclude = [_body.get_rid()]
	var hit := space.intersect_ray(query)

	var grounded_this_tick := false
	var current_length := max_length
	if not hit.is_empty():
		var hit_pos: Vector3 = hit.position
		var ray_dist := origin.distance_to(hit_pos)
		current_length = ray_dist - wheel_radius
		if current_length <= max_length:
			grounded_this_tick = true
			_contact_point = hit_pos
			_contact_normal = hit.normal

	if not grounded_this_tick:
		_set_ungrounded()
		_integrate_wheel_spin(delta, 0.0)
		return

	_grounded = true
	var compression := rest_length - current_length
	_suspension_compression = compression

	var com_world := _body.global_transform * _body.center_of_mass
	var v_anchor := _body.linear_velocity + _body.angular_velocity.cross(origin - com_world)
	var compression_velocity := -v_anchor.dot(up)

	# Suspension force (one-sided spring + bidirectional damper while grounded)
	var spring_force := stiffness * compression
	if spring_force < 0.0:
		spring_force = 0.0
	var damper_force := damping * compression_velocity
	_spring_force = spring_force
	_damper_force = damper_force
	var suspension_force := spring_force + damper_force
	_body.apply_force(up * suspension_force, origin - _body.global_position)

	# Longitudinal tire force at the contact patch
	var v_contact := _body.linear_velocity + _body.angular_velocity.cross(_contact_point - com_world)
	var long_velocity := v_contact.dot(forward)
	var denom: float = absf(long_velocity)
	if denom < MIN_VEL_FOR_SLIP:
		denom = MIN_VEL_FOR_SLIP
	_slip_ratio = (_wheel_angular_velocity * wheel_radius - long_velocity) / denom

	# Normal load: clamp damper contribution so suddenly-rising chassis doesn't
	# produce a negative load (which would flip tire force direction unphysically).
	var normal_load: float = spring_force + max(0.0, damper_force)
	var long_force: float = 0.0
	if tire_model != null:
		long_force = tire_model.longitudinal_force(_slip_ratio, normal_load)
	_long_force = long_force

	_body.apply_force(forward * long_force, _contact_point - _body.global_position)

	# Wheel angular dynamics: drive_torque adds, tire reaction (long_force·r) opposes spin
	_integrate_wheel_spin(delta, -long_force * wheel_radius)

	if _visual != null:
		_visual.position.y = -current_length

func _integrate_wheel_spin(delta: float, tire_torque: float) -> void:
	# Apply drive + tire reaction first, then brake (clamp toward zero so wheel locks
	# cleanly when brake torque exceeds the spin energy available).
	var omega := _wheel_angular_velocity + (drive_torque + tire_torque) * delta / wheel_inertia
	if brake_torque > 0.0:
		var brake_d_omega: float = brake_torque * delta / wheel_inertia
		if brake_d_omega >= absf(omega):
			omega = 0.0
		else:
			omega -= signf(omega) * brake_d_omega
	_wheel_angular_velocity = omega

func _set_ungrounded() -> void:
	_grounded = false
	_suspension_compression = 0.0
	_spring_force = 0.0
	_damper_force = 0.0
	_slip_ratio = 0.0
	_long_force = 0.0
	if _visual != null:
		_visual.position.y = -max_length
