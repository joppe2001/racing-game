class_name CarTuning extends Resource

# Trackmania-style arcade physics tuning (Stadium car). Replaces the old Pacejka/drivetrain
# sim. Almost every magnitude is an ACCELERATION (m/s²) so it's mass-independent — the
# reverse-engineered TM "force" tables are really accelerations, and the force SHAPES (drive
# bands, grip falloff) live in TMGrip. These exports are the master scales + feel dials.
#
# Conventions: forward = -Z, +steer = left. Speeds in m/s internally (km/h = ×3.6), matching
# how TM stores velocity. Defaults are calibrated against known TM behavior (snappy launch,
# ~400 km/h natural top on flat, very high cornering grip that snaps into a drift past the cap).

# --- Chassis ---
@export var mass: float = 1000.0
@export var com_offset: Vector3 = Vector3(0.0, -0.4, 0.0)  # low COM → stable, resists rollover
@export var inertia_tensor_scale: Vector3 = Vector3(1.0, 1.6, 0.9)  # yaw inertia: higher = weightier, SMOOTHER rotation (damps grip twitch, drift settles & holds instead of darting); the stability assist is inertia-compensated so intentional turn-in stays responsive
@export var chassis_size: Vector3 = Vector3(2.0, 1.2, 4.0)
@export var gravity: float = 20.0  # m/s² — TM gravity is markedly stronger than 9.81 (heavy, snappy fall)
@export var collision_friction: float = 0.05  # low wall friction → the car slides/redirects along walls (TM wallbang) instead of catching. NOTE: under Jolt this saturates above ~0.4 (0.4==0.8) and ~0.1+ makes the chassis GRAB and over-rotate past the wall angle; ≤0.05 keeps the clean glance. (GodotPhysics behaved differently — see _ab/ A-B harness.)
@export var collision_bounce: float = 0.0

# --- Suspension (raycast spring + damper, per axle) ---
@export var wheel_radius: float = 0.34
@export var rest_length: float = 0.5
@export var max_length: float = 0.7
@export var front_stiffness: float = 48000.0
@export var rear_stiffness: float = 52000.0
@export var front_damping: float = 6200.0
@export var rear_damping: float = 6600.0

# --- Drive / brake (longitudinal). a(v) = drive_accel · TMGrip.drive_factor(v) · throttle ---
@export var drive_accel: float = 13.0    # m/s² at low speed, full throttle (master accel)
@export var drive_align_floor: float = 0.15  # drive force scales with how aligned the car is to its travel (cos of sideslip), floored here — a sideways car can't power forward / sustain a donut. 1.0 = no effect
@export var reverse_accel: float = 7.0
@export var brake_decel: float = 26.0    # m/s² under full brake
@export var drag_coef: float = 0.0002    # quadratic drag (1/m): low like TM (you coast far). Sets flat-out top ~500 km/h; slopes/momentum/boost push higher toward the cap
@export var rolling_resist: float = 0.4  # m/s² constant coast-down (small — TM bleeds little speed when coasting)
@export var max_speed: float = 277.0     # m/s hard surface cap (~1000 km/h road); reachable downhill / with boost / speedslides

# --- Lateral grip (the Trackmania signature) ---
# Per grounded wheel, lateral force is capped at lateral_grip · TMGrip.grip_factor(v) · surface
# · (mass/4). Below the cap the tire cancels sideways velocity (rails); above it the wheel slides.
@export var lateral_grip: float = 42.0   # m/s² lateral accel cap at low speed (≈4.3 g — TM grips HARD; grips medium corners cleanly at sub-200 km/h)
@export var grip_bite: float = 0.45      # 0..1 fraction of sideways velocity cancelled per tick (lower = smoother; 1.0 = dead-beat → buzzes)
@export var slide_scrub: float = 24.0    # m/s² base speed-scrub when sliding sideways past drift_hold_deg (sideslip², clean drift keeps speed). (Doubled to match the feel from before a duplicate-apply bug was fixed.)
@export var drift_yaw_scrub: float = 8.0 # m/s² of speed-scrub per rad/s of YAW while drifting (× drift amount). Rotating during a drift bleeds speed ∝ how fast you turn → a hard/long rotation (near-180°) nearly STOPS you. This is the "more angle = more scrub" feel
@export var drift_drive_cut: float = 0.2 # throttle drive ×mult at full "spin risk" (low-speed / over-angled drift) → kills powered donuts. A controlled high-speed drift keeps full power (see _spin_risk).
@export var drift_power_min_kmh: float = 100.0 # below this speed a drift counts as spin-risk (cut power + scrub); above it you keep full power for power-slides / speedslides
@export var drift_overcook_deg: float = 45.0   # sideslip beyond which a drift is "overcooked" → spin-risk (scrub + power-cut) even at speed

