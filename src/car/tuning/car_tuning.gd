class_name CarTuning extends Resource

# Forward axis convention: -Z is forward (Godot standard).
# com_offset.z negative → COM ahead of geometric center.

# Chassis (Phase 2)
@export var mass: float = 1300.0
@export var com_offset: Vector3 = Vector3(0.0, -0.3, -0.1)
@export var inertia_tensor_scale: Vector3 = Vector3(1.0, 1.2, 0.8)
@export var chassis_size: Vector3 = Vector3(2.0, 1.2, 4.0)

# Suspension (Phase 3-4)
@export var wheel_radius: float = 0.34
@export var rest_length: float = 0.5
@export var max_length: float = 0.7
@export var front_stiffness: float = 35000.0
@export var rear_stiffness: float = 42000.0
@export var front_damping: float = 4500.0
@export var rear_damping: float = 5400.0
@export var front_arb_stiffness: float = 8000.0
@export var rear_arb_stiffness: float = 5000.0

# Tires / drivetrain (Phase 5; engine curve and transmission arrive in Phase 9)
@export var tire_model: TireModel
@export var wheel_inertia: float = 1.2
@export var engine_torque_const: float = 2400.0
@export var brake_torque_max: float = 1000.0
@export_enum("Front", "Rear", "All") var drive_axle: int = 1

# Steering & input feel (Phase 8). Front lock eases off with speed to kill high-speed
# twitch; keyboard input is curved (desensitized center) then rate-smoothed; throttle
# and brake release faster than they apply.
@export var steer_max_angle_lowspeed_deg: float = 35.0
@export var steer_max_angle_highspeed_deg: float = 12.0
@export var steer_speed_full_ease: float = 40.0  # m/s at which lock reaches the highspeed value
@export var steer_curve_exponent: float = 1.6
@export var steer_smoothing_rate: float = 8.0    # units/s the smoothed steer chases its target
@export var throttle_ramp_up: float = 4.0
@export var throttle_ramp_down: float = 8.0

# Aerodynamics & rolling resistance (Phase 7). Air density ρ is a constant in car.gd.
@export var drag_area_cd: float = 0.8       # Cd·A (m²); F_drag = 0.5·ρ·CdA·|v|·v
@export var downforce_area_cl: float = 0.3  # Cl·A (m²); F_down = 0.5·ρ·ClA·v² (downward)
@export var rolling_resistance: float = 0.015  # Crr; F_rr = Crr·normal_load per wheel
