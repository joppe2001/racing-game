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
const STICTION_SPEED := 0.6   # m/s (~2 km/h): below this, with no throttle/brake, a parked car's residual creep + yaw jitter is bled off so it sits dead still (the tire model is numerically stiff near zero slip and otherwise buzzes 0↔1 km/h)
const STICTION_DAMP := 0.35    # fraction of the residual horizontal + angular velocity removed per physics tick while stictioned
const IMPACT_G := 8.0          # one-tick deceleration (g) that counts as a crash → brief hit-stop (Phase 16)
const HITSTOP_TIME := 0.06     # seconds of near-freeze on a hard impact (the tactile "crunch")
const HITSTOP_SCALE := 0.04    # Engine.time_scale during the freeze

@export var tuning: CarTuning

var _wheel_fl: Wheel
var _wheel_fr: Wheel
var _wheel_rl: Wheel
var _wheel_rr: Wheel

var _input_throttle: float = 0.0
var _input_brake: float = 0.0
var _input_steer: float = 0.0  # +1 = full left, -1 = full right
var _input_handbrake: float = 0.0
var _external_input_active: bool = false
var _drifting: bool = false  # true only during an INTENTIONAL drift (brake+steer / handbrake) or above grip_loss_speed; gates rear-grip shedding, countersteer-unlock, and assist-fade so pure steering stays planted
var _prev_speed: float = 0.0
var _hitstopping: bool = false

var _input: InputController
var _spawn_transform: Transform3D  # restored by the reset_car action (Phase 13: checkpoints)

var _engine: CarEngine
var _transmission: Transmission
var _differential: Differential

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
	_engine = CarEngine.new(tuning)
	_transmission = Transmission.new(tuning)
	_differential = Differential.new(tuning)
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
	w.lat_grip_scale = 1.0 if is_front else tuning.rear_grip_balance
	if is_front:
		w.stiffness = tuning.front_stiffness
		w.damping = tuning.front_damping
		w.is_driven = tuning.drive_axle == DRIVE_AXLE_FRONT or tuning.drive_axle == DRIVE_AXLE_ALL
	else:
		w.stiffness = tuning.rear_stiffness
		w.damping = tuning.rear_damping
		w.is_driven = tuning.drive_axle == DRIVE_AXLE_REAR or tuning.drive_axle == DRIVE_AXLE_ALL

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
		if not tuning.automatic_transmission:
			if Input.is_action_just_pressed("shift_up"):
				_transmission.shift_up()
			if Input.is_action_just_pressed("shift_down"):
				_transmission.shift_down()
		_input.update(delta)
		_input_throttle = _input.throttle
		_input_brake = _input.brake
		_input_steer = _input.steer
		_input_handbrake = Input.get_action_strength("handbrake")
	_check_impact_hitstop(delta)
	_update_drift_state()
	_apply_steering()
	_update_drivetrain(delta)
	_apply_arb(_wheel_fl, _wheel_fr, tuning.front_arb_stiffness)
	_apply_arb(_wheel_rl, _wheel_rr, tuning.rear_arb_stiffness)
	_apply_aero()
	_apply_drift_scrub()
	_apply_upright_assist()
	_apply_stability_assist()
	_apply_low_speed_stiction()

func _apply_low_speed_stiction() -> void:
	# A parked car (no throttle/brake) should sit DEAD still. The tire model is numerically stiff
	# near zero slip and leaves a tiny residual creep + yaw wiggle (the 0↔1 km/h buzz + phantom
	# skid). Below a crawl, with no driver input, bleed off the horizontal + angular velocity so
	# it settles. Vertical velocity is left alone so the suspension can still settle/compress.
	# Disabled the instant you touch throttle or brake, so it never fights real driving.
	if _input_throttle > 0.01 or _input_brake > 0.01:
		return
	var hv := linear_velocity
	if hv.x * hv.x + hv.z * hv.z > STICTION_SPEED * STICTION_SPEED:
		return
	hv.x = lerpf(hv.x, 0.0, STICTION_DAMP)
	hv.z = lerpf(hv.z, 0.0, STICTION_DAMP)
	linear_velocity = hv
	angular_velocity = angular_velocity.lerp(Vector3.ZERO, STICTION_DAMP)

