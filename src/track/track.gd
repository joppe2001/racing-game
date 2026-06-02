extends Node3D

# Phase 13: procedurally builds a closed circuit (a stadium loop: two long straights +
# two sweepers) from a centerline, lays flat road segments (StaticBody boxes, one stretch
# tagged dirt for a mixed-surface section), and places a start/finish line + ordered
# checkpoints. Owns the LapTimer and updates the car's respawn point as checkpoints pass.
# Geometry is intentionally simple (no banking / hairpin / chicane yet) — the timing,
# ordering, and reset systems are the deliverable; richer layout can extend the centerline.

@export var car_path: NodePath
@export var ground_visual_path: NodePath = NodePath("../GroundPlane/MeshInstance3D")
@export var road_width: float = 14.0
@export var segment_spacing: float = 6.0
@export var checkpoint_count: int = 4
@export var straight_length: float = 240.0
@export var corner_radius: float = 45.0
@export var dirt_from: float = 0.55  # fraction of the loop tagged dirt
@export var dirt_to: float = 0.68

var _pts: PackedVector3Array = PackedVector3Array()
var _corner: Array = []      # parallel to _pts: true on the arc (corner) sections → kerbs go there
var _centerline: Array = []  # [{pos, tangent}]
var _lap: LapTimer
var _car: Node
var _checkpoints: Array = []
var _respawns: Array = []  # [0] = start line, [i+1] = checkpoint i

var _asphalt_mat: StandardMaterial3D
var _dirt_mat: StandardMaterial3D
var _seg_shape: BoxShape3D
var _seg_mesh: BoxMesh
# Markings / kerbs (drawn as MultiMeshes → a handful of draw calls, not hundreds of nodes).
var _line_mat: StandardMaterial3D
var _kerb_red: StandardMaterial3D
var _kerb_white: StandardMaterial3D
var _checker_dark: StandardMaterial3D
var _edge_mesh: BoxMesh
var _dash_mesh: BoxMesh
var _kerb_mesh: BoxMesh

func _ready() -> void:
	_fix_ground_visual()
	_make_resources()
	_build_centerline()
	_build_road()
	_build_markings()
	_build_kerbs()
	_build_start_line()
	_build_gates()
	_lap = LapTimer.new(_checkpoints.size())
	_lap.lap_completed.connect(_on_lap_completed)
	_lap.lap_invalidated.connect(func() -> void: print("[lap] invalidated — checkpoint missed"))
	_car = get_node_or_null(car_path)
	if _car != null and _car.has_method("set_respawn") and not _respawns.is_empty():
		_car.set_respawn(_respawns[0])

func _physics_process(delta: float) -> void:
	if _lap != null:
		_lap.update(delta)

# Safety net: the ground-plane mesh lives in the scene and has been accidentally dragged in the
# editor (which floats the grass up and buries the whole track + car under it). Snap it back to
# its parent's origin at runtime so the GAME always renders correctly, whatever the saved scene
# transform happens to be. (A .gd script can't be clobbered by an editor scene re-save.)
func _fix_ground_visual() -> void:
	var g := get_node_or_null(ground_visual_path) as Node3D
	if g != null and not g.transform.is_equal_approx(Transform3D.IDENTITY):
		g.transform = Transform3D.IDENTITY

# --- lap wiring ---------------------------------------------------------------
func _on_cross() -> void:
	_lap.cross_start_finish()
	if _car != null and _car.has_method("set_respawn"):
		_car.set_respawn(_respawns[0])  # new lap → respawn at the line until CPs pass again

func _on_checkpoint(index: int) -> void:
	if _lap.pass_checkpoint(index) and _car != null and _car.has_method("set_respawn"):
		if index + 1 < _respawns.size():
			_car.set_respawn(_respawns[index + 1])

func lap_timer() -> LapTimer:
	return _lap

func _on_lap_completed(t: float, is_best: bool) -> void:
	print("[lap] %.2fs%s" % [t, "  ** BEST **" if is_best else ""])

# --- centerline ---------------------------------------------------------------
func _build_centerline() -> void:
	var r := corner_radius
	var half := straight_length * 0.5
	_add_straight(Vector3(r, 0.0, half), Vector3(0, 0, -1), straight_length)
	_add_arc(Vector3(0, 0, -half), r, 0.0, -PI)
	_add_straight(Vector3(-r, 0.0, -half), Vector3(0, 0, 1), straight_length)
	_add_arc(Vector3(0, 0, half), r, PI, 0.0)
	var n := _pts.size()
	for i in n:
		var nxt: Vector3 = _pts[(i + 1) % n]
		_centerline.append({"pos": _pts[i], "tangent": (nxt - _pts[i]).normalized()})

func _add_straight(start: Vector3, dir: Vector3, length: float) -> void:
	var steps := int(ceil(length / segment_spacing))
	var d := dir.normalized()
	for i in steps:
		_pts.append(start + d * (segment_spacing * float(i)))
		_corner.append(false)

