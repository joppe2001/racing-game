extends StaticBody3D
class_name Ramp

# A jump ramp: a wedge the car drives up and launches off. Rises toward its local -Z (the car's
# forward), so orienting it along the track tangent makes the car climb it head-on. Convex
# collision (the raycast wheels ride the incline); surface tagged asphalt so grip is normal.
# Call build() after setting length/rise/width (or it builds itself in _ready).

@export var length: float = 14.0
@export var rise: float = 3.5
@export var width: float = 11.0
@export var color: Color = Color(0.24, 0.25, 0.29)

func _ready() -> void:
	build()

func build() -> void:
	for c in get_children():
		c.free()
	set_meta(SurfaceType.META_KEY, SurfaceType.Type.ASPHALT)
	var hw := width * 0.5
	var v := PackedVector3Array([
		Vector3(-hw, 0.0, 0.0), Vector3(hw, 0.0, 0.0),              # 0,1 near (ground entry)
		Vector3(-hw, 0.0, -length), Vector3(hw, 0.0, -length),      # 2,3 far bottom
		Vector3(-hw, rise, -length), Vector3(hw, rise, -length),    # 4,5 far top (launch edge)
	])
	var shape := ConvexPolygonShape3D.new()
	shape.points = v
	var col := CollisionShape3D.new()
	col.shape = shape
	add_child(col)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(st, v[0], v[1], v[5], v[4])   # incline (drive surface)
	_quad(st, v[3], v[5], v[4], v[2])   # far vertical face
	_quad(st, v[0], v[2], v[3], v[1])   # bottom
	_tri(st, v[0], v[4], v[2])          # left side
	_tri(st, v[1], v[3], v[5])          # right side
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)

func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for p in [a, b, c]:
		st.add_vertex(p)
