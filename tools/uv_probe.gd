extends SceneTree

# Checks which UV channels the body mesh has and their coordinate ranges, to
# decide whether the livery atlas belongs on UV1 (default) or UV2.

func _init() -> void:
	var ps := load("res://assets/models/porsche_992_gt3_r.glb") as PackedScene
	var inst := ps.instantiate()
	var targets := ["EXT_Carpaint_Inst", "EXT_Details", "INT_Carbon"]
	for t in targets:
		var mi := _find_by_mat(inst, t)
		if mi == null:
			print(t, ": no mesh"); continue
		var mesh := mi.mesh as ArrayMesh
		var fmt := mesh.surface_get_format(0)
		var arrays := mesh.surface_get_arrays(0)
		print("=== ", t, " (", mi.name, ") ===")
		print("  has UV1: ", (fmt & Mesh.ARRAY_FORMAT_TEX_UV) != 0, "  has UV2: ", (fmt & Mesh.ARRAY_FORMAT_TEX_UV2) != 0)
		_bounds("  UV1", arrays[Mesh.ARRAY_TEX_UV])
		_bounds("  UV2", arrays[Mesh.ARRAY_TEX_UV2])
	inst.free()
	quit()

func _find_by_mat(node: Node, mat_name: String) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m != null and m.resource_name == mat_name:
				return mi
	for c in node.get_children():
		var r := _find_by_mat(c, mat_name)
		if r != null:
			return r
	return null

func _bounds(label: String, uvs) -> void:
	if uvs == null or uvs.size() == 0:
		print(label, ": none")
		return
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	for v in uvs:
		mn.x = minf(mn.x, v.x); mn.y = minf(mn.y, v.y)
		mx.x = maxf(mx.x, v.x); mx.y = maxf(mx.y, v.y)
	print(label, ": count=", uvs.size(), " min=(%.3f,%.3f) max=(%.3f,%.3f)" % [mn.x, mn.y, mx.x, mx.y])
