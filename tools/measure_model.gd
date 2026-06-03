extends SceneTree

# Headless model inspector: prints merged world-space AABB (size/min/max/center)
# and the node tree of an imported GLB so we can compute scale + ground offset +
# orientation before wiring it into car.tscn.
#   "/Applications/Godot.app/Contents/MacOS/Godot" --headless --path . --script res://tools/measure_model.gd -- res://assets/models/<file>.glb

var _boxes: Array[AABB] = []

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if args.size() > 0 else "res://assets/models/porsche_992_gt3_r.glb"
	var ps := load(path) as PackedScene
	if ps == null:
		printerr("MEASURE: could not load ", path)
		quit(1)
		return
	var inst := ps.instantiate()
	_collect(inst, Transform3D.IDENTITY)
	if _boxes.is_empty():
		print("MEASURE: no meshes found in ", path)
		quit(1)
		return
	var merged := _boxes[0]
	for i in range(1, _boxes.size()):
		merged = merged.merge(_boxes[i])
	print("=== MODEL MEASURE: ", path, " ===")
	print("size_xyz : ", merged.size)
	print("min      : ", merged.position)
	print("max      : ", merged.end)
	print("center   : ", merged.get_center())
	print("mesh_count: ", _boxes.size())
	print("--- node tree ---")
	_print_tree(inst, 0)
	inst.free()
	quit()

func _collect(node: Node, xform: Transform3D) -> void:
	var local := xform
	if node is Node3D:
		local = xform * (node as Node3D).transform
	if node is VisualInstance3D:
		_boxes.append(local * (node as VisualInstance3D).get_aabb())
	for c in node.get_children():
		_collect(c, local)

func _print_tree(node: Node, depth: int) -> void:
	var pad := ""
	for _i in depth:
		pad += "  "
	var extra := ""
	if node is MeshInstance3D:
		extra = " [aabb=%s]" % (node as MeshInstance3D).get_aabb().size
	print(pad, node.name, " (", node.get_class(), ")", extra)
	for c in node.get_children():
		_print_tree(c, depth + 1)