func _apply_stability_assist() -> void:
	# Yaw-rate assist: nudge the actual yaw rate toward the rate the steering is asking for
	# (bicycle model: yaw = v·tan(δ)/wheelbase). If the car is under-rotating (understeer) it
	# adds yaw to help turn-in; if it's over-rotating (slide / weave wobble) it damps it.
	# Either way it never fights the commanded turn. Braking RELEASES it and the handbrake
	# disables it. It also fades as sideslip grows, so once you're actually sliding the drift
	# HOLDS (you control it with countersteer) instead of being snapped straight — but small
	# wobbles / weaves (low sideslip) stay fully damped and planted.
	# Assist stays FULLY on unless we're actually drifting → pure steering can't induce oversteer
	# (planted, real-car feel). During a drift it backs off (so the slide holds): faded by braking
	# and across the drift band (hold→max), then RE-ENGAGES past drift_max to catch a true spin.
	var release := 1.0
	if _drifting:
		release = clampf(1.0 - _input_brake / tuning.brake_drift_release, 0.0, 1.0)
		var ss := _sideslip_deg()
		var slide_fade: float
		if ss <= tuning.drift_max_deg:
			slide_fade = lerpf(1.0, 0.1, clampf((ss - tuning.drift_hold_deg) / maxf(tuning.drift_max_deg - tuning.drift_hold_deg, 1.0), 0.0, 1.0))
		else:
			slide_fade = clampf(0.1 + (ss - tuning.drift_max_deg) / 15.0, 0.0, 1.0)
		# At low speed the assist stays fully on so a slide can't persist into a crawl.
		slide_fade = lerpf(1.0, slide_fade, _drift_speed_gate())
		release = minf(release, slide_fade)
	if tuning.stability_assist <= 0.0 or _input_handbrake > 0.1 or release <= 0.01:
		return
	var fwd := -global_transform.basis.z
	var fwd_speed := linear_velocity.dot(fwd)
	if absf(fwd_speed) < 3.0:
		return
	var steer_angle := InputController.steer_angle_rad(_input_steer, linear_velocity.length(), tuning)
	var wheelbase: float = absf(_wheel_fl.position.z - _wheel_rl.position.z)
	var desired_yaw := fwd_speed * tan(steer_angle) / wheelbase
	var excess := angular_velocity.y - desired_yaw
	apply_torque(Vector3.UP * (-excess * tuning.stability_assist * release) * mass)

func _apply_upright_assist() -> void:
	# Right the chassis once it tilts past the threshold (arcade anti-rollover). Corrects
	# roll + pitch toward level while leaving yaw (steering/drift) untouched.
	if tuning.upright_strength <= 0.0:
		return
	var up := global_transform.basis.y
	var tilt := up.angle_to(Vector3.UP)
	var thresh := deg_to_rad(tuning.upright_threshold_deg)
	if tilt <= thresh:
		return
	var axis := up.cross(Vector3.UP)
	if axis.length() < 0.0001:
		return
	var yaw_rate := Vector3.UP * angular_velocity.dot(Vector3.UP)
	var tilt_rate := angular_velocity - yaw_rate  # roll + pitch rate only
	var torque := axis.normalized() * (tilt - thresh) * tuning.upright_strength - tilt_rate * tuning.upright_damping
	apply_torque(torque * mass)

func set_respawn(t: Transform3D) -> void:
	# Phase 13: the track moves the reset point to the last validated checkpoint.
	_spawn_transform = t

func _reset_to_spawn() -> void:
	# Snap to the current respawn pose (spawn, or last checkpoint) and kill all motion.
	global_transform = _spawn_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for w in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		w.reset_spin()

