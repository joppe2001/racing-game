extends Camera3D

# Phase 11: Trackmania-style "Cam 1" chase camera. Follows the car's MOMENTUM (velocity-biased
# heading, yaw only — stays upright), with the signature speed feel: a spring-lagged follow whose
# distance + FOV PUNCH OUT when you accelerate and DIVE IN when you brake (the "surge"), widening
# FOV with speed. Velocity feed-forward cancels the follow lag so the baseline distance stays
# precise. Leads the look point into turns; noise shake from bumps (+ a little cornering G). Set
# the target via set_target() (the manager).

@export var follow_distance: float = 5.5
@export var min_behind: float = 3.0        # hard floor: the cam is never allowed closer/in-front than this many metres behind the car (guards the feed-forward under hard braking)
@export var follow_height: float = 2.3     # initial/fallback height; in motion the height is derived from distance (see height_tangent)
@export var look_height: float = 1.0
@export var height_tangent: float = 0.24   # cam vertical drop per metre of horizontal distance → a ~CONSTANT look-down angle (~13°). Height tracks distance, so the brake dive-in just gets CLOSER instead of tilting the cam down.
@export var brake_tilt: float = 0.25       # metres the look point drops at hard braking → a SLIGHT downward tilt on top of getting closer
@export var position_smooth: float = 7.0   # rate /s for the chase position (lower = more spring/lag → weightier, TM-like)
@export var look_smooth: float = 8.0       # eases the look point (≥ position_smooth so we don't see the car's back)
@export var yaw_lead: float = 1.5          # metres the look point leads the steering (kept modest so the car stays centred)
@export var lead_smooth: float = 3.0       # rate /s the steer-lead eases in (low = the cam swings into turns smoothly, not instantly)
@export var base_fov: float = 80.0
@export var max_fov: float = 98.0
@export var speed_for_max_fov: float = 75.0  # m/s (~ top speed)
# TM "surge": the cam pulls BACK the faster you go and harder while accelerating, then dives IN
# under braking. This dolly + the FOV punch are most of the sense of speed.
@export var speed_pullback: float = 2.0    # extra metres of follow distance at top speed (steady)
@export var accel_pullback: float = 0.45   # extra metres of follow distance per m/s² of forward accel
@export var max_pullback: float = 3.5      # cap on accel-driven pull-back (m)
@export var max_pull_in: float = 1.5       # cap on how far braking pulls the cam in (m)
@export var accel_fov: float = 0.5         # degrees of FOV punch per m/s² of forward accel
@export var accel_smooth: float = 4.0      # rate /s the measured forward accel is smoothed
@export var heading_smooth: float = 5.0    # rate /s the cam heading chases the car's nose. The cam hovers behind this SMOOTHED ("average") facing, so in a drift/sharp turn it lags the yaw and the car stays centred & visible instead of the cam swinging off it.
@export var shake_frequency: float = 18.0
@export var shake_max: float = 0.08
@export var corner_shake: float = 0.35  # fraction of shake_max that steady cornering G adds (low = calm cam in corners; bumps still shake it)

var _target: Node3D
var _base_pos: Vector3
var _look_point: Vector3
var _prev_fwd_speed: float = 0.0
var _accel: float = 0.0   # smoothed forward acceleration (m/s²), drives the dolly + FOV punch
var _lead_steer: float = 0.0   # smoothed steer for the look-lead, so the cam eases into turns
var _heading: Vector3 = Vector3.FORWARD   # smoothed car facing the cam hovers behind
var _noise_x: FastNoiseLite
var _noise_y: FastNoiseLite
var _time: float = 0.0
var _initialized: bool = false

func set_target(t: Node3D) -> void:
	_target = t
	_initialized = false

func _ready() -> void:
	_noise_x = FastNoiseLite.new()
	_noise_y = FastNoiseLite.new()
	_noise_y.seed = 9001

