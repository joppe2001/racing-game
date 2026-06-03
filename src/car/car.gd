class_name Car extends RigidBody3D

# Trackmania-style arcade physics. The chassis is ONE rigid body; the four Wheel nodes are
# raycast contact/suspension probes (TM's model: a single body + 4 wheels feeding forces in).
# car.gd owns the physics tick and applies, per tick:
#
#   • DRIVE force along the ground-forward, tapering by speed band (TMGrip.drive_factor) — strong
#     launch, weak top end (the TM acceleration curve). Light drag sets a natural ~400 km/h top.
#   • LATERAL grip per grounded wheel, capped at lateral_grip · TMGrip.grip_factor(speed) · surface.
#     Below the cap the tire kills sideways velocity (rails); above it the wheel slides — THE
#     Trackmania drift. Handbrake cuts the rear cap to break the back loose on demand.
#   • AIR control when no wheel touches: steer commands a yaw rate, brake damps pitch/roll (the
#     "airbrake"); no thrust or grip — only (strong) gravity acts on the trajectory.
#
# Forward = -Z, +steer = left. All magnitudes flow from the CarTuning resource and are
# accelerations (×mass → force). Physics runs at a fixed 100 Hz (project.godot), like TM.

@export var tuning: CarTuning

const STICTION_SPEED := 0.5   # m/s: below this, with no throttle/brake, residual creep + yaw is bled off
const STICTION_DAMP := 0.3
const SKID_START_DEG := 4.0   # car sideslip (deg) where skid marks / tire screech begin — gripping corners sit ~2-3°, so this stays clean but marks appear the moment a slide starts (TM-like) instead of needing a hard drift

var _wheel_fl: Wheel
var _wheel_fr: Wheel
var _wheel_rl: Wheel
var _wheel_rr: Wheel
var _wheels: Array[Wheel] = []

var _input_throttle: float = 0.0
var _input_brake: float = 0.0
var _input_steer: float = 0.0  # +1 = full left
var _input_handbrake: float = 0.0
var _external_input_active: bool = false

var _input: InputController
var _spawn_transform: Transform3D

var _steer_angle: float = 0.0  # current actual front-wheel angle (rad), chases the command
var _steer_max_angle: float = 0.0  # current speed-tapered max steer angle (rad), set in _apply_steering
var _wheelbase: float = 3.4    # front-to-rear axle spacing (cached in _ready)
var _drift: float = 0.0        # 0..1 rear-grip shed (brake-slide / handbrake), drives the drift
var _drift_initiated: bool = false  # true only after an INTENTIONAL drift trigger (brake-slide/handbrake)
var _drift_sign: int = 0       # latched drift direction (sign of sideslip); 0 = not drifting
var _drifting: bool = false
var _rpm: float = 0.0          # cosmetic — tachometer + engine audio
var _gear: int = 1
var _boost_timer: float = 0.0  # s remaining on an active turbo-pad boost (0 = none)
var _boost_accel: float = 0.0  # m/s² peak forward kick of the active boost
var _boost_duration: float = 0.0  # s the active boost was set for (the taper reference)

func _ready() -> void:
	assert(tuning != null, "Car: no CarTuning resource assigned")
	mass = tuning.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = tuning.com_offset
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = false
	gravity_scale = tuning.gravity / 9.81  # project default_gravity is 9.81; scale to TM's stronger pull
	inertia = _compute_box_inertia(tuning.chassis_size, tuning.mass) * tuning.inertia_tensor_scale

	var pm := PhysicsMaterial.new()
	pm.friction = tuning.collision_friction
	pm.bounce = tuning.collision_bounce
	physics_material_override = pm

	_wheel_fl = $WheelFL as Wheel
	_wheel_fr = $WheelFR as Wheel
	_wheel_rl = $WheelRL as Wheel
	_wheel_rr = $WheelRR as Wheel
	_wheels = [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]
	_wheelbase = maxf(absf(_wheel_fl.position.z - _wheel_rl.position.z), 0.1)
	_apply_wheel_tuning(_wheel_fl, true)
	_apply_wheel_tuning(_wheel_fr, true)
	_apply_wheel_tuning(_wheel_rl, false)
	_apply_wheel_tuning(_wheel_rr, false)

	_input = InputController.new(tuning)
	_spawn_transform = global_transform

