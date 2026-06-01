class_name TireModel extends Resource

# Simplified Pacejka '94 Magic Formula:
#   F = D · sin( C · atan( B·x − E·(B·x − atan(B·x)) ) )  ×  normal_load
# where x is slip ratio (longitudinal) or slip angle in radians (lateral).
# B = stiffness, C = shape, D = peak force coefficient (peak_grip), E = curvature.
# Phase 6 adds friction_scale() for combined-slip clipping (the friction ellipse).

@export var peak_long_grip: float = 1.7
@export var peak_lat_grip: float = 1.45  # planted/stable normal cornering; drift is a deliberate handbrake/throttle act
@export var stiffness_long: float = 10.0
@export var stiffness_lat: float = 8.0
@export var shape_long: float = 1.65
@export var shape_lat: float = 1.3
@export var curvature: float = -0.2

func longitudinal_force(slip_ratio: float, normal_load: float) -> float:
	if normal_load <= 0.0:
		return 0.0
	var bx := stiffness_long * slip_ratio
	var inner := bx - curvature * (bx - atan(bx))
	return normal_load * peak_long_grip * sin(shape_long * atan(inner))

func longitudinal_slope(slip_ratio: float, normal_load: float) -> float:
	# d(longitudinal_force)/d(slip_ratio), via finite difference. The wheel's
	# semi-implicit spin integrator needs this to damp the stiff near-zero-slip
	# region (where explicit Euler oscillates). Sign is preserved; the caller
	# clamps to ≥0 so the past-peak (genuine wheelspin) region stays plain explicit.
	if normal_load <= 0.0:
		return 0.0
	var eps := 0.001
	var f0 := longitudinal_force(slip_ratio, normal_load)
	var f1 := longitudinal_force(slip_ratio + eps, normal_load)
	return (f1 - f0) / eps

func lateral_force(slip_angle: float, normal_load: float) -> float:
	if normal_load <= 0.0:
		return 0.0
	var bx := stiffness_lat * slip_angle
	var inner := bx - curvature * (bx - atan(bx))
	return normal_load * peak_lat_grip * sin(shape_lat * atan(inner))

# Combined-slip limit. A tire can only output a force vector inside its friction
# ellipse: (Fx / Fx_max)² + (Fy / Fy_max)² ≤ 1. Longitudinal and lateral demand
# compete for the same grip, which is what makes power-on oversteer / drift emerge.
# Returns the factor (≤ 1.0) to scale both raw forces by so the combined vector
# lands on the ellipse. Degenerates to a friction circle when the peaks are equal.
func friction_scale(long_force: float, lat_force: float, normal_load: float) -> float:
	if normal_load <= 0.0:
		return 0.0
	var fx_max := peak_long_grip * normal_load
	var fy_max := peak_lat_grip * normal_load
	if fx_max <= 0.0 or fy_max <= 0.0:
		return 1.0
	var nx := long_force / fx_max
	var ny := lat_force / fy_max
	var demand := sqrt(nx * nx + ny * ny)
	if demand <= 1.0:
		return 1.0
	return 1.0 / demand
