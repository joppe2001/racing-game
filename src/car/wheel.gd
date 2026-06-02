class_name Wheel extends Node3D

# Phase 3-4: raycast suspension (Hooke spring + linear damper, one-sided spring).
# Phase 5: longitudinal tire forces (Pacejka via TireModel), wheel angular dynamics,
#          drive + brake torques.
# Phase 6: lateral tire forces from slip angle + combined-slip friction ellipse.
#          The contact-patch force vector is built from clipped fx (forward) and
#          fy (lateral) and applied as one apply_force. Steering angle comes from
#          car.gd rotating this node about Y, so forward/right read straight off
#          global_transform — the wheel itself stays steering-agnostic.
# Phase 7: per-wheel rolling resistance (Crr·normal_load) folded into the forward
#          force, outside the friction ellipse. Drag + downforce live on the chassis.
# Phase 10: the raycast collider's "surface" metadata scales grip (fx/fy + spin
#           stiffness) and rolling resistance per wheel, so two wheels on different
#           ground pull differently and the car yaws off-road.

const MIN_VEL_FOR_SLIP := 1.0  # plan task 5: min-velocity clamp avoids /0 in slip math
const GRIP_SETTLE_SPEED := 1.5  # m/s: below this the skid sound/marks are gated off (squared, so it fades fast) — a near-stationary tire's slip angle is meaningless and would otherwise scream from rest jitter. The lateral force itself is settled via an anti-overshoot clamp (see below), not by fading grip.

# Suspension
@export var rest_length: float = 0.5
@export var max_length: float = 0.7
@export var stiffness: float = 35000.0
@export var damping: float = 4500.0
@export var wheel_radius: float = 0.34

# Tire / drivetrain (set per-tick by car.gd; tire_model + is_driven set in car._ready)
@export var tire_model: TireModel
@export var is_driven: bool = false
@export var rolling_resistance: float = 0.015  # Crr, set per-wheel by car.gd (Phase 7)
var lat_grip_scale: float = 1.0  # per-axle lateral grip bias (rear < 1 → drift, set by car.gd)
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
var _slip_angle: float = 0.0
var _long_force: float = 0.0
var _lat_force: float = 0.0
var _grip_settle: float = 0.0  # 0..1 low-speed lateral-grip fade (0 at standstill → no rest jitter / phantom skid)
var _surface_type: int = SurfaceType.Type.ASPHALT  # cached for audio (Phase 12)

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

	# Surface under the wheel scales grip and rolling resistance (untagged → asphalt).
	_surface_type = SurfaceType.from_collider(hit.get("collider"))
	var grip_mult := SurfaceType.grip(_surface_type)
	var roll_mult := SurfaceType.roll_resist(_surface_type)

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

	# Contact-patch velocity, decomposed along the (steered) wheel axes.
	var right := global_transform.basis.x
	var v_contact := _body.linear_velocity + _body.angular_velocity.cross(_contact_point - com_world)
	var long_velocity := v_contact.dot(forward)
	var lat_velocity := v_contact.dot(right)

	# Slip ratio (longitudinal) and slip angle (lateral). Both use the same
	# min-velocity clamp so the math stays finite as the car approaches a stop.
	var long_denom: float = absf(long_velocity)
	if long_denom < MIN_VEL_FOR_SLIP:
		long_denom = MIN_VEL_FOR_SLIP
	_slip_ratio = (_wheel_angular_velocity * wheel_radius - long_velocity) / long_denom
	_slip_angle = atan2(lat_velocity, maxf(absf(long_velocity), MIN_VEL_FOR_SLIP))

	# Normal load: clamp damper contribution so suddenly-rising chassis doesn't
	# produce a negative load (which would flip tire force direction unphysically).
	var normal_load: float = spring_force + max(0.0, damper_force)

	# Raw Pacejka forces, then clip the combined vector to the friction ellipse so
	# longitudinal and lateral demand compete for the same grip (drift emerges here).
	var planar_speed := sqrt(long_velocity * long_velocity + lat_velocity * lat_velocity)
	_grip_settle = clampf(planar_speed / GRIP_SETTLE_SPEED, 0.0, 1.0)

	var fx: float = 0.0
	var fy: float = 0.0
	if tire_model != null:
		fx = tire_model.longitudinal_force(_slip_ratio, normal_load)
		fy = tire_model.lateral_force(_slip_angle, normal_load)
		var scale := tire_model.friction_scale(fx, fy, normal_load)
		# grip_mult (surface) shrinks the whole vector; lat_grip_scale biases only lateral
		# grip per axle (rear < 1 → the back steps out → drift).
		fx *= scale * grip_mult
		fy *= scale * grip_mult * lat_grip_scale
		# Anti-overshoot clamp: near a standstill the slip-angle math is stiff (a tiny lateral
		# wobble reads as a big slip angle → a large force that overshoots zero and oscillates —
		# the at-rest jitter / phantom skid). Cap the lateral force at what can only ARREST the
		# lateral slip velocity this step (≈ one wheel's share of the car's momentum), so it
		# settles instead of buzzing. At any real speed lat_velocity is large enough that this
		# ceiling sits well above the Pacejka force, so cornering grip is untouched.
		var max_settle: float = absf(lat_velocity) * _body.mass * 0.25 / delta
		fy = clampf(fy, -max_settle, max_settle)
	_long_force = fx
	_lat_force = fy

	# Rolling resistance: tire-hysteresis loss opposing the roll direction, ∝ normal
	# load. Ramped to zero below MIN_VEL_FOR_SLIP so it can't reverse the car at rest.
	# Kept outside the friction ellipse — it's a loss, not grip-limited tire force.
	var rr_force: float = -rolling_resistance * roll_mult * normal_load * clampf(long_velocity / MIN_VEL_FOR_SLIP, -1.0, 1.0)

	# fy > 0 means sliding toward +right, so the restoring force points along -right.
	var tire_force := forward * (fx + rr_force) - right * fy
	_body.apply_force(tire_force, _contact_point - _body.global_position)

	# Wheel angular dynamics: drive_torque adds, tire reaction (fx·r) opposes spin.
	# Use the clipped fx so wheelspin rises correctly once grip is spent on cornering.
	# Pass the local tire stiffness so the spin integrator damps it implicitly; clamp
	# ≥0 so the past-peak wheelspin region stays plain (genuine positive feedback).
	var dfx_dslip: float = 0.0
	if tire_model != null:
		dfx_dslip = maxf(0.0, tire_model.longitudinal_slope(_slip_ratio, normal_load)) * grip_mult
	var spin_stiffness := wheel_radius * wheel_radius * dfx_dslip / long_denom
	_integrate_wheel_spin(delta, -fx * wheel_radius, spin_stiffness)

	if _visual != null:
		_visual.position.y = -current_length

