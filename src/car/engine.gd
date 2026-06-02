class_name CarEngine extends RefCounted

# Named CarEngine, not Engine — "Engine" is a built-in Godot singleton.
# Phase 9: RPM-driven engine torque. RPM follows the driven wheels through the current
# gearing (a locked-clutch model, clamped to idle..redline); in neutral it free-revs
# toward a throttle target. Torque = throttle · peak · curve(rpm/redline). Hitting the
# redline triggers a brief fuel cut (the "burble") via rev_limit_cut_time.

const FREE_REV_RATE := 6000.0      # rpm/s the engine chases its target while in neutral
const ENGAGE_RATE := 16000.0       # rpm/s rpm tracks the wheels when the clutch is in (fast, but smooths re-engage)
const SHIFT_SPINDOWN_RATE := 9000.0  # rpm/s the engine flares DOWN while the clutch is out mid-shift

var _tuning: CarTuning
var rpm: float = 0.0
var _cut_timer: float = 0.0  # >0 → fuel cut active

func _init(tuning: CarTuning) -> void:
	_tuning = tuning
	rpm = tuning.idle_rpm

# Update rpm from the drivetrain. While shifting the clutch is out so the engine flares down
# toward a free-rev value (felt/heard as the shift); engaged in gear it tracks wheel speed
# (smoothed, so re-engaging the new gear glides instead of snapping); neutral free-revs.
func set_rpm(wheel_derived_rpm: float, in_gear: bool, throttle: float, delta: float, shifting: bool) -> void:
	if shifting:
		var coast := _tuning.idle_rpm + clampf(throttle, 0.0, 1.0) * 1800.0
		rpm = move_toward(rpm, coast, SHIFT_SPINDOWN_RATE * delta)
	elif in_gear:
		var target := clampf(absf(wheel_derived_rpm), _tuning.idle_rpm, _tuning.redline_rpm)
		rpm = move_toward(rpm, target, ENGAGE_RATE * delta)
	else:
		var target := lerpf(_tuning.idle_rpm, _tuning.redline_rpm, clampf(throttle, 0.0, 1.0))
		rpm = move_toward(rpm, target, FREE_REV_RATE * delta)

# Engine output torque (N·m) this tick. Returns 0 during the redline fuel cut.
func torque(throttle: float, delta: float) -> float:
	if _cut_timer > 0.0:
		_cut_timer = maxf(0.0, _cut_timer - delta)
		return 0.0
	if rpm >= _tuning.redline_rpm:
		_cut_timer = _tuning.rev_limit_cut_time
		return 0.0
	return clampf(throttle, 0.0, 1.0) * _tuning.peak_engine_torque_nm * _torque_fraction()

func _torque_fraction() -> float:
	if _tuning.engine_torque_curve == null:
		return 1.0  # flat fallback if no curve is assigned
	return _tuning.engine_torque_curve.sample(rpm / _tuning.redline_rpm)
