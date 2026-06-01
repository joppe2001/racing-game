class_name Transmission extends RefCounted

# Phase 9: gearbox. gear 0 = neutral, -1 = reverse, 1..N = forward. Automatic mode
# upshifts near redline and downshifts when rpm falls; manual uses shift_up/shift_down.
# Every shift interrupts torque for shift_time (car.gd zeroes engine torque while shifting).

const NEUTRAL := 0
const REVERSE := -1

var _tuning: CarTuning
var gear: int = 1
var _shift_timer: float = 0.0

func _init(tuning: CarTuning) -> void:
	_tuning = tuning

func ratio() -> float:
	if gear == NEUTRAL:
		return 0.0
	if gear == REVERSE:
		return -_tuning.reverse_ratio
	return _tuning.gear_ratios[gear - 1]

func is_shifting() -> bool:
	return _shift_timer > 0.0

func update(delta: float, engine_rpm: float) -> void:
	if _shift_timer > 0.0:
		_shift_timer = maxf(0.0, _shift_timer - delta)
		return
	if _tuning.automatic_transmission:
		_auto_shift(engine_rpm)

func _auto_shift(engine_rpm: float) -> void:
	if gear < 1:
		return  # never auto-manage neutral/reverse
	var up := _tuning.redline_rpm * _tuning.auto_upshift_rpm_frac
	var down := _tuning.redline_rpm * _tuning.auto_downshift_rpm_frac
	if engine_rpm >= up and gear < _tuning.gear_ratios.size():
		_engage(gear + 1)
	elif engine_rpm <= down and gear > 1:
		_engage(gear - 1)

func shift_up() -> void:
	if is_shifting():
		return
	if gear < _tuning.gear_ratios.size():
		_engage(gear + 1)

func shift_down() -> void:
	if is_shifting():
		return
	if gear > REVERSE:
		_engage(gear - 1)

func _engage(new_gear: int) -> void:
	gear = new_gear
	_shift_timer = _tuning.shift_time
