extends MeshInstance3D

# Phase 16 (pulled early): skid marks. Reads each wheel's skid_amount() + contact_point()
# and lays a flat ribbon of quads on the ground via ImmediateMesh. World-space (top_level)
# so the marks stay put as the car drives away. A ring buffer per wheel bounds the trail
# length (and memory); per-segment alpha tracks how hard the wheel was skidding.

@export var car_path: NodePath
@export var max_points_per_wheel: int = 320      # ~ this × min_point_distance metres of trail
@export var min_point_distance: float = 0.14     # metres between deposited points
@export var mark_half_width: float = 0.11        # ≈ tire half-width
@export var ground_lift: float = 0.02            # raise above contact to avoid z-fighting
@export var max_alpha: float = 0.7

var _wheels: Array = []
var _ribbons: Array = []  # per wheel: Array of {pos: Vector3, amt: float, on: bool}
var _imesh: ImmediateMesh

func _ready() -> void:
	var car := get_node_or_null(car_path)
	if car != null and car.has_method("wheels"):
		_wheels = car.wheels()
	for _i in _wheels.size():
		_ribbons.append([])
	_imesh = ImmediateMesh.new()
	mesh = _imesh
	top_level = true  # ignore parent transform — marks live in world space
	global_transform = Transform3D.IDENTITY

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = mat

func _physics_process(_delta: float) -> void:
	for i in _wheels.size():
		_sample_wheel(_wheels[i], _ribbons[i])
	_rebuild()
	
func _sample_wheel(w: Object, ribbon: Array) -> void:
	var amt: float = w.skid_amount()
	if amt > 0.01 and w.is_grounded():
		var p: Vector3 = w.contact_point() + Vector3.UP * ground_lift
		if ribbon.is_empty() or not ribbon[-1].on or ribbon[-1].pos.distance_to(p) >= min_point_distance:
			ribbon.append({"pos": p, "amt": amt, "on": true})
			while ribbon.size() > max_points_per_wheel:
				ribbon.pop_front()
	elif not ribbon.is_empty() and ribbon[-1].on:
		# Pen-up: one break marker so the next skid doesn't connect across the gap.
		ribbon.append({"pos": ribbon[-1].pos, "amt": 0.0, "on": false})

func _rebuild() -> void:
	_imesh.clear_surfaces()
	if not _has_geometry():
		return
	_imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for ribbon in _ribbons:
		_emit_ribbon(ribbon)
	_imesh.surface_end()

func _has_geometry() -> bool:
	for ribbon in _ribbons:
		for j in range(ribbon.size() - 1):
			if ribbon[j].on and ribbon[j + 1].on:
				return true
	return false

func _emit_ribbon(ribbon: Array) -> void:
	for j in range(ribbon.size() - 1):
		var a: Dictionary = ribbon[j]
		var b: Dictionary = ribbon[j + 1]
		if not (a.on and b.on):
			continue
		var dir: Vector3 = b.pos - a.pos
		if dir.length() < 0.0001:
			continue
		var perp := dir.normalized().cross(Vector3.UP).normalized() * mark_half_width
		var ca := Color(0.04, 0.04, 0.04, clampf(a.amt, 0.0, 1.0) * max_alpha)
		var cb := Color(0.04, 0.04, 0.04, clampf(b.amt, 0.0, 1.0) * max_alpha)
		var al: Vector3 = a.pos - perp
		var ar: Vector3 = a.pos + perp
		var bl: Vector3 = b.pos - perp
		var br: Vector3 = b.pos + perp
		_tri(al, ar, br, ca, ca, cb)
		_tri(al, br, bl, ca, cb, cb)

func _tri(p0: Vector3, p1: Vector3, p2: Vector3, c0: Color, c1: Color, c2: Color) -> void:
	_imesh.surface_set_color(c0)
	_imesh.surface_add_vertex(p0)
	_imesh.surface_set_color(c1)
	_imesh.surface_add_vertex(p1)
	_imesh.surface_set_color(c2)
	_imesh.surface_add_vertex(p2)