func _apply_wheel_tuning(w: Wheel, is_front: bool) -> void:
	w.wheel_radius = tuning.wheel_radius
	w.rest_length = tuning.rest_length
	w.max_length = tuning.max_length
	w.steerable = is_front
	w.stiffness = tuning.front_stiffness if is_front else tuning.rear_stiffness
	w.damping = tuning.front_damping if is_front else tuning.rear_damping

func set_inputs(throttle: float, brake: float, steer: float = 0.0, handbrake: float = 0.0) -> void:
	_external_input_active = true
	_input_throttle = clampf(throttle, 0.0, 1.0)
	_input_brake = clampf(brake, 0.0, 1.0)
	_input_steer = clampf(steer, -1.0, 1.0)
	_input_handbrake = clampf(handbrake, 0.0, 1.0)

func clear_inputs() -> void:
	_external_input_active = false
	_input_throttle = 0.0
	_input_brake = 0.0
	_input_steer = 0.0
	_input_handbrake = 0.0

func _physics_process(delta: float) -> void:
	if not _external_input_active:
		if Input.is_action_just_pressed("reset_car"):
			_reset_to_spawn()
		_input.update(delta)
		_input_throttle = _input.throttle
		_input_brake = _input.brake
		_input_steer = _input.steer
		_input_handbrake = Input.get_action_strength("handbrake")

	# 1) Suspension + contact for every wheel (must run before grip/drive forces).
	for w in _wheels:
		w.update_suspension(delta)

	# 2) Steering (rotate the front wheels so their lateral axis points where we steer).
	_apply_steering(delta)

	# 3) Ground frame from the wheels actually touching down.
	var grounded := _grounded_wheels()
	if grounded.is_empty():
		_air_control(delta)
		for w in _wheels:
			w.report_skid(0.0)
		_drifting = false
	else:
		var ground_normal := _average_normal(grounded)
		var ground_fwd := _ground_forward(ground_normal)
		_update_drift_factor()
		_apply_drive(ground_fwd, ground_normal, grounded)
		_apply_lateral_grip(delta, grounded)
		_apply_drift_carve(delta)
		_apply_stability()
		_limit_drift_angle()
		_apply_speed_cap(ground_normal)
		_apply_low_speed_stiction()

	_apply_boost(delta)  # turbo pads kick whether grounded or airborne (TM Reactor-style)
	_update_engine_feel()

# --- Steering -----------------------------------------------------------------

# Current actual front-wheel steer angle (rad, +left). Used by the cosmetic wheel rig.
func steer_angle_rad() -> float:
	return _steer_angle

func _apply_steering(delta: float) -> void:
	var speed := linear_velocity.length()
	# Generous lock that only tapers a bit at high speed (the grip cap, not the steering, does the
	# limiting — so the car stays nimble and can rotate into a drift; it just understeers/slides at
	# speed instead of whipping). Full mechanical lock at low speed for tight, snappy turns.
	var taper := clampf(speed / maxf(tuning.steer_taper_speed, 0.1), 0.0, 1.0)
	var max_angle := deg_to_rad(lerpf(tuning.steer_max_low_deg, tuning.steer_max_high_deg, taper))
	# Countersteer authority: ONLY when steering AGAINST the slide (true countersteer) do we unlock
	# toward full lock. Steering INTO the slide is NOT unlocked, so it can't amplify into a whip-out.
	var signed_ss := _signed_sideslip_deg()
	if absf(signed_ss) > tuning.steer_countersteer_deg and _input_steer != 0.0 and signf(_input_steer) == signf(signed_ss):
		var blend := clampf((absf(signed_ss) - tuning.steer_countersteer_deg) / 25.0, 0.0, 1.0)
		max_angle = lerpf(max_angle, deg_to_rad(tuning.steer_max_low_deg), blend)
	_steer_max_angle = max_angle
	var target := _input_steer * max_angle
	_steer_angle = move_toward(_steer_angle, target, tuning.steer_rate * delta)
	_wheel_fl.rotation.y = _steer_angle
	_wheel_fr.rotation.y = _steer_angle

