extends Node3D

# A/B regression harness — deterministic scripted drive, per-tick CSV dump.
# Feeds a FIXED input sequence (no Input polling, no randomness) so the same scene
# produces the same trajectory every run on a given backend. Diff two CSVs to see
# how much the physics backend (GodotPhysics vs Jolt) changes the car.
#
#   AB_TAG=godot_a Godot --headless --path . res://_ab/ab_drive.tscn
#
# Writes res://_ab/<AB_TAG>.csv  (one row per physics tick).

const DUR := 15.0  # seconds; at 120 Hz => 1800 ticks

var _car: Car
var _t: float = 0.0
var _tick: int = 0
var _rows: PackedStringArray = []

func _ready() -> void:
	_car = $Car as Car
	_rows.append("tick,time,px,py,pz,vx,vy,vz,wx,wy,wz,speed_kmh,yaw,sideslip,susp,inertiay,drift")
	await get_tree().physics_frame  # let Car._ready() run + settle one tick

func _scripted_input(t: float) -> Array:
	# [throttle, brake, steer, handbrake] — phases chosen to exercise every force path:
	# drive taper, braking, steady cornering (inertia.y torque), brake-drift + hold
	# (velocity overwrites: carve/scrub), then coast (drag + stiction).
	if t < 4.0:
		return [1.0, 0.0, 0.0, 0.0]        # full-throttle accel
	elif t < 6.0:
		return [0.0, 1.0, 0.0, 0.0]        # full brake
	elif t < 10.0:
		return [1.0, 0.0, 0.6, 0.0]        # steady right-hand corner on power
	elif t < 11.0:
		return [0.0, 0.8, 0.8, 0.0]        # brake-slide initiation
	elif t < 13.0:
		return [0.9, 0.0, 0.8, 0.0]        # hold the drift on throttle
	else:
		return [0.0, 0.0, 0.0, 0.0]        # coast / settle

func _physics_process(delta: float) -> void:
	if _car == null:
		return
	var inp := _scripted_input(_t)
	_car.set_inputs(inp[0], inp[1], inp[2], inp[3])

	var p := _car.global_position
	var v := _car.linear_velocity
	var w := _car.angular_velocity
	var row := "%d,%.6f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.6f,%.6f,%.6f,%.4f,%.6f,%.5f,%.6f,%.6f,%d" % [
		_tick, _t,
		p.x, p.y, p.z,
		v.x, v.y, v.z,
		w.x, w.y, w.z,
		v.length() * 3.6,
		_car.global_rotation.y,
		_car._sideslip_deg(),
		_car.avg_suspension_compression(),
		_car.inertia.y,
		1 if _car.is_drifting() else 0,
	]
	_rows.append(row)

	_t += delta
	_tick += 1
	if _t >= DUR:
		_finish()

func _finish() -> void:
	var tag := OS.get_environment("AB_TAG")
	if tag == "":
		tag = "ab_drive_untagged"
	var path := "res://_ab/out/%s.csv" % tag  # out/ has a .gdignore so Godot won't import CSVs as translations
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("ab_drive: could not open %s" % path)
		get_tree().quit(1)
		return
	f.store_string("\n".join(_rows))
	f.close()
	print("AB_DRIVE_DONE tag=%s ticks=%d path=%s" % [tag, _tick, ProjectSettings.globalize_path(path)])
	get_tree().quit()
