class_name Car extends RigidBody3D

# Phase 5: chassis + per-axle wheel tuning + anti-roll bars + drive/brake torque.
# Phase 6: front-wheel steering — the car rotates the front Wheel nodes about Y so
#          their lateral tire forces turn the car. Engine RPM curve, transmission,
#          and speed-sensitive/smoothed steering arrive in Phase 8+.
# Phase 7: chassis aero — quadratic drag (bounds top speed) + downforce (compresses
#          suspension for high-speed grip). Rolling resistance lives per-wheel.
# Phase 8: live input runs through InputController (curve + smoothing + ramps), front
#          lock is speed-sensitive, and reset_car snaps the car back to spawn.
# Forward = -Z. Positive steer = left. All numerics flow from the CarTuning resource.

const DRIVE_AXLE_FRONT := 0
const DRIVE_AXLE_REAR := 1
const DRIVE_AXLE_ALL := 2

const AIR_DENSITY := 1.225  # kg/m³ at sea level

@export var tuning: CarTuning

var _wheel_fl: Wheel
var _wheel_fr: Wheel
var _wheel_rl: Wheel
var _wheel_rr: Wheel

var _input_throttle: float = 0.0
var _input_brake: float = 0.0
var _input_steer: float = 0.0  # +1 = full left, -1 = full right
var _external_input_active: bool = false

var _input: InputController
var _spawn_transform: Transform3D  # restored by the reset_car action (Phase 13: checkpoints)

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

	_input = InputController.new(tuning)
	_spawn_transform = global_transform

	# Run after wheel children so ARB reads fresh compression each tick.
	process_priority = 10

func _apply_wheel_tuning(w: Wheel, is_front: bool) -> void:
	w.wheel_radius = tuning.wheel_radius
	w.rest_length = tuning.rest_length
	w.max_length = tuning.max_length
	w.wheel_inertia = tuning.wheel_inertia
	w.tire_model = tuning.tire_model
	w.rolling_resistance = tuning.rolling_resistance
	if is_front:
		w.stiffness = tuning.front_stiffness
		w.damping = tuning.front_damping
		w.is_driven = tuning.drive_axle == DRIVE_AXLE_FRONT or tuning.drive_axle == DRIVE_AXLE_ALL
	else:
		w.stiffness = tuning.rear_stiffness
		w.damping = tuning.rear_damping
		w.is_driven = tuning.drive_axle == DRIVE_AXLE_REAR or tuning.drive_axle == DRIVE_AXLE_ALL

func set_inputs(throttle: float, brake: float, steer: float = 0.0) -> void:
	_external_input_active = true
	_input_throttle = clampf(throttle, 0.0, 1.0)
	_input_brake = clampf(brake, 0.0, 1.0)
	_input_steer = clampf(steer, -1.0, 1.0)

func clear_inputs() -> void:
	_external_input_active = false
	_input_throttle = 0.0
	_input_brake = 0.0
	_input_steer = 0.0

func _physics_process(delta: float) -> void:
	if not _external_input_active:
		if Input.is_action_just_pressed("reset_car"):
			_reset_to_spawn()
		_input.update(delta)
		_input_throttle = _input.throttle
		_input_brake = _input.brake
		_input_steer = _input.steer
	_apply_steering()
	_distribute_torques()
	_apply_arb(_wheel_fl, _wheel_fr, tuning.front_arb_stiffness)
	_apply_arb(_wheel_rl, _wheel_rr, tuning.rear_arb_stiffness)
	_apply_aero()

func _reset_to_spawn() -> void:
	# No checkpoints yet (Phase 13) — snap to the spawn pose and kill all motion.
	global_transform = _spawn_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for w in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		w.reset_spin()

func _apply_aero() -> void:
	var v := linear_velocity
	var speed := v.length()
	if speed < 0.01:
		return
	# Drag: opposes the velocity vector, grows with v². F = 0.5·ρ·CdA·|v|·v.
	var drag := -0.5 * AIR_DENSITY * tuning.drag_area_cd * speed * v
	apply_central_force(drag)
	# Downforce: presses the chassis toward the track along its own down axis. This
	# compresses the suspension → higher tire normal load → more grip at speed (the
	# coupling is implicit; wheels read the deeper compression next tick).
	var down_mag := 0.5 * AIR_DENSITY * tuning.downforce_area_cl * speed * speed
	apply_central_force(-global_transform.basis.y * down_mag)

func _apply_steering() -> void:
	# Rotate the front wheel nodes about their local Y. Pure-Y rotation keeps the
	# suspension ray vertical (up is unchanged); only forward/right swing, so the
	# wheel reads its own steered heading off global_transform. +steer = left.
	# Lock eases off with speed (shared helper) so both live and testbench input turn
	# by the same angle at a given speed; smoothing/curve already applied upstream.
	var angle := InputController.steer_angle_rad(_input_steer, linear_velocity.length(), tuning)
	_wheel_fl.rotation.y = angle
	_wheel_fr.rotation.y = angle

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
