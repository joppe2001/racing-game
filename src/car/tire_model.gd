class_name TireModel extends Resource

# Simplified Pacejka '94 Magic Formula:
#   F = D · sin( C · atan( B·x − E·(B·x − atan(B·x)) ) )  ×  normal_load
# where x is slip ratio (longitudinal) or slip angle in radians (lateral).
# B = stiffness, C = shape, D = peak force coefficient (peak_grip), E = curvature.

@export var peak_long_grip: float = 1.7
@export var peak_lat_grip: float = 1.5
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

func lateral_force(slip_angle: float, normal_load: float) -> float:
	if normal_load <= 0.0:
		return 0.0
	var bx := stiffness_lat * slip_angle
	var inner := bx - curvature * (bx - atan(bx))
	return normal_load * peak_lat_grip * sin(shape_lat * atan(inner))
