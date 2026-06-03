extends SceneTree

# Probes a scaled instance of the GLB to determine forward axis (+Z vs -Z),
# left/right handedness, wheelbase/track, and grounded bottom-Y. Wheel pivots
# are empty (geometry baked into mesh verts), so we use world-space AABB centers
# of each named subtree.

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if args.size() > 0 else "res://assets/models/porsche_992_gt3_r.glb"
	var scale := float(args[1]) if args.size() > 1 else 100.0
	var ps := load(path) as PackedScene
	if ps == null:
		printerr("could not load ", path)
		quit(1)
		return
	var inst := ps.instantiate() as Node3D
	inst.scale = Vector3(scale, scale, scale)

	print("=== ORIENT (scale %s) ===" % scale)
	for n in ["WHEEL_LF", "WHEEL_RF", "WHEEL_LR", "WHEEL_RR", "ST_FRONT_LF", "ST_REAR", "MAIN_BODY"]:
		var node := inst.find_child(n, true, false)
		if node:
			var box := _subtree_aabb(node, _world_xform_of(node, inst))
			if box.size != Vector3.ZERO:
				print("%-12s center = %s" % [n, box.get_center()])
			else:
				print("%-12s (no mesh)" % n)
		else:
			print("%-12s NOT FOUND" % n)

	# Whole-car grounded AABB at this scale.
	var full := _subtree_aabb(inst, inst.transform)
	print("full size  = %s" % full.size)
	print("full min   = %s" % full.position)
	print("full max   = %s" % full.end)
	print("bottom_y   = %.4f  (offset to ground = %.4f)" % [full.position.y, -full.position.y])

	var lf := _center_of(inst, "WHEEL_LF")
	var lr := _center_of(inst, "WHEEL_LR")
	var rf := _center_of(inst, "WHEEL_RF")
	print("wheelbase  = %.3f m  (front %+.2f / rear %+.2f on Z)" % [absf(lf.z - lr.z), lf.z, lr.z])
	print("track      = %.3f m  (L %+.2f / R %+.2f on X)" % [absf(lf.x - rf.x), lf.x, rf.x])
	print("FRONT is on %sZ ; LF wheel is on %sX" % ["+" if lf.z > lr.z else "-", "+" if lf.x > rf.x else "-"])

	inst.free()
	quit()

func _center_of(inst: Node, name: String) -> Vector3:
	var node := inst.find_child(name, true, false)
	if node == null:
		return Vector3.ZERO
	return _subtree_aabb(node, _world_xform_of(node, inst)).get_center()

# Accumulate transform from inst down to node (inst's own scale included).
func _world_xform_of(node: Node, inst: Node3D) -> Transform3D:
	var chain: Array[Node3D] = []
	var cur := node
	while cur != null and cur != inst:
		if cur is Node3D:
			chain.push_front(cur)
		cur = cur.get_parent()
	var x := inst.transform
	for nd in chain:
		x = x * nd.transform
	return x

func _subtree_aabb(node: Node, xform: Transform3D) -> AABB:
	var boxes: Array[AABB] = []
	_collect(node, xform, boxes)
	if boxes.is_empty():
		return AABB()
	var m := boxes[0]
	for i in range(1, boxes.size()):
		m = m.merge(boxes[i])
	return m

func _collect(node: Node, xform: Transform3D, boxes: Array[AABB]) -> void:
	var local := xform
	if node is Node3D and node.get_parent() != null:
		# xform already includes node's own transform when called from _world_xform_of;
		# for recursion we apply children transforms only.
		pass
	if node is VisualInstance3D:
		boxes.append(xform * (node as VisualInstance3D).get_aabb())
	for c in node.get_children():
		var cx := xform
		if c is Node3D:
			cx = xform * (c as Node3D).transform
		_collect(c, cx, boxes)