func _apply_drift_scrub() -> void:
	# Sliding sideways scrubs speed — the more sideways, the harder it drags. A clean, shallow
	# drift (near drift_hold_deg) costs almost nothing; an overcooked sideways slide bleeds speed
	# fast. The decel opposes horizontal velocity and scales with the slide angle past the clean
	# threshold, SQUARED — so good slides keep most of their speed and bad ones don't. This is
	# what makes a tidy drift fast and a sloppy one slow (Trackmania feel). Grounded only.
	var hv := linear_velocity
	hv.y = 0.0
	if hv.length() < 3.0:
		return
	if not (_wheel_fl._grounded or _wheel_fr._grounded or _wheel_rl._grounded or _wheel_rr._grounded):
		return
	var ss := _sideslip_deg()
	if ss <= tuning.drift_hold_deg:
		return  # below the clean-drift threshold (and all normal cornering) → no scrub
	var over := clampf((ss - tuning.drift_hold_deg) / (90.0 - tuning.drift_hold_deg), 0.0, 1.0)
	var decel := tuning.drift_scrub * over * over  # m/s²; squared → reward clean slides, punish big ones
	apply_central_force(-hv.normalized() * mass * decel)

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
	# Rotate the front wheel nodes about their local Y (pure-Y keeps the suspension ray
	# vertical). Grip-limited base angle uses FORWARD speed (so a sideways slide, which has
	# lower forward speed, frees up lock). When actually sliding, blend toward the full
	# mechanical lock so you can countersteer and HOLD a drift (controllable, Trackmania-style).
	var fwd_speed := absf(linear_velocity.dot(-global_transform.basis.z))
	var base_angle := InputController.steer_angle_rad(_input_steer, fwd_speed, tuning)
	var full_lock := _input_steer * deg_to_rad(tuning.steer_max_angle_lowspeed_deg)
	# Only blend toward full mechanical lock (countersteer authority) while actually drifting —
	# otherwise steering stays purely grip-limited so it can't unlock into oversteer on its own.
	var slide := 0.0
	if _drifting:
		slide = clampf((_sideslip_deg() - tuning.drift_countersteer_deg) / 25.0, 0.0, 1.0)
	var angle := lerpf(base_angle, full_lock, slide)
	_wheel_fl.rotation.y = angle
	_wheel_fr.rotation.y = angle

func _check_impact_hitstop(delta: float) -> void:
	# Phase 16: a hard crash (one-tick deceleration past IMPACT_G, while actually moving) briefly
	# slows time for a tactile "crunch", then snaps back. The restore timer ignores time_scale so
	# it fires in real time even while the world is near-frozen. Global time_scale = single-car OK.
	var speed := linear_velocity.length()
	var decel := (_prev_speed - speed) / maxf(delta, 0.0001)
	if not _hitstopping and _prev_speed > 8.0 and decel > IMPACT_G * 9.81:
		_hitstopping = true
		Engine.time_scale = HITSTOP_SCALE
		get_tree().create_timer(HITSTOP_TIME, true, false, true).timeout.connect(_end_hitstop)
	_prev_speed = speed

func _end_hitstop() -> void:
	Engine.time_scale = 1.0
	_hitstopping = false

func _update_drift_state() -> void:
	# Decide whether we're in an INTENTIONAL drift. Pure steering must never break the rear loose
	# at normal speeds — the grip-limited steering just caps how hard you can turn, so the car
	# stays planted like a real one. Only braking-WHILE-steering or the handbrake initiates a
	# slide; and only above grip_loss_speed does sheer speed let go on its own. Hysteresis: once
	# drifting we hold it (rear loose, assist faded, countersteer unlocked) until the slide decays
	# below drift_hold_deg with no input — so a drift sustains after you release the brake.
	var speed := linear_velocity.length()
	if speed < tuning.drift_floor_speed:
		_drifting = false
		return
	var intentional := _input_handbrake > 0.3 or (_input_brake > 0.2 and absf(_input_steer) > 0.2)
	if intentional or speed > tuning.grip_loss_speed:
		_drifting = true
	elif _drifting and _sideslip_deg() < tuning.drift_hold_deg:
		_drifting = false

