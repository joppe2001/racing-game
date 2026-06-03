extends SceneTree

# Reports each GLB wheel node's child-geometry AABB in the wheel node's OWN local
# frame: center = spin/steer pivot, smallest axis = axle. Also flags duplicate
# RIM_BLUR meshes to hide. Feeds the cosmetic wheel rig.

func _init() -> void:
	var ps := load("res://assets/models/porsche_992_gt3_r.glb") as PackedScene
	var inst := ps.instantiate()
	for n in ["WHEEL_LF", "WHEEL_RF", "WHEEL_LR", "WHEEL_RR"]:
		var node := inst.find_child(n, true, false)
		if node == null:
			print(n, ": NOT FOUND"); continue
		var boxes: Array[AABB] = []
		_collect(node, Transform3D.IDENTITY, boxes)
		if boxes.is_empty():
			print(n, ": no meshes"); continue
		var m := boxes[0]
		for i in range(1, boxes.size()):
			m = m.merge(boxes[i])
		var sz := m.size
		var axle := "X" if (sz.x < sz.y and sz.x < sz.z) else ("Y" if sz.y < sz.z else "Z")
		print("%s  local_center=(%.5f,%.5f,%.5f)  size=(%.5f,%.5f,%.5f)  axle=%s" % [
			n, m.get_center().x, m.get_center().y, m.get_center().z, sz.x, sz.y, sz.z, axle])
		print("    node.transform.origin=", node.transform.origin, " basis≈", node.transform.basis.get_euler())
		# list immediate blur children
		for c in node.get_children():
			if "BLUR" in c.name:
				print("    has blur child: ", c.name)
	inst.free()
	quit()

func _collect(node: Node, xform: Transform3D, boxes: Array[AABB]) -> void:
	if node is VisualInstance3D:
		boxes.append(xform * (node as VisualInstance3D).get_aabb())
	for c in node.get_children():
		var cx := xform
		if c is Node3D:
			cx = xform * (c as Node3D).transform
		_collect(c, cx, boxes)