# --- Speedslide (TM): a controlled slide near the OPTIMAL angle, at speed, MAINTAINS/GAINS speed,
# so a slight drift carries more speed through a corner than slowing to grip it. ---
@export var speedslide_angle: float = 17.0     # optimal slide angle (deg sideslip) for max speed
@export var speedslide_falloff: float = 22.0   # how far off the optimal angle before the gain fades to 0
@export var speedslide_min_kmh: float = 120.0  # speedslide only helps above this speed
@export var speedslide_boost: float = 22.0     # m/s² forward boost at the optimal angle + high speed — overcomes the lateral-grip scrub at that angle so a clean slide nets positive (the speed gain). (Doubled to match the feel from before a duplicate-apply bug was fixed.)

# --- Boosters / speed pads (Trackmania turbo pads) ---
# A boost pad gives a temporary FORWARD kick that tapers to 0 over boost_duration (a punch that
# fades, not a step). Three TM tiers — Normal < Super < Ultra — differ only in strength; the pad
# stores its tier and the car maps it to one of these accelerations. The kick is applied along the
# car's horizontal TRAVEL (adds speed without yawing; from a near-stop it fires along the nose) and
# the existing surface speed cap (max_speed) still bounds it. Natural drag pulls speed back down
# after the pad, so a Normal pad nudges you, an Ultra pad slings you well past your flat-out top.
@export var boost_accel_normal: float = 40.0   # m/s² peak forward kick — Normal turbo pad
@export var boost_accel_super: float = 65.0    # Super turbo pad
@export var boost_accel_ultra: float = 95.0    # Ultra turbo pad
@export var boost_duration: float = 1.0        # s the kick lasts (tapers linearly from full → 0 over this)

# --- Drift trigger (Trackmania brake-slide + handbrake) ---
# Braking WHILE steering, or the handbrake, sheds REAR lateral grip so the back steps out and the
# car rotates INTO the corner (the visible TM drift). Ease off / straighten → rear re-grips → the
# drift cancels. A slide also SUSTAINS itself a little (sideslip-driven) so it holds on the gas.
@export var drift_grip_min: float = 0.35   # rear-cap ×mult at full brake-slide / handbrake (lower = looser, breaks the rear loose faster on a tap; too low → spins, held in check by drift_hold_target)
@export var drift_front_grip: float = 0.6  # FRONT-cap ×mult during a drift — sheds a bit so the slide isn't snapped straight, but grips enough to carve + speedslide. Rear sheds more (drift_grip_min) → oversteer
@export var drift_brake_gain: float = 1.2  # how hard brake×steer sheds rear grip (the brake-slide trigger)
@export var drift_sustain: float = 0.7     # once drifting, THROTTLE holds the rear loose (power-oversteer) by this much → you MAINTAIN the slide on the gas; lift/countersteer → it decays & re-grips
@export var drift_floor_speed: float = 12.0 # m/s (~43 km/h): below this the rear re-grips → a slide that scrubs down HOOKS UP and stops (kills low-speed donuts); no low-speed drifting (TM-like)
@export var drift_min_speed: float = 16.0  # m/s (~58 km/h): drift fully available at/above; ramps in from the floor
@export var drift_carve: float = 0.8       # rad/s the velocity rotates toward the nose during a drift — a gentle path-follow assist (the front-grip + rear-shed do the real cornering). Higher = carves tighter but re-grips a held slide sooner
@export var drift_engage_rate: float = 9.0 # 1/s the rear sheds grip when a brake-slide/handbrake fires — FAST so a brake-TAP kicks the rear loose immediately (snappy TM initiation), no need to hold the brake for seconds
@export var drift_release_rate: float = 4.0 # 1/s the rear re-grips when you stop committing — moderate so an UNcommitted tap recovers quickly (= a normal brake tap), while holding steer-into/throttle keeps the slide

