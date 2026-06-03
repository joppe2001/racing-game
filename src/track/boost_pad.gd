extends Area3D
class_name BoostPad

# A Trackmania-style turbo / speed pad. Drive over it and the car gets a temporary forward boost
# (a kick that tapers — see Car.apply_boost_level / _apply_boost). Three tiers, Normal < Super <
# Ultra, differ in strength (the car maps the tier to an acceleration from its tuning) and colour.
#
# The pad is a pure TRIGGER: an Area3D that detects the car body and calls apply_boost_level(). Its
# collision shape never touches the wheels — the suspension raycasts ignore areas — so the car keeps
# riding the road underneath. Orient it along the track tangent (forward = local -Z) so the chevrons
# point the way you drive. Set `level` BEFORE adding it to the tree (or call build() after) so the
# colour matches the tier.

enum Level { NORMAL, SUPER, ULTRA }

@export var level: int = Level.NORMAL
@export var length: float = 11.0   # along travel (-Z)
@export var width: float = 9.0     # across the road

const LEVEL_COLOR := {
	Level.NORMAL: Color(0.12, 0.78, 1.0),   # cyan
	Level.SUPER: Color(0.35, 1.0, 0.25),    # green
	Level.ULTRA: Color(1.0, 0.5, 0.06),     # orange
}
const TRIGGER_HEIGHT := 2.5   # box spans road → this, so the raised car body overlaps

func _ready() -> void:
	monitoring = true       # we watch for the car
	monitorable = false     # nothing needs to watch us
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	build()

func _on_body_entered(body: Node) -> void:
	if body != null and body.has_method("apply_boost_level"):
		body.call("apply_boost_level", level)

func build() -> void:
	for c in get_children():
		c.free()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, TRIGGER_HEIGHT, length)
	col.shape = box
	col.position = Vector3(0.0, TRIGGER_HEIGHT * 0.5, 0.0)  # sit on the road, span upward
	add_child(col)
	_build_visual()

func _build_visual() -> void:
	var color: Color = LEVEL_COLOR.get(level, Color.WHITE)
	# Glowing base pad — a flat quad just above the road.
	var pad := MeshInstance3D.new()
	pad.mesh = _quad_mesh(width, length)
	pad.material_override = _emissive_mat(color, 0.5, 1.8)
	pad.position = Vector3(0.0, 0.04, 0.0)
	add_child(pad)
	# Bright forward chevrons (filled triangles, tip toward -Z = the driving direction).
	var arrows := MeshInstance3D.new()
	arrows.mesh = _chevrons_mesh()
	arrows.material_override = _emissive_mat(Color(1.0, 1.0, 1.0), 1.0, 3.2)
	arrows.position = Vector3(0.0, 0.08, 0.0)
	add_child(arrows)

func _quad_mesh(w: float, l: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := w * 0.5
	var hl := l * 0.5
	_quad(st, Vector3(-hw, 0.0, hl), Vector3(hw, 0.0, hl), Vector3(hw, 0.0, -hl), Vector3(-hw, 0.0, -hl))
	st.generate_normals()
	return st.commit()

func _chevrons_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 3
	var aw := width * 0.26          # half-span of an arrow
	var depth := length * 0.16      # how far the tip leads the base
	var gap := length * 0.24        # spacing between arrows
	var first_z := gap              # rear-most arrow's base
	for i in n:
		var base_z := first_z - float(i) * gap   # march forward (-Z)
		# Filled triangle: tip leads (more negative Z), base trails — reads as a forward arrow.
		st.add_vertex(Vector3(0.0, 0.0, base_z - depth))  # tip
		st.add_vertex(Vector3(aw, 0.0, base_z))           # base right
		st.add_vertex(Vector3(-aw, 0.0, base_z))          # base left
	st.generate_normals()
	return st.commit()

func _emissive_mat(color: Color, alpha: float, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, alpha)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)
