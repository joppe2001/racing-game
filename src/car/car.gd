class_name Car extends RigidBody3D

# Phase 4 stub: chassis + per-axle wheel tuning + anti-roll bars.
# Tire forces (drive, brake, lateral) arrive in Phase 5+.
# Forward = -Z. All numerics flow from the assigned CarTuning resource.

@export var tuning: CarTuning

var _wheel_fl: Wheel
var _wheel_fr: Wheel
var _wheel_rl: Wheel
var _wheel_rr: Wheel

func _ready() -> void:
	assert(tuning != null, "Car: no CarTuning resource assigned")
	mass = tuning.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = tuning.com_offset
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = true
	inertia = _compute_box_inertia(tuning.chassis_size, tuning.mass) * tuning.inertia_tensor_scale

	_wheel_fl = $WheelFL as Wheel
	_wheel_fr = $WheelFR as Wheel
	_wheel_rl = $WheelRL as Wheel
	_wheel_rr = $WheelRR as Wheel
	_apply_wheel_tuning(_wheel_fl, true)
	_apply_wheel_tuning(_wheel_fr, true)
	_apply_wheel_tuning(_wheel_rl, false)
	_apply_wheel_tuning(_wheel_rr, false)

	# Run after wheel children so ARB reads fresh compression each tick.
	process_priority = 10

func _apply_wheel_tuning(w: Wheel, is_front: bool) -> void:
	w.wheel_radius = tuning.wheel_radius
	w.rest_length = tuning.rest_length
	w.max_length = tuning.max_length
	if is_front:
		w.stiffness = tuning.front_stiffness
		w.damping = tuning.front_damping
	else:
		w.stiffness = tuning.rear_stiffness
		w.damping = tuning.rear_damping

func _physics_process(_delta: float) -> void:
	_apply_arb(_wheel_fl, _wheel_fr, tuning.front_arb_stiffness)
	_apply_arb(_wheel_rl, _wheel_rr, tuning.rear_arb_stiffness)

func _apply_arb(left: Wheel, right: Wheel, k: float) -> void:
	if not (left._grounded and right._grounded):
		return
	var delta := left._suspension_compression - right._suspension_compression
	var force := k * delta
	var up_l := left.global_transform.basis.y
	var up_r := right.global_transform.basis.y
	apply_force(up_l * force, left.global_position - global_position)
	apply_force(up_r * -force, right.global_position - global_position)

static func _compute_box_inertia(size: Vector3, m: float) -> Vector3:
	var sx2 := size.x * size.x
	var sy2 := size.y * size.y
	var sz2 := size.z * size.z
	return Vector3(
		m * (sy2 + sz2) / 12.0,
		m * (sx2 + sz2) / 12.0,
		m * (sx2 + sy2) / 12.0,
	)
