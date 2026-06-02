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

# Arcade stability assist (Phase 14): nudges the actual yaw rate toward the rate the
# steering is asking for (bicycle model). This AIDS turn-in (kills understeer) and DAMPS
# over-rotation (slides / weave wobble) — without fighting the turn you commanded, which is
# the trap the old steer-toward-velocity version fell into. Off under handbrake so drift is
# unrestrained. Set stability_assist = 0 for pure physics (simulator feel).
@export var stability_assist: float = 5.0
@export var brake_drift_release: float = 0.7  # brake input at which the assist fully releases → braking initiates a drift
@export var drift_countersteer_deg: float = 8.0  # sideslip beyond which steering blends to full lock (countersteer to hold a drift)
@export var drift_hold_deg: float = 15.0  # sideslip beyond which the stability assist fades so the drift holds (below = planted)
@export var drift_max_deg: float = 55.0   # sideslip beyond which the assist re-engages + rear re-grips to CATCH a spin (no full donut)
@export var drift_floor_speed: float = 4.0  # m/s (~14 km/h): below this NO rear-grip shedding at all → can't drift/slide at a crawl
@export var drift_min_speed: float = 12.0  # m/s (~43 km/h): drift fully available at/above; ramps in from drift_floor_speed → settles low-speed slides (esp. grass)
@export var grip_loss_speed: float = 120.0  # m/s (~430 km/h): above this, sheer speed lets the rear go on its own (car gets loose). BELOW it, only braking-while-steering or the handbrake breaks grip — pure steering stays planted (grip-limited) like a real car. Lower it if you want high-speed cornering to get edgy sooner.
@export var drift_grip_min: float = 0.35  # rear lateral grip ×mult when fully braking+steering / handbraking → breaks the rear loose
@export var drift_scrub: float = 7.0  # m/s² of speed-scrub when fully sideways (90°). Scales with slide angle SQUARED past drift_hold_deg, so a shallow/clean drift keeps most speed and an overcooked sideways slide drags hard

# Tires (Phase 5)
@export var tire_model: TireModel
@export var wheel_inertia: float = 1.2
@export var brake_torque_max: float = 1000.0
@export_range(0.1, 0.9) var brake_bias_front: float = 0.42  # <0.5 = rear-biased → braking keeps front grip (turns in, doesn't plow straight)
@export var handbrake_torque: float = 4000.0      # rear-only lock for drift initiation
@export var brake_drift_boost: float = 1.8        # extra rear brake per unit steer while braking → trail-braking drifts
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
@export var shift_time: float = 0.3            # torque interrupted this long per shift (felt power cut + rpm flare)
@export var automatic_transmission: bool = true
@export var auto_upshift_rpm_frac: float = 0.9    # of redline
@export var auto_downshift_rpm_frac: float = 0.3

# Differential (Phase 9). LSD biases torque toward the slower (gripping) wheel.
@export_enum("Open", "Locked", "LSD") var diff_type: int = 2
@export var lsd_bias: float = 0.6              # 0 → open behaviour, 1 → fully locked split
@export var lsd_torque_per_rad: float = 80.0   # N·m of bias per rad/s of wheel-speed difference

# Steering & input feel. Steering is GRIP-LIMITED (InputController.steer_angle_rad): full
# steer = the tightest turn the tires can actually hold at the current speed, so the front
# never gets commanded past its grip peak and washed out. steer_max_angle_lowspeed_deg is
# the mechanical lock that caps it at low speed. Keyboard input is curved + rate-smoothed.
@export var steer_max_angle_lowspeed_deg: float = 35.0
@export var steer_curve_exponent: float = 1.6
@export var steer_smoothing_rate: float = 8.0    # units/s the smoothed steer chases its target
@export var throttle_ramp_up: float = 4.0
@export var throttle_ramp_down: float = 8.0

# Aerodynamics & rolling resistance (Phase 7). Air density ρ is a constant in car.gd.
@export var drag_area_cd: float = 0.8       # Cd·A (m²); F_drag = 0.5·ρ·CdA·|v|·v
@export var downforce_area_cl: float = 3.0  # Cl·A (m²); F_down = 0.5·ρ·ClA·v² — heavily arcade-cheated for sticky high-speed grip
@export var rolling_resistance: float = 0.015  # Crr; F_rr = Crr·normal_load per wheel