func _add_arc(center: Vector3, radius: float, a0: float, a1: float) -> void:
	var steps := int(ceil(absf(a1 - a0) * radius / segment_spacing))
	for i in steps:
		var a := lerpf(a0, a1, float(i) / float(steps))
		_pts.append(center + Vector3(cos(a), 0.0, sin(a)) * radius)
		_corner.append(true)

# --- road ---------------------------------------------------------------------
func _build_road() -> void:
	var n := _centerline.size()
	var dirt_lo := int(dirt_from * n)
	var dirt_hi := int(dirt_to * n)
	for i in n:
		var a: Vector3 = _centerline[i].pos
		var b: Vector3 = _centerline[(i + 1) % n].pos
		var is_dirt := i >= dirt_lo and i < dirt_hi
		_make_segment(a, b, is_dirt)

func _make_segment(a: Vector3, b: Vector3, is_dirt: bool) -> void:
	var mid := (a + b) * 0.5
	mid.y = -0.1  # box height 0.2 → top at y=0
	var seg := StaticBody3D.new()
	if is_dirt:
		seg.set_meta(SurfaceType.META_KEY, SurfaceType.Type.DIRT)
	add_child(seg)
	seg.global_transform = _oriented((b - a).normalized(), mid)
	var col := CollisionShape3D.new()
	col.shape = _seg_shape
	seg.add_child(col)
	var mesh := MeshInstance3D.new()
	mesh.mesh = _seg_mesh
	mesh.material_override = _dirt_mat if is_dirt else _asphalt_mat
	seg.add_child(mesh)

# --- markings, kerbs, start line ---------------------------------------------
# Lane lines: solid white at both road edges (inset a little) + a dashed centre line.
func _build_markings() -> void:
	var n := _centerline.size()
	var edge_x: Array[Transform3D] = []
	var dash_x: Array[Transform3D] = []
	var inset := road_width * 0.5 - 0.5
	for i in n:
		var p: Vector3 = _centerline[i].pos
		var t: Vector3 = _centerline[i].tangent
		var r: Vector3 = t.cross(Vector3.UP).normalized()
		var lift := Vector3.UP * 0.02
		edge_x.append(_oriented(t, p + r * inset + lift))
		edge_x.append(_oriented(t, p - r * inset + lift))
		if i % 2 == 0:
			dash_x.append(_oriented(t, p + lift))
	_multimesh(_edge_mesh, _line_mat, edge_x)
	_multimesh(_dash_mesh, _line_mat, dash_x)

# Raised red/white kerbs along both edges of the corner (arc) sections. Each 6 m centreline
# segment is subdivided into ~1 m blocks that alternate colour → a proper rumble-strip kerb.
func _build_kerbs() -> void:
	var n := _centerline.size()
	var red_x: Array[Transform3D] = []
	var white_x: Array[Transform3D] = []
	var edge := road_width * 0.5 + 0.35
	var lift := Vector3.UP * 0.06   # block is 0.12 tall → sits on the road, raised a touch
	var counter := 0
	for i in n:
		if not bool(_corner[i]):
			continue
		var a: Vector3 = _centerline[i].pos
		var b: Vector3 = _centerline[(i + 1) % n].pos
		var t: Vector3 = (b - a).normalized()
		var r: Vector3 = t.cross(Vector3.UP).normalized()
		var blocks := maxi(1, int(round(a.distance_to(b) / 1.0)))  # ~1 m blocks
		for j in blocks:
			var p: Vector3 = a.lerp(b, (float(j) + 0.5) / float(blocks))
			var arr: Array = red_x if (counter % 2 == 0) else white_x
			arr.append(_oriented(t, p + r * edge + lift))
			arr.append(_oriented(t, p - r * edge + lift))
			counter += 1
	_multimesh(_kerb_mesh, _kerb_red, red_x)
	_multimesh(_kerb_mesh, _kerb_white, white_x)

# Checkered strip across the road at the start/finish line.
func _build_start_line() -> void:
	var p: Vector3 = _centerline[0].pos
	var t: Vector3 = _centerline[0].tangent
	var r: Vector3 = t.cross(Vector3.UP).normalized()
	var cols := 12
	var cw := road_width / float(cols)
	var checker_mesh := BoxMesh.new()
	checker_mesh.size = Vector3(cw, 0.05, 1.2)
	var dark_x: Array[Transform3D] = []
	var light_x: Array[Transform3D] = []
	for c in cols:
		var off := (float(c) - float(cols - 1) * 0.5) * cw
		var pos: Vector3 = p + r * off + Vector3.UP * 0.025
		var arr: Array = dark_x if (c % 2 == 0) else light_x
		arr.append(_oriented(t, pos))
	_multimesh(checker_mesh, _checker_dark, dark_x)
	_multimesh(checker_mesh, _line_mat, light_x)

