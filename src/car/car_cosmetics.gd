class_name CarCosmetics extends Node3D

# Cosmetic layer for the Porsche 992 GT3 R GLB. Two jobs the raw import can't do:
#
#  1. LIVERY — the GLB ships the body material (EXT_Carpaint_Inst) untextured (flat
#     gray factor, no baseColorTexture). The #77 AO livery is a loose atlas painted
#     for the body's UV1, whose V coords sit in [1,2] and are V-flipped vs Godot. We
#     build a StandardMaterial3D with the skin and the matching UV transform, and
#     override it onto every carpaint surface.
#
#  2. WHEELS — the model has real WHEEL_LF/RF/LR/RR pivots, but their transforms are
#     identity with the geometry baked off-origin. We rotate each pivot about the
#     wheel's measured geometric centre: all four SPIN by road speed (about local X,
#     the axle), the front two also STEER (about local Y) to match car.gd's front
#     wheels. Brake discs/calipers live under MAIN_BODY, so they don't follow — fine,
#     they're hidden behind the rim.

const SKIN_PATH := "res://assets/models/textures/pink_EXT_Skin_1.png"
const CARPAINT_MAT := "EXT_Carpaint_Inst"

# name -> is_front
const WHEELS := {"WHEEL_LF": true, "WHEEL_RF": true, "WHEEL_LR": false, "WHEEL_RR": false}

@export var model_path: NodePath = ^"../CarModel"
## Visual wheel radius in world metres (tyre Ø ~0.63 m at our model scale). Sets spin rate.
@export var wheel_radius: float = 0.32
## GLB is yawed 180° vs the chassis; flip if wheels steer/spin the wrong way.
@export var steer_sign: float = 1.0
@export var spin_sign: float = 1.0

# Headless verification: when true, ignore physics and pose the wheels directly.
@export var test_force: bool = false
@export var test_steer_deg: float = 0.0
@export var test_spin_deg: float = 0.0

var _car: Car
var _wheels: Array[Dictionary] = []  # {node:Node3D, center:Vector3, is_front:bool}
var _spin: float = 0.0

func _ready() -> void:
	_car = get_parent() as Car
	var model := get_node_or_null(model_path)
	if model == null:
		push_error("CarCosmetics: model not found at %s" % model_path)
		return
	_apply_livery(model)
	_cache_wheels(model)

# --- Livery -------------------------------------------------------------------

func _apply_livery(model: Node) -> void:
	var skin := load(SKIN_PATH) as Texture2D
	if skin == null:
		push_error("CarCosmetics: livery skin missing at %s" % SKIN_PATH)
		return
	var mat := StandardMaterial3D.new()
	mat.resource_name = "EXT_Carpaint_Livery"
	mat.albedo_texture = skin
	mat.metallic = 0.0
	mat.roughness = 0.45
	# Body UV1 V is in [1,2] and flipped vs Godot's convention → V' = 2 - V.
	mat.uv1_scale = Vector3(1.0, -1.0, 1.0)
	mat.uv1_offset = Vector3(0.0, 2.0, 0.0)
	var n := _paint(model, CARPAINT_MAT, mat)
	if n == 0:
		push_warning("CarCosmetics: no '%s' surfaces found to paint" % CARPAINT_MAT)

func _paint(node: Node, mat_name: String, mat: Material) -> int:
	var count := 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m != null and m.resource_name == mat_name:
				mi.set_surface_override_material(s, mat)
				count += 1
	for c in node.get_children():
		count += _paint(c, mat_name, mat)
	return count

# --- Wheels -------------------------------------------------------------------

func _cache_wheels(model: Node) -> void:
	for wname in WHEELS:
		var node := model.find_child(wname, true, false) as Node3D
		if node == null:
			push_warning("CarCosmetics: wheel %s not found" % wname)
			continue
		_wheels.append({"node": node, "center": _local_center(node), "is_front": WHEELS[wname]})
		_hide_blur(node)

# Hide the motion-blur rim duplicates (GEO_RIM_BLUR_*) so real rotation reads clean.
func _hide_blur(node: Node) -> void:
	if node is MeshInstance3D and "RIM_BLUR" in node.name:
		(node as MeshInstance3D).visible = false
	for c in node.get_children():
		_hide_blur(c)

func _local_center(wheel: Node3D) -> Vector3:
	var boxes: Array[AABB] = []
	_collect(wheel, Transform3D.IDENTITY, boxes)
	if boxes.is_empty():
		return Vector3.ZERO
	var m := boxes[0]
	for i in range(1, boxes.size()):
		m = m.merge(boxes[i])
	return m.get_center()

func _collect(node: Node, xform: Transform3D, boxes: Array[AABB]) -> void:
	if node is VisualInstance3D:
		boxes.append(xform * (node as VisualInstance3D).get_aabb())
	for c in node.get_children():
		var cx := xform
		if c is Node3D:
			cx = xform * (c as Node3D).transform
		_collect(c, cx, boxes)

func _process(delta: float) -> void:
	if _wheels.is_empty():
		return
	var steer := 0.0
	if test_force:
		_spin = deg_to_rad(test_spin_deg)
		steer = deg_to_rad(test_steer_deg)
	else:
		var fwd_speed := 0.0
		if _car != null:
			fwd_speed = _car.linear_velocity.dot(-_car.global_transform.basis.z)
			steer = steer_sign * _car.steer_angle_rad()
		_spin += spin_sign * (fwd_speed / maxf(wheel_radius, 0.05)) * delta
		_spin = wrapf(_spin, -TAU, TAU)
	for w in _wheels:
		var c: Vector3 = w["center"]
		var basis := Basis(Vector3.RIGHT, _spin)  # spin about local X (axle)
		if w["is_front"]:
			basis = Basis(Vector3.UP, steer) * basis  # steer about local Y, on top of spin
		(w["node"] as Node3D).transform = Transform3D(basis, c - basis * c)
