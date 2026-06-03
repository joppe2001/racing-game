extends Node3D

# Wallbang bench — the chassis BOX actually contacts geometry here, so this is where
# the physics_material friction/restitution COMBINE rules differ between GodotPhysics
# and Jolt. Car drives straight on full throttle into an angled wall and glances off;
# we record the per-tick trajectory + exit speed/heading. Deterministic (no Input).
#
#   AB_TAG=godot_a Godot --headless --path . res://_ab/ab_wallbang.tscn
#
# Writes res://_ab/<AB_TAG>.csv and prints a one-line WALLBANG_DONE summary.

const DUR := 9.0

var _car: Car
var _t: float = 0.0
var _tick: int = 0
var _rows: PackedStringArray = []
var _peak_kmh: float = 0.0
var _min_kmh_after_peak: float = 1e9
var _seen_peak: bool = false

var _friction: float = -1.0
var _wall_deg: float = 35.0

func _ready() -> void:
	_car = $Car as Car
	# Optional sweep overrides (leave unset for the baseline):
	#   AB_FRICTION=0.2  -> override the chassis physics-material friction
	#   AB_WALL_DEG=22   -> re-angle the wall (shallower = more glancing scrape)
	var fr := OS.get_environment("AB_FRICTION")
	if fr != "":
		_friction = fr.to_float()
		_car.physics_material_override.friction = _friction
	var wd := OS.get_environment("AB_WALL_DEG")
	if wd != "":
		_wall_deg = wd.to_float()
		($Wall as Node3D).rotation.y = deg_to_rad(_wall_deg)
	_rows.append("tick,time,px,py,pz,vx,vy,vz,wx,wy,wz,speed_kmh,yaw,sideslip,susp,inertiay,drift")
	await get_tree().physics_frame

func _physics_process(delta: float) -> void:
	if _car == null:
		return
	_car.set_inputs(1.0, 0.0, 0.0, 0.0)  # full throttle, straight

	var p := _car.global_position
	var v := _car.linear_velocity
	var w := _car.angular_velocity
	var kmh := v.length() * 3.6
	_rows.append("%d,%.6f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.6f,%.6f,%.6f,%.4f,%.6f,%.5f,%.6f,%.6f,%d" % [
		_tick, _t, p.x, p.y, p.z, v.x, v.y, v.z, w.x, w.y, w.z,
		kmh, _car.global_rotation.y, _car._sideslip_deg(),
		_car.avg_suspension_compression(), _car.inertia.y, 1 if _car.is_drifting() else 0,
	])

	# Track the impact: peak speed before the wall, then the lowest speed after (energy
	# scrubbed by the glancing contact — the friction-combine-sensitive number).
	if kmh > _peak_kmh:
		_peak_kmh = kmh
	if kmh > 50.0:
		_seen_peak = true
	if _seen_peak and kmh < _min_kmh_after_peak:
		_min_kmh_after_peak = kmh

	_t += delta
	_tick += 1
	if _t >= DUR:
		_finish()

func _finish() -> void:
	var tag := OS.get_environment("AB_TAG")
	if tag == "":
		tag = "ab_wallbang_untagged"
	var path := "res://_ab/out/%s.csv" % tag  # out/ has a .gdignore so Godot won't import CSVs as translations
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("ab_wallbang: could not open %s" % path)
		get_tree().quit(1)
		return
	f.store_string("\n".join(_rows))
	f.close()
	var final_kmh := _car.linear_velocity.length() * 3.6
	var final_yaw_deg := rad_to_deg(_car.global_rotation.y)
	print("WALLBANG_DONE tag=%s friction=%.3f wall_deg=%.1f ticks=%d peak_kmh=%.2f min_after_kmh=%.2f retain_pct=%.1f final_kmh=%.2f final_yaw_deg=%.2f final_x=%.3f" % [
		tag, (_friction if _friction >= 0.0 else _car.tuning.collision_friction), _wall_deg, _tick,
		_peak_kmh, _min_kmh_after_peak, 100.0 * _min_kmh_after_peak / maxf(_peak_kmh, 0.01),
		final_kmh, final_yaw_deg, _car.global_position.x])
	get_tree().quit()
