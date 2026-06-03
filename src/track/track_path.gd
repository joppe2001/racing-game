@tool
extends Path3D

# Editable track. Draw / drag the curve points (and their handles) in the editor and this builds
# a SMOOTH road ribbon along it — with collision, lane markings and corner kerbs — live (@tool).
# Treated as a CLOSED loop (last sample connects back to the first). Generated geometry lives
# under a "_Generated" child that is rebuilt from scratch and never saved into the scene, so the
# curve is the single source of truth.
#
# How to author: select this node, use the Path3D curve tools in the viewport to move points and
# drag their handles. The road updates as you edit. Keep the loop roughly closed (last point near
# the first). road_width / sample_step / kerb settings are exported below.

@export var road_width: float = 12.0
@export var sample_step: float = 2.5             # m between road samples (smaller = smoother + heavier)
@export var kerb_min_turn_deg: float = 0.8       # per-sample heading change above which kerbs appear
@export var asphalt_color: Color = Color(0.16, 0.17, 0.19)
@export var car_path: NodePath                   # the car to spawn on the line + give respawns to
@export var checkpoint_count: int = 4
@export var build_gameplay: bool = true          # off in the editor scene (no car/laps while editing)
@export var use_saved_curve: bool = true         # at runtime, load the in-game editor's saved track if present
@export_tool_button("Rebuild now") var _rebuild_btn := Callable(self, "_rebuild_all")

const SAVE_PATH := "user://track_curve.res"
const RAMP_PATH := "user://track_ramps.json"
const RAMP_SCRIPT := preload("res://src/track/ramp.gd")
const BOOST_PATH := "user://track_boosts.json"
const BOOST_SCRIPT := preload("res://src/track/boost_pad.gd")

var _gen: Node3D
var _sig := ""
var _samples: Array = []
var _ramps_root: Node3D
var _ramp_pos: Array = []   # Array[Vector3], ramp positions on the road (XZ)
var _boosts_root: Node3D
var _boost_data: Array = [] # Array[{pos: Vector3, level: int}], turbo pads on the road
# gameplay (runtime only)
var _lap: LapTimer
var _car: Node
var _checkpoints: Array = []
var _respawns: Array = []
var _asphalt: StandardMaterial3D
var _line_mat: StandardMaterial3D
var _kerb_red: StandardMaterial3D
var _kerb_white: StandardMaterial3D
var _edge_mesh: BoxMesh
var _dash_mesh: BoxMesh
var _kerb_mesh: BoxMesh

func _ready() -> void:
	if not Engine.is_editor_hint() and use_saved_curve and ResourceLoader.exists(SAVE_PATH):
		var saved := ResourceLoader.load(SAVE_PATH)
		if saved is Curve3D:
			curve = saved
	if curve == null or curve.point_count < 3:
		_make_default_curve()
	_rebuild_all()
	_load_ramps()
	_spawn_ramps()
	_load_boosts()
	_spawn_boosts()
	if not Engine.is_editor_hint() and build_gameplay:
		_setup_gameplay()

