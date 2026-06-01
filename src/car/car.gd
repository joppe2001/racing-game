class_name Car extends RigidBody3D

# Phase 5: chassis + per-axle wheel tuning + anti-roll bars + drive/brake torque.
# Lateral tire forces, steering, engine RPM curve, transmission arrive in Phase 6+.
# Forward = -Z. All numerics flow from the assigned CarTuning resource.

const DRIVE_AXLE_FRONT := 0
const DRIVE_AXLE_REAR := 1
const DRIVE_AXLE_ALL := 2

@export var tuning: CarTuning

var _wheel_fl: Wheel
var _wheel_fr: Wheel
var _wheel_rl: Wheel
var _wheel_rr: Wheel

var _input_throttle: float = 0.0
var _input_brake: float = 0.0
var _external_input_active: bool = false

func _ready() -> void:
	assert(tuning != null, "Car: no CarTuning resource assigned")
	mass = tuning.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = tuning.com_offset
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = false  # tire integration runs constantly; sleep would freeze ω state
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
	w.wheel_inertia = tuning.wheel_inertia
	w.tire_model = tuning.tire_model
	if is_front:
		w.stiffness = tuning.front_stiffness
		w.damping = tuning.front_damping
		w.is_driven = tuning.drive_axle == DRIVE_AXLE_FRONT or tuning.drive_axle == DRIVE_AXLE_ALL
	else:
		w.stiffness = tuning.rear_stiffness
		w.damping = tuning.rear_damping
		w.is_driven = tuning.drive_axle == DRIVE_AXLE_REAR or tuning.drive_axle == DRIVE_AXLE_ALL

func set_inputs(throttle: float, brake: float) -> void:
	_external_input_active = true
	_input_throttle = clampf(throttle, 0.0, 1.0)
	_input_brake = clampf(brake, 0.0, 1.0)

func clear_inputs() -> void:
	_external_input_active = false
	_input_throttle = 0.0
	_input_brake = 0.0

func _physics_process(_delta: float) -> void:
	if not _external_input_active:
		_input_throttle = Input.get_action_strength("throttle")
		_input_brake = Input.get_action_strength("brake")
	_distribute_torques()
	_apply_arb(_wheel_fl, _wheel_fr, tuning.front_arb_stiffness)
	_apply_arb(_wheel_rl, _wheel_rr, tuning.rear_arb_stiffness)

func _distribute_torques() -> void:
	var total_drive: float = _input_throttle * tuning.engine_torque_const
	var brake_per_wheel: float = _input_brake * tuning.brake_torque_max
	var driven_count: int = 0
	for w in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		if w.is_driven:
			driven_count += 1
	var drive_per_wheel: float = 0.0
	if driven_count > 0:
		drive_per_wheel = total_drive / float(driven_count)
	for w in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		w.drive_torque = drive_per_wheel if w.is_driven else 0.0
		w.brake_torque = brake_per_wheel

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