func is_drifting() -> bool:
	return _drifting

# Horizontal angle (deg) between the car's heading and its velocity — how sideways it is.
func _sideslip_deg() -> float:
	var v := linear_velocity
	v.y = 0.0
	if v.length() < 2.0:
		return 0.0
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	return rad_to_deg(absf(fwd.normalized().signed_angle_to(v.normalized(), Vector3.UP)))

# 0 below drift_floor_speed (rear fully grips → no drift at a crawl), ramping to 1 at
# drift_min_speed (full drift available at corner speed). Shared by the rear-grip gate and the
# stability-assist low-speed hold so they engage/release together.
func _drift_speed_gate() -> float:
	var span := maxf(tuning.drift_min_speed - tuning.drift_floor_speed, 0.1)
	return clampf((linear_velocity.length() - tuning.drift_floor_speed) / span, 0.0, 1.0)

func _update_drivetrain(delta: float) -> void:
	# Engine ⇄ wheels are coupled through the gearbox: wheel speed sets engine rpm,
	# engine torque (geared up) drives the wheels. Order: read wheel speed → set rpm →
	# let the transmission (auto) shift on that rpm → recompute ratio → apply torque.
	var pairs := _driven_pairs()
	var ratio := _transmission.ratio()
	var wheel_rpm := _avg_driven_omega(pairs) * 60.0 / TAU
	_engine.set_rpm(wheel_rpm * ratio * tuning.final_drive, ratio != 0.0, _input_throttle, delta, _transmission.is_shifting())
	# Auto-shift on a ROAD-SPEED-derived rpm (ideal no-slip wheel speed), not the engine
	# rpm — otherwise launch wheelspin spikes the engine to redline and the box hunts.
	var road_speed := linear_velocity.dot(-global_transform.basis.z)
	var shift_rpm := absf(road_speed / tuning.wheel_radius * ratio * tuning.final_drive * 60.0 / TAU)
	_transmission.update(delta, shift_rpm)
	ratio = _transmission.ratio()

	var eng_torque := _engine.torque(_input_throttle, delta)
	if _transmission.is_shifting():
		eng_torque = 0.0  # clutch out / torque interrupted during the shift
	var axle_torque := eng_torque * ratio * tuning.final_drive * tuning.drivetrain_efficiency

	# Brake bias front/rear (kept total torque ~constant). Rear-biased so the front keeps
	# steering grip under braking. Braking WHILE STEERING boosts the rear brake so the back
	# locks and steps out → trail-braking initiates a drift; straight braking stays balanced.
	var brake_force: float = _input_brake * tuning.brake_torque_max
	var front_brake: float = brake_force * tuning.brake_bias_front * 2.0
	var rear_drift_boost := 1.0 + tuning.brake_drift_boost * absf(_input_steer)
	var rear_brake: float = brake_force * (1.0 - tuning.brake_bias_front) * 2.0 * rear_drift_boost
	var handbrake: float = _input_handbrake * tuning.handbrake_torque
	for w in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		w.drive_torque = 0.0
		w.wheel_inertia = tuning.wheel_inertia
	_wheel_fl.brake_torque = front_brake
	_wheel_fr.brake_torque = front_brake
	# Handbrake locks the REAR only → rear loses grip → the back swings out (drift).
	_wheel_rl.brake_torque = rear_brake + handbrake
	_wheel_rr.brake_torque = rear_brake + handbrake
	# Drift trigger: braking-WHILE-steering (or handbrake) sheds rear lateral grip so the back
	# breaks loose into a controllable slide — proportional to input, and zero when braking
	# straight (no steer) so straight-line braking stays planted. This is what actually makes
	# the car drift now that overall grip is high enough to resist a brake-only slide.
	var drift := clampf(_input_brake * absf(_input_steer) * 1.5 + _input_handbrake, 0.0, 1.0)
	# Sustain: while already sliding, keep the rear loose so the drift HOLDS — more under
	# throttle (power-oversteer keeps it out), so you maintain it on the gas + countersteer,
	# and lifting/straightening lets the rear hook back up (sideslip drops → grip returns).
	# The sideslip-driven SUSTAIN only applies once we're actually drifting (see _update_drift_state),
	# so incidental steering sideslip at speed never sheds rear grip — only an initiated drift does.
	var ss := _sideslip_deg()
	if _drifting:
		var slide := clampf((ss - tuning.drift_hold_deg) / 25.0, 0.0, 1.0)
		if ss > tuning.drift_max_deg:
			slide *= clampf(1.0 - (ss - tuning.drift_max_deg) / 20.0, 0.0, 1.0)  # regrip past the limit → recover
		drift = maxf(drift, slide * (0.45 + 0.45 * _input_throttle))
	# Speed gate: EVERY way of shedding rear grip (handbrake, trail-brake, AND the auto-sustain)
	# fades out below drift_min_speed and is fully gone below drift_floor_speed — so the rear
	# hooks back up at low speed and you simply can't drift/slide at a crawl (esp. on low-grip
	# grass). Real corner-speed drifts (above drift_min_speed) are unaffected.
	drift *= _drift_speed_gate()
	var rear_lat := lerpf(tuning.rear_grip_balance, tuning.drift_grip_min, drift)
	_wheel_rl.lat_grip_scale = rear_lat
	_wheel_rr.lat_grip_scale = rear_lat
	if pairs.is_empty():
		return
	# Engine + gearbox rotational inertia reflected to each driven wheel through the
	# gearing squared. In low gears this dwarfs the bare wheel inertia and is what keeps
	# a full-throttle launch from instantly lighting up the tires.
	var driven_count := pairs.size() * 2
	var gearing := ratio * tuning.final_drive
	var driven_inertia := tuning.wheel_inertia + tuning.engine_inertia * gearing * gearing / float(driven_count)
	var per_axle := axle_torque / float(pairs.size())  # equal split across driven axles
	for pair in pairs:
		var left: Wheel = pair[0]
		var right: Wheel = pair[1]
		left.wheel_inertia = driven_inertia
		right.wheel_inertia = driven_inertia
		var s := _differential.split(per_axle, left._wheel_angular_velocity, right._wheel_angular_velocity)
		left.drive_torque = s.x
		right.drive_torque = s.y