# --- Longitudinal: drive / brake / reverse + resistance -----------------------

func _apply_drive(ground_fwd: Vector3, ground_normal: Vector3, grounded: Array[Wheel]) -> void:
	# Surface under the wheels (averaged): grass/dirt give WEAK drive traction + heavy bog-down drag.
	var drive_mult := 0.0
	var surf_drag := 0.0
	for w in grounded:
		drive_mult += SurfaceType.drive(w._surface_type)
		surf_drag += SurfaceType.drag(w._surface_type)
	var inv_n := 1.0 / float(grounded.size())
	drive_mult *= inv_n
	surf_drag *= inv_n

	var v := linear_velocity
	var v_fwd := v.dot(ground_fwd)
	var speed_kmh := v_fwd * 3.6
	var ground_vel := v - ground_normal * v.dot(ground_normal)
	var sp := ground_vel.length()

	# Drive can't push effectively when the car is pointed away from its travel (cos of sideslip):
	# a near-sideways car makes little forward force → no powering a donut/spin. Aligned = full drive.
	var align := 1.0
	if sp > 1.0:
		align = clampf((ground_vel / sp).dot(ground_fwd), tuning.drive_align_floor, 1.0)

	if _input_throttle > 0.01:
		if v_fwd < -0.5:
			# Moving backward + throttle (forward) → BRAKE the reverse at full force, like every racer.
			# (No align/drift cuts here — this is braking, not driving.)
			apply_central_force(ground_fwd * tuning.brake_decel * _input_throttle * mass)
		else:
			# Full power in a CONTROLLED drift (so you can power-maintain a speedslide); power is cut
			# only at "spin risk" (low speed or over-angled) so a throttle-fed donut can't sustain.
			var drive_cut := lerpf(1.0, tuning.drift_drive_cut, _spin_risk()) if _drift_initiated else 1.0
			var a := tuning.drive_accel * TMGrip.drive_factor(speed_kmh) * drive_mult * align * drive_cut * _input_throttle
			# Drive along the NOSE when gripping, blending toward the TRAVEL direction as you slide:
			# throttle then MAINTAINS a drift (adds speed along travel) instead of pulling the velocity
			# back in line with the nose (which was collapsing the slide). Normal driving is unchanged
			# (nose ≈ travel at ~0 sideslip).
			var drive_dir := ground_fwd
			if sp > 5.0:
				drive_dir = ground_fwd.slerp(ground_vel / sp, clampf(_sideslip_deg() / 30.0, 0.0, 1.0))
			apply_central_force(drive_dir * a * mass)

	if _input_brake > 0.01:
		if v_fwd > 0.5:
			# Moving forward + brake → brake.
			apply_central_force(-ground_fwd * tuning.brake_decel * _input_brake * mass)
		elif _input_throttle < 0.01:
			# Stopped/slow + brake (and not throttling) → reverse. Gated off throttle so brake+throttle
			# don't fight at a standstill (was "stuck in reverse").
			apply_central_force(-ground_fwd * tuning.reverse_accel * _input_brake * mass)

	# Resistance: rolling + quadratic air drag + per-surface bog-down (surf_drag·speed). The
	# bog-down opposes the full ground velocity, so it also kills a sideways grass slide fast.
	if sp > 0.1:
		var resist := tuning.rolling_resist + tuning.drag_coef * sp * sp + surf_drag * sp
		apply_central_force(-ground_vel.normalized() * resist * mass)

# --- Lateral: the Trackmania grip cap (per grounded wheel) ---------------------

