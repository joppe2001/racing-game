extends Node3D

# Straight-line diagnostic: full throttle, zero steer, flat floor (no road seams), 30s.
# Isolates two reported high-speed symptoms from track geometry + rendering:
#   1) "pulls right"   -> does px drift off 0 with steer=0? which sign? Jolt vs GodotPhysics?
#   2) "jitters every couple s" -> are there PERIODIC vy/wy spikes in the PHYSICS itself,
#      or is the per-tick physics perfectly smooth (=> the jitter is rendering/camera)?
#
#   AB_TAG=straight_jolt Godot --headless --path . res://_ab/straight.tscn

const DUR := 30.0

var _car: Car
var _t := 0.0
var _tick := 0
var _max_abs_px := 0.0
var _max_yaw_rate := 0.0
var _max_vy := 0.0
var _spikes: PackedStringArray = []
var _rows: PackedStringArray = []

func _ready() -> void:
	_car = $Car as Car
	# AB_ROAD=trimesh -> replace the smooth box floor with a straight ribbon built the SAME way
	# track_path.gd does (SurfaceTool strip, sample_step=2.5m, create_trimesh_shape + backface).
	# This isolates "is the road COLLISION causing physical jitter" from rendering.
	if OS.get_environment("AB_ROAD") == "trimesh":
		_build_trimesh_road()
	_rows.append("tick,time,px,pz,speed_kmh,yaw_deg,wy,vy,susp")
	await get_tree().physics_frame

func _build_trimesh_road() -> void:
	var floor_node := get_node_or_null("Floor")
	if floor_node:
		floor_node.free()  # immediate, so it's gone before the first physics tick
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := 20.0
	var z := 60.0
	var first := true
	var pl := Vector3.ZERO
	var pr := Vector3.ZERO
	while z > -8000.0:
		var l := Vector3(-half, 0.0, z)
		var r := Vector3(half, 0.0, z)
		if not first:
			st.add_vertex(pl); st.add_vertex(pr); st.add_vertex(l)
			st.add_vertex(pr); st.add_vertex(r); st.add_vertex(l)
		pl = l; pr = r; first = false
		z -= 2.5  # same sample_step as track_path
	var shape := st.commit().create_trimesh_shape()
	shape.backface_collision = true
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)

func _physics_process(delta: float) -> void:
	if _car == null:
		return
	_car.set_inputs(1.0, 0.0, 0.0, 0.0)  # full throttle, dead straight
	var p := _car.global_position
	var v := _car.linear_velocity
	var w := _car.angular_velocity
	var kmh := v.length() * 3.6
	_max_abs_px = maxf(_max_abs_px, absf(p.x))
	_max_yaw_rate = maxf(_max_yaw_rate, absf(w.y))
	_max_vy = maxf(_max_vy, absf(v.y))
	# Spike = vertical bounce or yaw twitch while at real speed (the "jitter").
	if kmh > 100.0 and (absf(v.y) > 0.25 or absf(w.y) > 0.12):
		_spikes.append("t=%.2fs kmh=%.0f vy=%.3f wy=%.3f px=%.3f" % [_t, kmh, v.y, w.y, p.x])
	_rows.append("%d,%.4f,%.5f,%.2f,%.2f,%.6f,%.6f,%.6f,%.6f" % [
		_tick, _t, p.x, p.z, kmh, rad_to_deg(_car.global_rotation.y), w.y, v.y,
		_car.avg_suspension_compression()])
	_t += delta
	_tick += 1
	if _t >= DUR:
		_finish()

func _finish() -> void:
	var tag := OS.get_environment("AB_TAG")
	if tag == "":
		tag = "straight_untagged"
	var f := FileAccess.open("res://_ab/out/%s.csv" % tag, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_rows))
		f.close()
	var p := _car.global_position
	print("STRAIGHT_DONE tag=%s ticks=%d final_px=%.4f max_abs_px=%.4f final_yaw_deg=%.4f max_yaw_rate=%.5f max_vy=%.4f spikes=%d" % [
		tag, _tick, p.x, _max_abs_px, rad_to_deg(_car.global_rotation.y), _max_yaw_rate, _max_vy, _spikes.size()])
	# Print first dozen spikes so periodicity ("every couple s") is visible in the gaps.
	for i in mini(_spikes.size(), 14):
		print("  SPIKE ", _spikes[i])
	get_tree().quit()