# One MultiMeshInstance3D for a batch of identical meshes (cheap: 1 draw call per batch).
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
	add_child(mmi)

# --- gates --------------------------------------------------------------------
func _build_gates() -> void:
	var n := _centerline.size()
	# Start/finish at the centerline origin.
	var sf := StartFinish.new()
	_place_gate(sf, 0, Color(0.95, 0.95, 0.95, 0.5))
	sf.crossed.connect(_on_cross)
	_respawns.append(_respawn_at(0))
	# Checkpoints evenly around the loop (skip index 0 which is the line).
	for c in checkpoint_count:
		var idx := int(round(float(c + 1) * float(n) / float(checkpoint_count + 1)))
		idx = clampi(idx, 1, n - 1)
		var cp := Checkpoint.new()
		cp.index = c
		_place_gate(cp, idx, Color(0.2, 0.7, 1.0, 0.35))
		cp.passed.connect(_on_checkpoint)
		_checkpoints.append(cp)
		_respawns.append(_respawn_at(idx))

func _place_gate(area: Area3D, center_idx: int, color: Color) -> void:
	var pos: Vector3 = _centerline[center_idx].pos
	var tan: Vector3 = _centerline[center_idx].tangent
	add_child(area)
	area.global_transform = _oriented(tan, pos + Vector3.UP * 2.0)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(road_width, 4.0, 1.5)  # spans the road, thin along the track
	col.shape = box
	area.add_child(col)
	# Visual: a GANTRY (two side posts + a top banner) instead of a translucent wall — reads as
	# track furniture and doesn't block the view down the road. The area's origin is 2 m up, so
	# child Y is relative to that (posts span world y≈0→5, banner sits at world y≈5).
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.3, 5.0, 0.3)
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.82, 0.83, 0.86, 1.0)
	post_mat.roughness = 0.6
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
	bar_mat.albedo_color = Color(color.r, color.g, color.b, 1.0)  # opaque banner in the gate's colour
	bar_mat.roughness = 0.5
	bar.material_override = bar_mat
	bar.position = Vector3(0.0, 3.0, 0.0)
	area.add_child(bar)

# A respawn pose on the road at a centerline index, facing the track direction.
func _respawn_at(idx: int) -> Transform3D:
	var pos: Vector3 = _centerline[idx].pos + Vector3.UP * 1.3
	var tan: Vector3 = _centerline[idx].tangent
	return Transform3D().looking_at(tan, Vector3.UP).translated(pos)

# Basis with local -Z along `forward` (car/track facing), positioned at `origin`.
func _oriented(forward: Vector3, origin: Vector3) -> Transform3D:
	var f := forward
	f.y = 0.0
	f = f.normalized() if f.length() > 0.001 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(f, Vector3.UP), origin)

func _make_resources() -> void:
	_seg_shape = BoxShape3D.new()
	_seg_shape.size = Vector3(road_width, 0.2, segment_spacing * 1.2)  # collision overlaps (no raycast gaps)
	_seg_mesh = BoxMesh.new()
	_seg_mesh.size = Vector3(road_width, 0.2, segment_spacing)  # visual abuts (avoids coplanar z-fighting)
	_asphalt_mat = StandardMaterial3D.new()
	_asphalt_mat.albedo_color = Color(0.16, 0.17, 0.19, 1.0)  # dark tarmac
	_asphalt_mat.roughness = 0.95
	_dirt_mat = StandardMaterial3D.new()
	_dirt_mat.albedo_color = Color(0.45, 0.33, 0.2, 1.0)
	_dirt_mat.roughness = 1.0
	# Lane lines (white), kerb red/white, start-line dark.
	_line_mat = StandardMaterial3D.new()
	_line_mat.albedo_color = Color(0.92, 0.92, 0.92, 1.0)
	_line_mat.roughness = 0.7
	_kerb_red = StandardMaterial3D.new()
	_kerb_red.albedo_color = Color(0.78, 0.12, 0.12, 1.0)
	_kerb_red.roughness = 0.8
	_kerb_white = StandardMaterial3D.new()
	_kerb_white.albedo_color = Color(0.9, 0.9, 0.9, 1.0)
	_kerb_white.roughness = 0.8
	_checker_dark = StandardMaterial3D.new()
	_checker_dark.albedo_color = Color(0.04, 0.04, 0.04, 1.0)
	_checker_dark.roughness = 0.7
	_edge_mesh = BoxMesh.new()
	_edge_mesh.size = Vector3(0.22, 0.04, segment_spacing)          # solid edge line
	_dash_mesh = BoxMesh.new()
	_dash_mesh.size = Vector3(0.22, 0.04, segment_spacing * 0.5)    # centre dash
	_kerb_mesh = BoxMesh.new()
	_kerb_mesh.size = Vector3(0.8, 0.12, 0.9)                       # raised ~1 m kerb block (alternates red/white → rumble strip)