func _apply_lateral_grip(delta: float, grounded: Array[Wheel]) -> void:
	var mass_share := mass / 4.0  # constant share so grip doesn't jump as wheels lift
	var fwd_kmh := absf(linear_velocity.dot(-global_transform.basis.z)) * 3.6
	var falloff := TMGrip.grip_factor(fwd_kmh)
	# ASYMMETRIC drift shed (the real-drift balance): the REAR sheds HARD (drift_grip_min, big
	# oversteer → the nose snaps into the corner → sharp turn-in + the slide HOLDS), while the FRONT
	# keeps most of its grip (drift_front_grip) so it pulls the velocity around the corner (CARVES,
	# instead of sliding straight). Out of a drift → full grip on both → normal cornering unchanged.
	var rear_mult := lerpf(1.0, tuning.drift_grip_min, _drift)
	var front_mult := lerpf(1.0, tuning.drift_front_grip, _drift)
	var com_world := global_transform * center_of_mass
	var ss := _sideslip_deg()
	var skid := clampf((ss - SKID_START_DEG) / 14.0, 0.0, 1.0)  # marks from ~4°, full by ~18° of slide (visible early)
	for w in grounded:
		var right := w.global_transform.basis.x
		var v_lat := w.contact_velocity().dot(right)
		var needed := -mass_share * v_lat * tuning.grip_bite / delta
		var cap := tuning.lateral_grip * falloff * SurfaceType.grip(w._surface_type) * mass_share
		cap *= front_mult if w.steerable else rear_mult
		# Apply at COM height: keeps the yaw moment (turning) but drops the roll moment (no tick-rock).
		var off := w._contact_point - global_position
		off.y = com_world.y - global_position.y
		apply_force(right * clampf(needed, -cap, cap), off)
		w.report_skid(skid)

	# Drift speed: scrub when sliding (∝ angle²) + SPEEDSLIDE gain at the optimal angle/high speed.
	_drifting = ss > tuning.drift_hold_deg and linear_velocity.length() > tuning.drift_floor_speed
	if _drifting and linear_velocity.length() > 3.0:
		var over := clampf((ss - tuning.drift_hold_deg) / (90.0 - tuning.drift_hold_deg), 0.0, 1.0)
		apply_central_force(-linear_velocity.normalized() * tuning.slide_scrub * over * over * mass)
		var quality := clampf(1.0 - absf(ss - tuning.speedslide_angle) / tuning.speedslide_falloff, 0.0, 1.0)
		var sf := clampf((linear_velocity.length() * 3.6 - tuning.speedslide_min_kmh) / 120.0, 0.0, 1.0)
		apply_central_force(linear_velocity.normalized() * tuning.speedslide_boost * quality * sf * mass)