# --- ramps (jumps) ------------------------------------------------------------
func _load_ramps() -> void:
	_ramp_pos.clear()
	if not FileAccess.file_exists(RAMP_PATH):
		return
	var f := FileAccess.open(RAMP_PATH, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	if data is Array:
		for e in data:
			if e is Array and e.size() >= 2:
				_ramp_pos.append(Vector3(float(e[0]), 0.0, float(e[1])))

func _spawn_ramps() -> void:
	if _ramps_root != null and is_instance_valid(_ramps_root):
		_ramps_root.free()
	_ramps_root = Node3D.new()
	_ramps_root.name = "Ramps"
	add_child(_ramps_root)
	for p in _ramp_pos:
		var r := StaticBody3D.new()
		r.set_script(RAMP_SCRIPT)
		_ramps_root.add_child(r)
		r.global_transform = _oriented(_tangent_at(p), p)
		r.call("build")

func _tangent_at(pos: Vector3) -> Vector3:
	var best := Vector3.FORWARD
	var bd := INF
	for s in _samples:
		var d: float = (s.pos as Vector3).distance_squared_to(pos)
		if d < bd:
			bd = d
			best = s.tan
	return best

func add_ramp(pos: Vector3) -> void:
	_ramp_pos.append(Vector3(pos.x, 0.0, pos.z))
	_spawn_ramps()

func remove_ramp_near(pos: Vector3, radius: float = 12.0) -> void:
	var bi := -1
	var bd := radius * radius
	for i in _ramp_pos.size():
		var d := Vector2(_ramp_pos[i].x - pos.x, _ramp_pos[i].z - pos.z).length_squared()
		if d < bd:
			bd = d
			bi = i
	if bi >= 0:
		_ramp_pos.remove_at(bi)
		_spawn_ramps()

func save_ramps() -> void:
	var arr := []
	for p in _ramp_pos:
		arr.append([p.x, p.z])
	var f := FileAccess.open(RAMP_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(arr))

# --- boost pads (turbo / speed pads) ------------------------------------------
func _load_boosts() -> void:
	_boost_data.clear()
	if not FileAccess.file_exists(BOOST_PATH):
		return
	var f := FileAccess.open(BOOST_PATH, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	if data is Array:
		for e in data:
			if e is Array and e.size() >= 3:
				_boost_data.append({"pos": Vector3(float(e[0]), 0.0, float(e[1])), "level": int(e[2])})

func _spawn_boosts() -> void:
	if _boosts_root != null and is_instance_valid(_boosts_root):
		_boosts_root.free()
	_boosts_root = Node3D.new()
	_boosts_root.name = "Boosts"
	add_child(_boosts_root)
	for e in _boost_data:
		var pad := Area3D.new()
		pad.set_script(BOOST_SCRIPT)
		pad.set("level", int(e.level))   # set BEFORE add_child so _ready builds the right colour
		_boosts_root.add_child(pad)
		var pos: Vector3 = e.pos
		pad.global_transform = _oriented(_tangent_at(pos), pos + Vector3.UP * 0.02)

func add_boost(pos: Vector3, level: int) -> void:
	_boost_data.append({"pos": Vector3(pos.x, 0.0, pos.z), "level": int(level)})
	_spawn_boosts()

func remove_boost_near(pos: Vector3, radius: float = 12.0) -> void:
	var bi := -1
	var bd := radius * radius
	for i in _boost_data.size():
		var p: Vector3 = _boost_data[i].pos
		var d := Vector2(p.x - pos.x, p.z - pos.z).length_squared()
		if d < bd:
			bd = d
			bi = i
	if bi >= 0:
		_boost_data.remove_at(bi)
		_spawn_boosts()

func save_boosts() -> void:
	var arr := []
	for e in _boost_data:
		arr.append([e.pos.x, e.pos.z, e.level])
	var f := FileAccess.open(BOOST_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(arr))

func save_curve() -> void:
	if curve != null:
		ResourceSaver.save(curve, SAVE_PATH)

func rebuild() -> void:   # public: the editor calls this after changing points
	_rebuild_all()

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	var s := _signature()
	if s != _sig:
		_sig = s
		_rebuild_all()

func _physics_process(delta: float) -> void:
	if _lap != null:
		_lap.update(delta)

func _unhandled_input(event: InputEvent) -> void:
	# While driving, Esc jumps to the track editor.
	if not Engine.is_editor_hint() and build_gameplay and event.is_action_pressed("ui_cancel"):
		get_tree().change_scene_to_file("res://scenes/tracks/track_editor.tscn")

func lap_timer() -> LapTimer:
	return _lap

# --- build --------------------------------------------------------------------
func _rebuild_all() -> void:
	if curve == null or curve.point_count < 2:
		return
	_ensure_resources()
	if _gen != null and is_instance_valid(_gen):
		_gen.free()
	_gen = Node3D.new()
	_gen.name = "_Generated"
	add_child(_gen)        # no owner set → not saved with the scene
	_samples = _sample()
	if _samples.size() < 3:
		return
	_build_road(_samples)
	_build_markings(_samples)
	_build_kerbs(_samples)

# [{pos, tan}] along a CLOSED Catmull-Rom spline through the curve's POINT POSITIONS (handles are
# ignored — so the track is defined purely by where the points are, which makes click-editing
# trivial and guarantees a closed loop with no gap).
func _sample() -> Array:
	var out: Array = []
	if curve == null or curve.point_count < 3:
		return out
	var n := curve.point_count
	var P: Array = []
	for i in n:
		P.append(curve.get_point_position(i))
	var positions: Array = []
	for i in n:
		var p0: Vector3 = P[(i - 1 + n) % n]
		var p1: Vector3 = P[i]
		var p2: Vector3 = P[(i + 1) % n]
		var p3: Vector3 = P[(i + 2) % n]
		var steps := maxi(1, int(ceil(p1.distance_to(p2) / sample_step)))
		for s in steps:
			positions.append(_catmull(p0, p1, p2, p3, float(s) / float(steps)))
	var m := positions.size()
	for j in m:
		var a: Vector3 = positions[j]
		var b: Vector3 = positions[(j + 1) % m]
		var t := b - a
		t.y = 0.0
		t = t.normalized() if t.length() > 0.001 else Vector3.FORWARD
		out.append({"pos": a, "tan": t})
	return out

func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

func _build_road(s: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := road_width * 0.5
	var n := s.size()
	for i in n:
		var a: Dictionary = s[i]
		var b: Dictionary = s[(i + 1) % n]
		var ra: Vector3 = (a.tan as Vector3).cross(Vector3.UP).normalized() * hw
		var rb: Vector3 = (b.tan as Vector3).cross(Vector3.UP).normalized() * hw
		var al: Vector3 = a.pos - ra
		var ar: Vector3 = a.pos + ra
		var bl: Vector3 = b.pos - rb
		var br: Vector3 = b.pos + rb
		_tri(st, al, ar, br)
		_tri(st, al, br, bl)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _asphalt
	_gen.add_child(mi)
	var body := StaticBody3D.new()
	body.set_meta(SurfaceType.META_KEY, SurfaceType.Type.ASPHALT)
	var col := CollisionShape3D.new()
	var shape := mesh.create_trimesh_shape()
	if shape != null:
		shape.backface_collision = true   # the ribbon is a thin one-sided surface; without this the
		# wheel raycasts from above pass straight through it (you'd fall onto the grass below)
	col.shape = shape
	body.add_child(col)
	_gen.add_child(body)

func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for v in [a, b, c]:
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(v.x, v.z) * 0.08)
		st.add_vertex(v)

func _build_markings(s: Array) -> void:
	var n := s.size()
	var inset := road_width * 0.5 - 0.5
	var edge_x: Array[Transform3D] = []
	var dash_x: Array[Transform3D] = []
	for i in n:
		var p: Vector3 = s[i].pos
		var t: Vector3 = s[i].tan
		var r: Vector3 = t.cross(Vector3.UP).normalized()
		var lift := Vector3.UP * 0.02
		edge_x.append(_oriented(t, p + r * inset + lift))
		edge_x.append(_oriented(t, p - r * inset + lift))
		if i % 4 < 2:
			dash_x.append(_oriented(t, p + lift))
	_multimesh(_edge_mesh, _line_mat, edge_x)
	_multimesh(_dash_mesh, _line_mat, dash_x)

func _build_kerbs(s: Array) -> void:
	var n := s.size()
	var edge := road_width * 0.5 + 0.35
	var lift := Vector3.UP * 0.06
	var red_x: Array[Transform3D] = []
	var white_x: Array[Transform3D] = []
	var counter := 0
	for i in n:
		var t0: Vector3 = s[i].tan
		var t1: Vector3 = s[(i + 1) % n].tan
		if rad_to_deg(t0.angle_to(t1)) < kerb_min_turn_deg:
			continue
		var p: Vector3 = s[i].pos
		var r: Vector3 = t0.cross(Vector3.UP).normalized()
		var arr: Array = red_x if (counter % 2 == 0) else white_x
		arr.append(_oriented(t0, p + r * edge + lift))
		arr.append(_oriented(t0, p - r * edge + lift))
		counter += 1
	_multimesh(_kerb_mesh, _kerb_red, red_x)
	_multimesh(_kerb_mesh, _kerb_white, white_x)

func _multimesh(mesh: Mesh, mat: Material, xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	_gen.add_child(mmi)

func _oriented(forward: Vector3, origin: Vector3) -> Transform3D:
	var f := forward
	f.y = 0.0
	f = f.normalized() if f.length() > 0.001 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(f, Vector3.UP), origin)

# --- gameplay (runtime only) --------------------------------------------------
func _setup_gameplay() -> void:
	if _samples.size() < 4:
		return
	_build_gates()
	_lap = LapTimer.new(_checkpoints.size())
	_lap.lap_completed.connect(_on_lap_completed)
	_lap.lap_invalidated.connect(func() -> void: print("[lap] invalidated — checkpoint missed"))
	_car = get_node_or_null(car_path)
	if _car != null and _car.has_method("set_respawn") and not _respawns.is_empty():
		_car.set_respawn(_respawns[0])
		if _car is Node3D:
			(_car as Node3D).global_transform = _respawns[0]   # drop the car onto the start line

func _build_gates() -> void:
	var n := _samples.size()
	var sf := StartFinish.new()
	_place_gate(sf, 0, Color(0.95, 0.95, 0.95))
	sf.crossed.connect(_on_cross)
	_respawns.append(_respawn_at(0))
	for c in checkpoint_count:
		var idx := int(round(float(c + 1) * float(n) / float(checkpoint_count + 1)))
		idx = clampi(idx, 1, n - 1)
		var cp := Checkpoint.new()
		cp.index = c
		_place_gate(cp, idx, Color(0.2, 0.7, 1.0))
		cp.passed.connect(_on_checkpoint)
		_checkpoints.append(cp)
		_respawns.append(_respawn_at(idx))

func _place_gate(area: Area3D, idx: int, color: Color) -> void:
	var pos: Vector3 = _samples[idx].pos
	var tan: Vector3 = _samples[idx].tan
	add_child(area)
	area.global_transform = _oriented(tan, pos + Vector3.UP * 2.0)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(road_width, 4.0, 1.5)
	col.shape = box
	area.add_child(col)
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.3, 5.0, 0.3)
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.82, 0.83, 0.86)
	for sx in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		post.mesh = post_mesh
		post.material_override = post_mat
		post.position = Vector3(sx * (road_width * 0.5 + 0.25), 0.5, 0.0)
		area.add_child(post)
	var bar := MeshInstance3D.new()
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(road_width + 1.0, 0.6, 0.5)
	bar.mesh = bar_mesh
	var bar_mat := StandardMaterial3D.new()
	bar_mat.albedo_color = color
	bar.material_override = bar_mat
	bar.position = Vector3(0.0, 3.0, 0.0)
	area.add_child(bar)