func _process(delta: float) -> void:
	if _target == null:
		return
	_time += delta

	# Forward acceleration (smoothed): drives the TM-style surge — cam pulls BACK under power and
	# dives IN under braking. This + the speed pull-back/FOV punch is most of the sense of speed.
	var fwd_speed := _forward_speed()
	if not _initialized:
		_prev_fwd_speed = fwd_speed
	_accel = lerpf(_accel, (fwd_speed - _prev_fwd_speed) / maxf(delta, 0.0001), 1.0 - exp(-accel_smooth * delta))
	_prev_fwd_speed = fwd_speed
	var speed_frac := clampf(_speed() / speed_for_max_fov, 0.0, 1.0)

	# Heading = the car's nose, flattened and SMOOTHED toward (the "average" facing). The cam
	# hovers behind THIS, so the car stays centred and visible: in a drift / sharp turn the
	# heading LAGS the instantaneous yaw, so the car rotates/slides within the frame instead of
	# the cam swinging off behind the velocity vector.
	var nose := -_target.global_transform.basis.z
	nose.y = 0.0
	nose = nose.normalized() if nose.length() > 0.01 else _heading
	if not _initialized:
		_heading = nose
	if _heading.dot(nose) < -0.999:
		nose = _heading.rotated(Vector3.UP, 0.01)  # nudge off the antipode so lerp+normalize is stable
	_heading = _heading.lerp(nose, 1.0 - exp(-heading_smooth * delta)).normalized()
	var fwd := _heading
	var car_pos := _target.global_position
	# Pull the cam back with speed (steady) and harder while accelerating; dive in under braking.
	var dist := follow_distance + speed_pullback * speed_frac + clampf(_accel * accel_pullback, -max_pull_in, max_pullback)
	# Feed-forward ALONG the heading (not raw velocity) to cancel the follow lag while keeping the
	# cam directly behind the car — so distance stays precise but the car never slides off to the
	# side of the frame during a drift (where velocity points well away from the heading).
	var vel_ff := fwd * (fwd_speed / position_smooth)
	var desired := car_pos - fwd * dist + Vector3.UP * follow_height + vel_ff  # height refined from distance after the clamp

	if not _initialized:
		_base_pos = desired
		_look_point = car_pos + Vector3.UP * look_height
		_initialized = true
	else:
		_base_pos = _base_pos.lerp(desired, 1.0 - exp(-position_smooth * delta))

	# Never let the cam swing in FRONT of the car. The velocity feed-forward sizes its forward
	# push by the current speed; under hard braking that push briefly out-runs the follow lag and
	# the smoothed position can cross ahead of the car. Clamp it to stay at least min_behind back.
	var fwd_comp := (_base_pos - car_pos).dot(fwd)   # > 0 means the cam is in front of the car
	if fwd_comp > -min_behind:
		_base_pos -= fwd * (fwd_comp + min_behind)

	# Height tracks horizontal distance → the look-down angle stays ~constant, so the brake dive-in
	# just brings the cam CLOSER instead of tilting it down. (A slight brake tilt is added below.)
	var horiz_off := _base_pos - car_pos
	horiz_off.y = 0.0
	_base_pos.y = car_pos.y + look_height + horiz_off.length() * height_tangent

	# Look point leads into the turn (toward the steered direction), scaled by speed sign.
	var horiz_right := fwd.cross(Vector3.UP).normalized()  # car's right on the ground plane
	# steer_input: +1 = left, so leading left means moving the point along -right. The steer is
	# eased (lead_smooth) so the cam swings into a turn gradually instead of snapping with input.
	_lead_steer = lerpf(_lead_steer, _steer(), 1.0 - exp(-lead_smooth * delta))
	var lead := -horiz_right * (_lead_steer * yaw_lead * signf(fwd_speed))
	# Slight downward tilt under braking (mostly we just get closer): drop the look point a touch.
	var brake_amt := clampf(-_accel / 20.0, 0.0, 1.0)
	# Feed-forward the look point by the car's horizontal velocity too, so it sits ON the car at any
	# speed (no lag) → stable framing and a steady look-down angle instead of speed-driven pitch swings.
	var look_ff: Vector3 = _target.linear_velocity
	look_ff.y = 0.0
	look_ff /= look_smooth
	var look_target := car_pos + Vector3.UP * (look_height - brake_tilt * brake_amt) + lead + look_ff
	_look_point = _look_point.lerp(look_target, 1.0 - exp(-look_smooth * delta))

	# Shake offset (world space): subtle in normal driving, grows with cornering G + bumps.
	var shake_amp := lerpf(0.0, shake_max, clampf(_lateral_g() / 3.0, 0.0, 1.0)) * corner_shake + _roughness() * 0.05
	var nx := _noise_x.get_noise_1d(_time * shake_frequency)
	var ny := _noise_y.get_noise_1d(_time * shake_frequency)
	var shake := (horiz_right * nx + Vector3.UP * ny) * shake_amp

	global_position = _base_pos + shake
	look_at(_look_point, Vector3.UP)
	# FOV widens with speed and PUNCHES wider under acceleration (speed rush), narrows on braking.
	fov = base_fov + (max_fov - base_fov) * speed_frac + clampf(_accel * accel_fov, -4.0, 7.0)

func _speed() -> float:
	return _target.linear_velocity.length() if _target is RigidBody3D else 0.0

func _forward_speed() -> float:
	if _target is RigidBody3D:
		return _target.linear_velocity.dot(-_target.global_transform.basis.z)
	return 0.0

func _lateral_g() -> float:
	if _target is RigidBody3D:
		return absf(_target.linear_velocity.length() * _target.angular_velocity.y) / 9.81
	return 0.0

func _steer() -> float:
	return _target.steer_input() if _target.has_method("steer_input") else 0.0

func _roughness() -> float:
	return _target.surface_roughness() if _target.has_method("surface_roughness") else 0.0
