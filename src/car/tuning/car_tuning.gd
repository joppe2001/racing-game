class_name CarTuning extends Resource

# Forward axis convention: -Z is forward (Godot standard).
# com_offset.z negative → COM ahead of geometric center.

# Chassis (Phase 2)
@export var mass: float = 1300.0
@export var com_offset: Vector3 = Vector3(0.0, -0.5, -0.1)  # low COM → arcade, hard to roll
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

# Arcade upright assist (Phase 14). Past upright_threshold_deg of tilt, a corrective torque
# rights the chassis — so it resists rollover and lands flat off jumps. Normal cornering
# lean (below the threshold) is untouched. Set strength 0 for pure physics.
@export var upright_threshold_deg: float = 15.0
@export var upright_strength: float = 10.0
@export var upright_damping: float = 3.0

# Arcade stability assist (Phase 14): steers the car toward its own velocity + damps yaw
# wobble, so quick left-right transitions stay planted instead of building into a slide.
# Fades out past stability_fade_slip_deg of sideslip and under handbrake, so deliberate
# drifts still work. Set stability_align = 0 for pure physics (simulator feel).
@export var stability_align: float = 7.0
@export var stability_yaw_damp: float = 2.5
@export var stability_fade_slip_deg: float = 32.0

# Tires (Phase 5)
@export var tire_model: TireModel
@export var wheel_inertia: float = 1.2
@export var brake_torque_max: float = 1000.0
@export_range(0.1, 0.9) var brake_bias_front: float = 0.42  # <0.5 = rear-biased → braking keeps front grip (turns in, doesn't plow straight)
@export var handbrake_torque: float = 4000.0      # rear-only lock for drift initiation
@export var rear_grip_balance: float = 1.0        # 1.0 = neutral/stable; <1 oversteers (drift via handbrake instead)
@export_enum("Front", "Rear", "All") var drive_axle: int = 1

# Engine (Phase 9). Torque = throttle · peak_engine_torque_nm · curve(rpm/redline),
# where the curve's x is normalized rpm (0..1) and y is the torque fraction (0..1).
@export var engine_torque_curve: Curve
@export var peak_engine_torque_nm: float = 420.0
@export var idle_rpm: float = 900.0
@export var redline_rpm: float = 7500.0
@export var rev_limit_cut_time: float = 0.1  # fuel-cut duration on hitting redline (the "burble")
@export var engine_inertia: float = 0.2  # kg·m²; reflected to driven wheels through gearing² (resists wheelspin)

# Transmission (Phase 9). gear_ratios are the forward gears; gear 0 = neutral, -1 = reverse.
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.5, 2.3, 1.7, 1.3, 1.0, 0.8])
@export var reverse_ratio: float = 3.2
@export var final_drive: float = 3.7
@export var drivetrain_efficiency: float = 0.9
@export var shift_time: float = 0.15           # torque interrupted this long per shift
@export var automatic_transmission: bool = true
@export var auto_upshift_rpm_frac: float = 0.9    # of redline
@export var auto_downshift_rpm_frac: float = 0.3

# Differential (Phase 9). LSD biases torque toward the slower (gripping) wheel.
@export_enum("Open", "Locked", "LSD") var diff_type: int = 2
@export var lsd_bias: float = 0.6              # 0 → open behaviour, 1 → fully locked split
@export var lsd_torque_per_rad: float = 80.0   # N·m of bias per rad/s of wheel-speed difference

# Steering & input feel (Phase 8). Front lock eases off with speed to kill high-speed
# twitch; keyboard input is curved (desensitized center) then rate-smoothed; throttle
# and brake release faster than they apply.
@export var steer_max_angle_lowspeed_deg: float = 35.0
@export var steer_max_angle_highspeed_deg: float = 10.0  # gentle at speed (small input shouldn't wash out); drift/brake for tight turns
@export var steer_speed_full_ease: float = 40.0  # m/s at which lock reaches the highspeed value
@export var steer_curve_exponent: float = 1.6
@export var steer_smoothing_rate: float = 8.0    # units/s the smoothed steer chases its target
@export var throttle_ramp_up: float = 4.0
@export var throttle_ramp_down: float = 8.0

# Aerodynamics & rolling resistance (Phase 7). Air density ρ is a constant in car.gd.
@export var drag_area_cd: float = 0.8       # Cd·A (m²); F_drag = 0.5·ρ·CdA·|v|·v
@export var downforce_area_cl: float = 1.8  # Cl·A (m²); F_down = 0.5·ρ·ClA·v² — arcade-cheated for a planted high-speed feel
@export var rolling_resistance: float = 0.015  # Crr; F_rr = Crr·normal_load per wheel
