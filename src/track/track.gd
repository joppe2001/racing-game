extends Node3D

# Phase 13: procedurally builds a closed circuit (a stadium loop: two long straights +
# two sweepers) from a centerline, lays flat road segments (StaticBody boxes, one stretch
# tagged dirt for a mixed-surface section), and places a start/finish line + ordered
# checkpoints. Owns the LapTimer and updates the car's respawn point as checkpoints pass.
# Geometry is intentionally simple (no banking / hairpin / chicane yet) — the timing,
# ordering, and reset systems are the deliverable; richer layout can extend the centerline.

@export var car_path: NodePath
@export var road_width: float = 14.0
@export var segment_spacing: float = 6.0
@export var checkpoint_count: int = 4
@export var straight_length: float = 240.0
@export var corner_radius: float = 45.0
@export var dirt_from: float = 0.55  # fraction of the loop tagged dirt
@export var dirt_to: float = 0.68

var _pts: PackedVector3Array = PackedVector3Array()
var _centerline: Array = []  # [{pos, tangent}]
var _lap: LapTimer
var _car: Node
var _checkpoints: Array = []
var _respawns: Array = []  # [0] = start line, [i+1] = checkpoint i

var _asphalt_mat: StandardMaterial3D
var _dirt_mat: StandardMaterial3D
var _seg_shape: BoxShape3D
var _seg_mesh: BoxMesh

func _ready() -> void:
	_make_resources()
	_build_centerline()
	_build_road()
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

func _add_arc(center: Vector3, radius: float, a0: float, a1: float) -> void:
	var steps := int(ceil(absf(a1 - a0) * radius / segment_spacing))
	for i in steps:
		var a := lerpf(a0, a1, float(i) / float(steps))
		_pts.append(center + Vector3(cos(a), 0.0, sin(a)) * radius)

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
	var marker := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(road_width, 4.0, 0.4)
	marker.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	marker.material_override = mat
	area.add_child(marker)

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
	_asphalt_mat.albedo_color = Color(0.32, 0.34, 0.36, 1.0)
	_asphalt_mat.roughness = 0.95
	_dirt_mat = StandardMaterial3D.new()
	_dirt_mat.albedo_color = Color(0.45, 0.33, 0.2, 1.0)
	_dirt_mat.roughness = 1.0