func _integrate_wheel_spin(delta: float, tire_torque: float, spin_stiffness: float = 0.0) -> void:
	# SEMI-IMPLICIT spin update. Only the tire-reaction torque is stiff near zero slip
	# (it depends on ω); drive torque does not, so it stays explicit to keep launch
	# response crisp. Damping the tire term by (1 + a·spin_stiffness) — backward-Euler
	# linearization, a = dt/inertia, spin_stiffness = r²·(dfx/dslip)/denom clamped ≥0 —
	# kills the ±30 kN coast buzz that plain explicit Euler produced. Brake then clamps
	# toward zero so the wheel locks cleanly.
	var a := delta / wheel_inertia
	var omega := _wheel_angular_velocity + a * drive_torque + a * tire_torque / (1.0 + a * spin_stiffness)
	if brake_torque > 0.0:
		var brake_d_omega: float = brake_torque * delta / wheel_inertia
		if brake_d_omega >= absf(omega):
			omega = 0.0
		else:
			omega -= signf(omega) * brake_d_omega
	_wheel_angular_velocity = omega

const SKID_SLIP_RATIO := 0.4    # |slip ratio| where rubber starts laying (spin / lock-up)
const SKID_SLIP_ANGLE := 0.15   # rad (~8.6°) of slip angle where a slide starts marking

func is_grounded() -> bool:
	return _grounded

func contact_point() -> Vector3:
	return _contact_point

# 0..1 "how hard is this wheel skidding right now" — drives skidmark alpha/width (Phase 16).
# Combines longitudinal slip (spin/lock-up) and lateral slip angle (slides/drift).
func skid_amount() -> float:
	if not _grounded:
		return 0.0
	var longitudinal := clampf((absf(_slip_ratio) - SKID_SLIP_RATIO) / 0.5, 0.0, 1.0)
	var lateral := clampf((absf(_slip_angle) - SKID_SLIP_ANGLE) / 0.4, 0.0, 1.0)
	# Gate (squared) by the low-speed factor so a near-stationary car never screeches / lays
	# marks — the slip-angle math is meaningless at a crawl and rest jitter would scream
	# otherwise (see GRIP_SETTLE_SPEED).
	return maxf(longitudinal, lateral) * _grip_settle * _grip_settle

func reset_spin() -> void:
	# Called by car reset (Phase 8) so a teleported car doesn't keep its old wheel spin.
	_wheel_angular_velocity = 0.0
	_slip_ratio = 0.0
	_slip_angle = 0.0
	_long_force = 0.0
	_lat_force = 0.0
	_grip_settle = 0.0

func _set_ungrounded() -> void:
	_grounded = false
	_suspension_compression = 0.0
	_spring_force = 0.0
	_damper_force = 0.0
	_slip_ratio = 0.0
	_slip_angle = 0.0
	_long_force = 0.0
	_lat_force = 0.0
	_grip_settle = 0.0
	if _visual != null:
		_visual.position.y = -max_length