# Drift trigger: braking-WHILE-steering or the handbrake sheds rear grip → the rear steps out and
# the car rotates INTO the corner. A developed slide also sustains itself (more on the gas), so it
# holds; ease off / straighten → _drift decays → the rear re-grips → the drift cancels. Speed-gated.
func _update_drift_factor() -> void:
	var gate := _drift_speed_gate()
	var trigger := clampf(_input_brake * absf(_input_steer) * tuning.drift_brake_gain + _input_handbrake, 0.0, 1.0)
	var target := trigger * gate
	var ss := _sideslip_deg()
	# Track an INTENTIONAL drift: it begins only on a real trigger (brake-slide / handbrake) and
	# ends once the slide settles. The sideslip-driven SUSTAIN below applies ONLY while intentional —
	# so pure hard cornering (no brake/handbrake) NEVER sheds rear grip and can't "slide on its own".
	if trigger > 0.15:
		_drift_initiated = true
	elif ss < tuning.drift_hold_deg:
		_drift_initiated = false
		_drift_sign = 0
	# Latch the drift direction (sign of the slide; predicted from steer until the slide develops).
	if _drift_initiated and _drift_sign == 0:
		var s := _signed_sideslip_deg()
		_drift_sign = int(signf(s)) if absf(s) > 4.0 else -int(signf(_input_steer))
	if _drift_initiated:
		# Sustain the slide OFF-BRAKE (the TM "brake-tap, then HOLD the angle with steering"): holding
		# steer INTO the slide (commit) keeps it; a developed slide also carries on its own momentum;
		# throttle adds power-oversteer. Lift/countersteer/straighten → sideslip falls < drift_hold →
		# re-grip → cancel. All speed-gated → fades as you slow (and no low-speed donut).
		var steer_into := (-_input_steer * float(_drift_sign)) if _drift_sign != 0 else 0.0
		# Holding steer INTO the slide keeps the rear loose, so a brake-TAP-then-hold keeps developing
		# the slide instead of re-gripping and stalling. Straighten/countersteer → steer_into falls →
		# re-grip → cancel.
		var commit := clampf(steer_into, 0.0, 1.0) * gate * 0.85
		# Momentum CAPPED low — a developed slide carries itself a little, but it must NOT be a positive
		# feedback loop (more angle → more shed → more angle → spin). Commit + throttle are the real hold.
		var momentum := clampf((ss - tuning.drift_hold_deg) / 12.0, 0.0, 1.0) * gate * 0.4
		var power := tuning.drift_sustain * _input_throttle * gate
		var sustain := maxf(maxf(commit, momentum), power)
		# SELF-LIMITING: the off-brake hold is full below the target drift angle (slide BUILDS → snappy
		# init) but tapers to 0 above it (rear re-grips → the slide SETTLES at the target instead of
		# running away to a spin, and a shallow speedslide isn't forced deeper). The brake trigger above
		# is NOT tapered, so an active brake-slide can still be steered deeper. This is the equilibrium
		# the old constant-commit lacked (every committed slide blew out to ~70-90°).
		var angle_taper := clampf(1.0 - (ss - tuning.drift_hold_target) / 16.0, 0.0, 1.0)
		target = maxf(target, sustain * angle_taper)
	# Ramp the rear-grip shed in/out: FAST engage (a brake-tap kicks the rear loose at once → snappy
	# TM initiation) but MODERATE release (an uncommitted tap re-grips quickly = a normal brake tap;
	# holding steer-into/throttle keeps target high so the slide sustains).
	var rate := tuning.drift_engage_rate if target > _drift else tuning.drift_release_rate
	_drift = move_toward(_drift, target, rate * get_physics_process_delta_time())

# During a drift: a gentle CARVE (rotate the velocity toward the nose so the path follows the
# rotation) — the front-grip + rear-shed do most of the cornering physically; this just helps the
# path follow. + anti-donut rotation-scrub (spin-risk gated).
func _apply_drift_carve(delta: float) -> void:
	if _drift < 0.1:
		return
	var hv := linear_velocity
	hv.y = 0.0
	var sp := hv.length()
	if sp < 5.0:
		return
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return
	fwd = fwd.normalized()
	var cur := hv / sp
	var new_dir := cur.slerp(fwd, clampf(tuning.drift_carve * _drift * delta, 0.0, 0.5))
	var rot_scrub := tuning.drift_yaw_scrub * absf(angular_velocity.y) * _drift * _spin_risk()
	var new_sp := maxf(sp - rot_scrub * delta, 0.0)
	linear_velocity = Vector3(new_dir.x * new_sp, linear_velocity.y, new_dir.z * new_sp)

