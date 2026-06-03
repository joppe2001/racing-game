class_name Wheel extends Node3D

# Trackmania-style contact wheel. It is a raycast SUSPENSION probe (Hooke spring + linear
# damper, one-sided) plus a ground/surface sensor — nothing more. It produces only the
# suspension NORMAL force; the longitudinal drive/brake and the speed-dependent lateral-grip
# CAP are computed centrally in car.gd (TM sums every wheel's force into one rigid body).
#
# car.gd drives the tick order explicitly: it calls update_suspension() on every wheel, then
# reads contact state and applies the grip/drive forces. The wheel reports a 0..1 slide amount
# (set by car.gd) that FX (skid marks, tire smoke) and audio read via skid_amount().

# Suspension (set per-axle by car.gd in _ready)
@export var rest_length: float = 0.5
@export var max_length: float = 0.7
@export var stiffness: float = 48000.0
@export var damping: float = 5200.0
@export var wheel_radius: float = 0.34

var steerable: bool = false  # front wheels: car.gd rotates this node about Y to steer

@onready var _visual: Node3D = get_node_or_null("WheelVisual") as Node3D

var _body: RigidBody3D
var _grounded: bool = false
var _suspension_compression: float = 0.0
var _contact_point: Vector3
var _contact_normal: Vector3 = Vector3.UP
var _surface_type: int = SurfaceType.Type.ASPHALT  # read by audio (Phase 12)
var _skid: float = 0.0  # 0..1 slide amount, set each tick by car.gd for FX/audio

func _ready() -> void:
	var parent := get_parent()
	assert(parent is RigidBody3D, "Wheel: parent must be a RigidBody3D")
	_body = parent as RigidBody3D

# Cast down, find ground, apply the suspension normal force, cache contact state.
# Called by car.gd each physics tick so suspension always runs before the grip/drive forces.
func update_suspension(delta: float) -> void:
	if _body == null:
		return
	var up := global_transform.basis.y
	var origin := global_position
	var ray_length := max_length + wheel_radius
	var space := _body.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, origin - up * ray_length)
	query.exclude = [_body.get_rid()]
	var hit := space.intersect_ray(query)

	if hit.is_empty():
		_set_ungrounded()
		return
	var current_length: float = origin.distance_to(hit.position) - wheel_radius
	if current_length > max_length:
		_set_ungrounded()
		return

	_grounded = true
	_contact_point = hit.position
	_contact_normal = hit.normal
	_surface_type = SurfaceType.from_collider(hit.get("collider"))
	_suspension_compression = rest_length - current_length

	var com_world := _body.global_transform * _body.center_of_mass
	var v_anchor := _body.linear_velocity + _body.angular_velocity.cross(origin - com_world)
	var compression_velocity := -v_anchor.dot(up)
	var spring_force := maxf(stiffness * _suspension_compression, 0.0)
	var damper_force := damping * compression_velocity
	var suspension_force := maxf(spring_force + damper_force, 0.0)
	_body.apply_force(up * suspension_force, origin - _body.global_position)

	if _visual != null:
		_visual.position.y = -current_length

func _set_ungrounded() -> void:
	_grounded = false
	_suspension_compression = 0.0
	_skid = 0.0
	if _visual != null:
		_visual.position.y = -max_length

# --- API used by car.gd ---

# Contact-patch velocity (body linear + angular contribution at the contact point).
func contact_velocity() -> Vector3:
	var com_world := _body.global_transform * _body.center_of_mass
	return _body.linear_velocity + _body.angular_velocity.cross(_contact_point - com_world)

func report_skid(amount: float) -> void:
	_skid = clampf(amount, 0.0, 1.0)

# --- API used by FX / audio / car reset (unchanged contract) ---
func is_grounded() -> bool:
	return _grounded

func contact_point() -> Vector3:
	return _contact_point

# 0..1 "how hard is this wheel sliding" — drives skid-mark alpha/width + tire smoke + audio.
func skid_amount() -> float:
	return _skid

func reset_spin() -> void:
	_skid = 0.0