# --- Yaw stability (turn-in aid + anti-spin; FADES during a drift so the slide holds) ---
# Desired-yaw tracker (bicycle model): nudges the actual yaw toward what the steering asks for —
# KILLS understeer on turn-in AND damps over-rotation/spin, without fighting the commanded turn.
# Fades across the drift band (hold→max) so a slide holds, then re-engages past drift_max_deg to
# catch a true spin. Do NOT replace with a steer-toward-velocity term — that fights turn-in.
@export var stability_assist: float = 5.0  # gain (inertia-scaled) of the yaw tracker
@export var drift_fade_floor: float = 0.22 # yaw assist strength during a committed drift — nearly RELEASED so the yaw can exceed the grip-limited clean-corner rate (the rear steps out → sideslip builds → a brake-TAP slides at speed, not only after braking down to a crawl). Re-engages HARD past drift_max_deg + the 90° limit catch a real spin; speed-gated so low-speed/donut keep full assist
@export var drift_hold_deg: float = 12.0   # sideslip beyond which the assist fades + the slide sustains (below = planted)
@export var drift_hold_target: float = 32.0 # the off-brake drift angle the slide SETTLES at — below it the hold is full (slide builds → snappy init), above it the hold tapers (rear re-grips → no spin). The natural angle a held drift parks at; deeper needs an active brake-slide
@export var drift_max_deg: float = 50.0    # sideslip beyond which the assist re-engages HARD to catch a spin

# --- Steering (front-wheel; GENEROUS at low/mid speed, gently tapered at high speed) ---
# TM does NOT mechanically grip-limit the steer angle — you keep authority and the GRIP CAP is what
# makes the front understeer/slide at speed instead. So the angle stays generous (nimble, rotates the
# car) and only tapers a bit at very high speed for stability. The grip cap + yaw stability stop the
# whip-out; they do the limiting, not the steering. Unlocks to full lock when countersteering a slide.
@export var steer_max_low_deg: float = 34.0      # max lock at low speed (nimble, tight turns)
@export var steer_max_high_deg: float = 17.0     # max lock at/above steer_taper_speed (still usable, just calmer)
@export var steer_taper_speed: float = 60.0      # m/s (~216 km/h) where steering reaches its high-speed min
@export var steer_countersteer_deg: float = 14.0 # sideslip beyond which steering unlocks toward full lock WHEN countersteering
@export var steer_rate: float = 1.8             # rad/s the actual steer angle chases the command — lower = smoother/calmer steering (TM-like, less twitchy, easier to hold a drift); higher = sharper/quicker

# --- Air control (no wheel contact) ---
@export var air_yaw_rate: float = 2.2    # rad/s yaw the player can command in the air
@export var air_yaw_accel: float = 5.0   # rad/s² toward that target yaw
@export var air_brake_damp: float = 5.0  # 1/s damping of pitch+roll spin while braking airborne (the "airbrake")

# --- Input feel ---
# KEYBOARD steering is digital (0/1) → faked analog by ramping. ASYMMETRIC like Trackmania: ramp INTO
# a turn slowly (progressive — feather by tapping, hold builds toward lock) but return to centre /
# countersteer FAST (straighten + catch slides without lag). Symmetric ramps make every correction lag
# → oscillation → the "hard to control on keyboard" feel. Analog sticks bypass this (own ramp).
@export var steer_smoothing_rate: float = 5.0   # units/s the keyboard steer ramps INTO a turn (lower = more progressive / feather-able)
@export var steer_return_rate: float = 15.0     # units/s the keyboard steer returns to centre / flips to countersteer (higher = snappier corrections)
@export var throttle_ramp_up: float = 6.0
@export var throttle_ramp_down: float = 9.0

# --- Engine feel (COSMETIC: drives the tachometer + engine audio only, not the physics) ---
@export var engine_top_kmh: float = 420.0
@export var gear_count: int = 5
@export var idle_rpm: float = 1000.0
@export var redline_rpm: float = 11000.0
