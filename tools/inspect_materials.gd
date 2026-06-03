extends SceneTree

# Dumps per-surface material info for an imported GLB so we can see which
# materials have albedo/normal textures and which are flat-colour (white body).

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if args.size() > 0 else "res://assets/models/porsche_992_gt3_r.glb"
	var ps := load(path) as PackedScene
	if ps == null:
		printerr("could not load ", path)
		quit(1)
		return
	var inst := ps.instantiate()
	var stats := {"surfaces": 0, "with_albedo_tex": 0, "flat_albedo": 0, "null_mat": 0}
	var seen := {}
	_walk(inst, stats, seen)
	print("=== UNIQUE MATERIALS (%d) ===" % seen.size())
	for k in seen:
		print(k)
	print("=== SUMMARY ===")
	print(stats)
	inst.free()
	quit()

func _walk(node: Node, stats: Dictionary, seen: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh := mi.mesh
		if mesh:
			for s in mesh.get_surface_count():
				stats.surfaces += 1
				var mat := mi.get_active_material(s)
				if mat == null:
					stats.null_mat += 1
					continue
				if mat is BaseMaterial3D:
					var m := mat as BaseMaterial3D
					var has_tex := m.albedo_texture != null
					if has_tex:
						stats.with_albedo_tex += 1
					else:
						stats.flat_albedo += 1
					var key := "%-32s | albedo_col=%s | albedo_tex=%s | normal_tex=%s | metal=%.2f rough=%.2f | emit=%s" % [
						m.resource_name,
						_c(m.albedo_color),
						("YES" if has_tex else "—"),
						("YES" if m.normal_texture != null else "—"),
						m.metallic, m.roughness,
						("YES" if m.emission_enabled else "—"),
					]
					seen[key] = true
	for c in node.get_children():
		_walk(c, stats, seen)

func _c(col: Color) -> String:
	return "(%.2f,%.2f,%.2f,%.2f)" % [col.r, col.g, col.b, col.a]