func _on_cross() -> void:
	_lap.cross_start_finish()
	if _car != null and _car.has_method("set_respawn"):
		_car.set_respawn(_respawns[0])

func _on_checkpoint(index: int) -> void:
	if _lap.pass_checkpoint(index) and _car != null and _car.has_method("set_respawn"):
		if index + 1 < _respawns.size():
			_car.set_respawn(_respawns[index + 1])

func _on_lap_completed(t: float, is_best: bool) -> void:
	print("[lap] %.2fs%s" % [t, "  ** BEST **" if is_best else ""])

func _respawn_at(idx: int) -> Transform3D:
	var pos: Vector3 = _samples[idx].pos + Vector3.UP * 1.3
	var tan: Vector3 = _samples[idx].tan
	return Transform3D().looking_at(tan, Vector3.UP).translated(pos)

# --- editor change detection --------------------------------------------------
func _signature() -> String:
	if curve == null:
		return ""
	var s := "%d|%.2f|%.2f" % [curve.point_count, road_width, sample_step]
	for i in curve.point_count:
		s += str(curve.get_point_position(i))
	return s

# A smooth closed default loop (rounded stadium) so there's something to drive/edit. Points only —
# the Catmull-Rom sampler smooths through them.
func _make_default_curve() -> void:
	var c := Curve3D.new()
	for p in [Vector3(90, 0, 130), Vector3(90, 0, -110), Vector3(20, 0, -175), Vector3(-90, 0, -130), Vector3(-90, 0, 110), Vector3(-20, 0, 175)]:
		c.add_point(p)
	curve = c

func _ensure_resources() -> void:
	if _asphalt != null:
		_asphalt.albedo_color = asphalt_color
		return
	_asphalt = StandardMaterial3D.new()
	_asphalt.albedo_color = asphalt_color
	_asphalt.roughness = 0.95
	_asphalt.cull_mode = BaseMaterial3D.CULL_DISABLED  # double-sided → robust to winding
	_line_mat = StandardMaterial3D.new()
	_line_mat.albedo_color = Color(0.92, 0.92, 0.92)
	_line_mat.roughness = 0.7
	_kerb_red = StandardMaterial3D.new()
	_kerb_red.albedo_color = Color(0.78, 0.12, 0.12)
	_kerb_white = StandardMaterial3D.new()
	_kerb_white.albedo_color = Color(0.9, 0.9, 0.9)
	_edge_mesh = BoxMesh.new()
	_edge_mesh.size = Vector3(0.22, 0.05, sample_step * 1.05)
	_dash_mesh = BoxMesh.new()
	_dash_mesh.size = Vector3(0.22, 0.05, sample_step * 0.6)
	_kerb_mesh = BoxMesh.new()
	_kerb_mesh.size = Vector3(0.8, 0.12, sample_step * 1.05)