# Desired-yaw tracker (bicycle model): nudges actual yaw toward what the steering asks for — aids
# turn-in + damps spin WITHOUT fighting the commanded turn. Fades across the drift band so a slide
# holds, re-engages past drift_max_deg to catch a true spin. Inertia-scaled (gain ≈ 1/s).
func _apply_stability() -> void:
	if linear_velocity.length() < 1.0:
		return
	var fwd := -global_transform.basis.z
	var fwd_speed := linear_velocity.dot(fwd)
	var v_len := linear_velocity.length()
	# The achievable turn rate is the MIN of two limits:
	#  • grip:     ω ≤ grip·surface/v  (high speed → small; can't out-corner the tires)
	#  • geometry: ω ≤ |v_fwd|·tan(max_steer)/wheelbase  (low speed → small; a slow car can't yaw fast)
	# Taking the min fixes the low-speed/standstill SPIN: grip/v explodes as v→0, but geometry→0, so the
	# target yaw goes to ~0 at a standstill (no instant spin), and rises naturally as you gain speed.
	# NOTE: grip_yaw is NOT surface-scaled — surface affects how much you SLIDE (the lateral grip cap
	# in _apply_lateral_grip), not how well you can point the car. You steer the same on grass/dirt;
	# you just slide more. (Surface-scaling this throttled steering on grass/dirt — that was a bug.)
	var grip_yaw := tuning.lateral_grip * TMGrip.grip_factor(v_len * 3.6) / maxf(v_len, 3.0)
	var geom_yaw := absf(fwd_speed) * tan(_steer_max_angle) / _wheelbase
	var turn_cap := minf(grip_yaw, geom_yaw)
	# Proportional to steer (natural, not binary), signed by travel direction (handles reverse).
	var desired_yaw := _input_steer * turn_cap * signf(fwd_speed)
	var excess := angular_velocity.y - desired_yaw
	var ss := _sideslip_deg()
	var floor_fade := tuning.drift_fade_floor
	var fade := 1.0
	if ss > tuning.drift_max_deg:
		fade = clampf(floor_fade + (ss - tuning.drift_max_deg) / 12.0, floor_fade, 1.6)  # re-engage HARD to catch a spin (overrides)
	else:
		# Below the spin threshold the assist fades by whichever is FURTHER along: the slide angle
		# (sideslip past drift_hold) OR the DRIFT INTENT (_drift, set by a brake-slide/handbrake). The
		# intent term fixes sluggish initiation — committing to a brake-TAP drops the assist at once so
		# the rear steps out fast, instead of the assist damping the rotation until sideslip claws past
		# drift_hold (a barrier a quick tap can't punch through). Normal driving (_drift=0) keeps full
		# anti-spin; the >drift_max_deg branch above still overrides to catch a real spin.
		var ss_fade := 1.0
		if ss > tuning.drift_hold_deg:
			ss_fade = lerpf(1.0, floor_fade, (ss - tuning.drift_hold_deg) / maxf(tuning.drift_max_deg - tuning.drift_hold_deg, 1.0))
		var intent_fade := lerpf(1.0, floor_fade, _drift)
		fade = minf(ss_fade, intent_fade)
	fade = lerpf(1.0, fade, _drift_speed_gate())  # full assist at low speed so a slide can't persist to a crawl
	apply_torque(Vector3.UP * (-excess * tuning.stability_assist * fade) * inertia.y)

# Generous spin SAFETY (not a drift cap): only past ~90° — i.e. when the nose has swung past
# sideways toward facing backward — do we bleed the excess yaw, so the car can't complete a 180°
# spin. Big satisfying drifts up to ~90° are left completely free; this only stops a true spin-out.
func _limit_drift_angle() -> void:
	var speed := linear_velocity.length()
	if speed < 3.0:
		return
	var ss := _sideslip_deg()
	var limit := 90.0
	if ss <= limit:
		return
	var fwd_speed := linear_velocity.dot(-global_transform.basis.z)
	var desired_yaw := fwd_speed * tan(_steer_angle) / _wheelbase
	var over := angular_velocity.y - desired_yaw
	var k := clampf((ss - limit) / 25.0, 0.15, 1.0)
	var av := angular_velocity
	av.y -= over * k
	angular_velocity = av

# Unsigned sideslip (deg): how sideways the car is, FOLDED so straight reverse reads 0, not 180 —
# otherwise reversing (velocity opposite the nose) looks like a huge drift (FX + speed-scrub).
func _sideslip_deg() -> float:
	var a := absf(_signed_sideslip_deg())  # 0..180
	return minf(a, 180.0 - a)

# Signed sideslip (deg): + = velocity is to the LEFT of the nose. Lets us tell a true countersteer
# (steer sign matches the slide sign) from steering INTO the slide.
func _signed_sideslip_deg() -> float:
	var v := linear_velocity
	v.y = 0.0
	if v.length() < 2.0:
		return 0.0
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return 0.0
	return rad_to_deg(fwd.normalized().signed_angle_to(v.normalized(), Vector3.UP))

