class_name Car extends RigidBody3D

# Phase 2 stub: chassis only. Tire forces arrive in Phase 5+.
# Forward = -Z. All numerics flow from the assigned CarTuning resource.

@export var tuning: CarTuning

func _ready() -> void:
	assert(tuning != null, "Car: no CarTuning resource assigned")
	mass = tuning.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = tuning.com_offset
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = true
	inertia = _compute_box_inertia(tuning.chassis_size, tuning.mass) * tuning.inertia_tensor_scale

static func _compute_box_inertia(size: Vector3, m: float) -> Vector3:
	var sx2 := size.x * size.x
	var sy2 := size.y * size.y
	var sz2 := size.z * size.z
	return Vector3(
		m * (sy2 + sz2) / 12.0,
		m * (sx2 + sz2) / 12.0,
		m * (sx2 + sy2) / 12.0,
	)
