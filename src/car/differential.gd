class_name Differential extends RefCounted

# Phase 9: splits one axle's drive torque between its two driven wheels.
#   Open  — 50/50 always; the unloaded/spinning wheel takes its half and spins free.
#   LSD   — transfers torque from the faster (slipping) wheel to the slower (gripping)
#           one, so the car stays planted on corner exit.
#   Locked— approximated as a maximally-biased LSD (a true equal-ω constraint needs a
#           coupled two-wheel solve; this transfers torque hard toward the slower wheel).

const OPEN := 0
const LOCKED := 1
const LSD := 2

var _tuning: CarTuning

func _init(tuning: CarTuning) -> void:
	_tuning = tuning

# Returns Vector2(left_torque, right_torque). omega_l/omega_r are wheel ω in rad/s.
func split(total: float, omega_l: float, omega_r: float) -> Vector2:
	match _tuning.diff_type:
		OPEN:
			return Vector2(total * 0.5, total * 0.5)
		LOCKED:
			return _lsd_split(total, omega_l, omega_r, 1.0)
		_:
			return _lsd_split(total, omega_l, omega_r, _tuning.lsd_bias)

func _lsd_split(total: float, omega_l: float, omega_r: float, bias: float) -> Vector2:
	# d > 0 → left spinning faster → move torque toward the right (slower) wheel.
	var d := omega_l - omega_r
	var cap := absf(total) * 0.5 * bias  # bias 0 → 50/50, bias 1 → fully one-sided
	var transfer := clampf(d * _tuning.lsd_torque_per_rad, -cap, cap)
	return Vector2(total * 0.5 - transfer, total * 0.5 + transfer)