# 0 for a CONTROLLED high-speed drift (speedslide), → 1 for a low-speed or over-angled spin. Gates
# the anti-donut power-cut + rotation-scrub so they punish spins/donuts but leave a clean slide alone.
func _spin_risk() -> float:
	var low_speed := clampf((tuning.drift_power_min_kmh - linear_velocity.length() * 3.6) / 40.0, 0.0, 1.0)
	var overcooked := clampf((_sideslip_deg() - tuning.drift_overcook_deg) / 30.0, 0.0, 1.0)
	return maxf(low_speed, overcooked)

# 0 below drift_floor_speed → 1 at drift_min_speed. Gates drift shedding + stability fade together.
func _drift_speed_gate() -> float:
	var span := maxf(tuning.drift_min_speed - tuning.drift_floor_speed, 0.1)
	return clampf((linear_velocity.length() - tuning.drift_floor_speed) / span, 0.0, 1.0)

func _apply_speed_cap(ground_normal: Vector3) -> void:
	var v := linear_velocity
	var ground_vel := v - ground_normal * v.dot(ground_normal)
	var sp := ground_vel.length()
	if sp > tuning.max_speed:
		linear_velocity = ground_vel.normalized() * tuning.max_speed + ground_normal * v.dot(ground_normal)

func _apply_low_speed_stiction() -> void:
	# A parked car (no input) should sit dead still — bleed off residual creep + yaw jitter.
	if _input_throttle > 0.01 or _input_brake > 0.01 or _input_handbrake > 0.01:
		return
	var hv := linear_velocity
	if hv.x * hv.x + hv.z * hv.z > STICTION_SPEED * STICTION_SPEED:
		return
	hv.x = lerpf(hv.x, 0.0, STICTION_DAMP)
	hv.z = lerpf(hv.z, 0.0, STICTION_DAMP)
	linear_velocity = hv
	angular_velocity = angular_velocity.lerp(Vector3.ZERO, STICTION_DAMP)

# --- Boosters (turbo / speed pads) --------------------------------------------

# Called by a BoostPad Area3D when the car drives onto it. level: 0=Normal, 1=Super, 2=Ultra
# (rising strength). Maps the tier to a peak acceleration from tuning and (re)arms the boost timer.
func apply_boost_level(level: int) -> void:
	var accel := tuning.boost_accel_normal
	if level == 1:
		accel = tuning.boost_accel_super
	elif level >= 2:
		accel = tuning.boost_accel_ultra
	# Overlapping / chained pads: keep the STRONGER kick and restart the window so pads stack their
	# duration instead of a weaker/expiring one cutting a fresh one short.
	_boost_accel = maxf(_boost_accel, accel) if _boost_timer > 0.0 else accel
	_boost_duration = maxf(tuning.boost_duration, 0.01)
	_boost_timer = _boost_duration

# Apply the active boost as a forward force that tapers from full → 0 across its window (a punch
# that fades). Pushes along horizontal TRAVEL so it adds speed without yawing the car; from a
# near-stop it fires along the nose so a standing-start pad still launches you. The surface speed
# cap (_apply_speed_cap) still bounds the result.
func _apply_boost(delta: float) -> void:
	if _boost_timer <= 0.0 or _boost_duration <= 0.0:
		return
	var dir := linear_velocity
	dir.y = 0.0
	if dir.length() < 3.0:
		dir = -global_transform.basis.z
		dir.y = 0.0
	if dir.length() < 0.01:
		_boost_timer = maxf(_boost_timer - delta, 0.0)
		return
	var taper := _boost_timer / _boost_duration  # 1 → 0 over the window
	apply_central_force(dir.normalized() * _boost_accel * taper * mass)
	_boost_timer = maxf(_boost_timer - delta, 0.0)

# --- Air control --------------------------------------------------------------

