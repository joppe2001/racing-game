class_name CarTuning extends Resource

# Forward axis convention: -Z is forward (Godot standard).
# com_offset.z negative → COM ahead of geometric center.

@export var mass: float = 1300.0
@export var com_offset: Vector3 = Vector3(0.0, -0.3, -0.1)
@export var inertia_tensor_scale: Vector3 = Vector3(1.0, 1.2, 0.8)
@export var chassis_size: Vector3 = Vector3(2.0, 1.2, 4.0)
