class_name CarTuning extends Resource

# Forward axis convention: -Z is forward (Godot standard).
# com_offset.z negative → COM ahead of geometric center.

# Chassis (Phase 2)
@export var mass: float = 1300.0
@export var com_offset: Vector3 = Vector3(0.0, -0.3, -0.1)
@export var inertia_tensor_scale: Vector3 = Vector3(1.0, 1.2, 0.8)
@export var chassis_size: Vector3 = Vector3(2.0, 1.2, 4.0)

# Suspension (Phase 3-4). Per-axle stiffness/damping; shared geometry.
@export var wheel_radius: float = 0.34
@export var rest_length: float = 0.5
@export var max_length: float = 0.7
@export var front_stiffness: float = 35000.0
@export var rear_stiffness: float = 42000.0
@export var front_damping: float = 4500.0
@export var rear_damping: float = 5400.0

# Anti-roll bars (Phase 4). Front stiffer → understeer bias.
@export var front_arb_stiffness: float = 8000.0
@export var rear_arb_stiffness: float = 5000.0