func _air_control(delta: float) -> void:
	var up := global_transform.basis.y
	var w := angular_velocity
	# Steer commands a yaw rate about the car's up axis (preserve other rotation = momentum).
	var yaw_now := w.dot(up)
	var yaw_target := _input_steer * tuning.air_yaw_rate
	var yaw_new := move_toward(yaw_now, yaw_target, tuning.air_yaw_accel * delta)
	w += up * (yaw_new - yaw_now)
	# Airbrake: braking damps pitch + roll spin so the car lands flat (yaw is preserved).
	if _input_brake > 0.1:
		var yaw_component := up * w.dot(up)
		var pitch_roll := w - yaw_component
		w -= pitch_roll * clampf(tuning.air_brake_damp * delta, 0.0, 1.0)
	angular_velocity = w

# --- Cosmetic engine model (tachometer + audio only) --------------------------

func _update_engine_feel() -> void:
	var v_fwd := linear_velocity.dot(-global_transform.basis.z)
	var speed_kmh := absf(v_fwd) * 3.6
	if v_fwd < -0.5:
		_gear = -1
	elif speed_kmh < 1.0 and _input_throttle < 0.01:
		_gear = 0
	else:
		var per := tuning.engine_top_kmh / float(maxi(tuning.gear_count, 1))
		_gear = clampi(int(speed_kmh / per) + 1, 1, tuning.gear_count)
		var into := fmod(speed_kmh, per) / per
		var target := lerpf(tuning.idle_rpm, tuning.redline_rpm, into)
		_rpm = lerpf(_rpm, maxf(target, tuning.idle_rpm), 0.25)
		return
	_rpm = lerpf(_rpm, tuning.idle_rpm + tuning.redline_rpm * 0.25 * _input_throttle, 0.25)

# --- Reset / respawn ----------------------------------------------------------

func set_respawn(t: Transform3D) -> void:
	_spawn_transform = t

func _reset_to_spawn() -> void:
	global_transform = _spawn_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_steer_angle = 0.0
	_boost_timer = 0.0
	_boost_accel = 0.0
	for w in _wheels:
		w.reset_spin()

# --- Helpers ------------------------------------------------------------------

func _grounded_wheels() -> Array[Wheel]:
	var out: Array[Wheel] = []
	for w in _wheels:
		if w._grounded:
			out.append(w)
	return out

func _average_normal(grounded: Array[Wheel]) -> Vector3:
	var n := Vector3.ZERO
	for w in grounded:
		n += w._contact_normal
	return n.normalized() if n.length() > 0.01 else Vector3.UP

func _ground_forward(ground_normal: Vector3) -> Vector3:
	var fwd := -global_transform.basis.z
	var projected := fwd - ground_normal * fwd.dot(ground_normal)
	return projected.normalized() if projected.length() > 0.01 else fwd

# --- Telemetry for HUD / cameras / audio / FX (unchanged contract) ------------

func engine_rpm() -> float:
	return _rpm

func current_gear() -> int:
	return _gear

func redline() -> float:
	return tuning.redline_rpm

func steer_input() -> float:
	return _input_steer

func is_drifting() -> bool:
	return _drifting

# True while a turbo-pad boost is active — for HUD / camera FOV kick / boost FX + audio.
func is_boosting() -> bool:
	return _boost_timer > 0.0

func wheels() -> Array:
	return _wheels

func avg_suspension_compression() -> float:
	var sum := 0.0
	for w in _wheels:
		sum += w._suspension_compression
	return sum * 0.25

func surface_roughness() -> float:
	var sum := 0.0
	var n := 0
	for w in _wheels:
		if w._grounded:
			sum += SurfaceType.roughness(w._surface_type)
			n += 1
	return sum / float(n) if n > 0 else 0.0

static func _compute_box_inertia(size: Vector3, m: float) -> Vector3:
	var sx2 := size.x * size.x
	var sy2 := size.y * size.y
	var sz2 := size.z * size.z
	return Vector3(
		m * (sy2 + sz2) / 12.0,
		m * (sx2 + sz2) / 12.0,
		m * (sx2 + sy2) / 12.0,
	)