func _driven_pairs() -> Array:
	var pairs: Array = []
	if _wheel_fl.is_driven:
		pairs.append([_wheel_fl, _wheel_fr])
	if _wheel_rl.is_driven:
		pairs.append([_wheel_rl, _wheel_rr])
	return pairs

func _avg_driven_omega(pairs: Array) -> float:
	if pairs.is_empty():
		return 0.0
	var sum := 0.0
	for pair in pairs:
		sum += pair[0]._wheel_angular_velocity + pair[1]._wheel_angular_velocity
	return sum / float(pairs.size() * 2)

# Telemetry for testbenches / HUD (Phase 17) / cameras (Phase 11).
func engine_rpm() -> float:
	return _engine.rpm

func current_gear() -> int:
	return _transmission.gear

func redline() -> float:
	return tuning.redline_rpm

func steer_input() -> float:
	return _input_steer  # +1 = full left, used for camera yaw-lead

func wheels() -> Array:
	return [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]

func avg_suspension_compression() -> float:
	var sum := 0.0
	for w in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		sum += w._suspension_compression
	return sum * 0.25

func surface_roughness() -> float:
	var sum := 0.0
	var n := 0
	for w in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		if w._grounded:
			sum += SurfaceType.roughness(w._surface_type)
			n += 1
	return sum / float(n) if n > 0 else 0.0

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
