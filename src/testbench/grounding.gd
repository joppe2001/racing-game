extends Node3D

# Drops the car on a floor whose top surface is at world y=0, lets it settle,
# then reports where the visual CarModel's tyres end up. Verifies the model
# y-offset actually grounds the car (gap_to_floor ~ 0).

var _car: Node3D
var _frames := 0

func _ready() -> void:
	_car = $Car as Node3D

func _physics_process(_delta: float) -> void:
	_frames += 1
	if _frames < 120:  # ~2s at 60 Hz to fully settle suspension
		return
	var model := _car.find_child("CarModel", true, false)
	if model == null:
		print("GROUNDING: CarModel not found")
		get_tree().quit(1)
		return
	var box := _world_aabb(model)
	print("=== GROUNDING ===")
	print("car_origin_y   = %.4f" % _car.global_position.y)
	print("model_bottom_y = %.4f   (floor surface = 0.0)" % box.position.y)
	print("model_top_y    = %.4f" % box.end.y)
	print("model_len_z    = %.4f" % box.size.z)
	print("model_width_x  = %.4f" % box.size.x)
	print("gap_to_floor   = %+.4f   (+ floats above road, - sinks into road)" % box.position.y)
	get_tree().quit()

func _world_aabb(node: Node) -> AABB:
	var boxes: Array[AABB] = []
	_collect(node, (node as Node3D).global_transform, boxes)
	if boxes.is_empty():
		return AABB()
	var m := boxes[0]
	for i in range(1, boxes.size()):
		m = m.merge(boxes[i])
	return m

func _collect(node: Node, xform: Transform3D, boxes: Array[AABB]) -> void:
	if node is VisualInstance3D:
		boxes.append(xform * (node as VisualInstance3D).get_aabb())
	for c in node.get_children():
		var cx := xform
		if c is Node3D:
			cx = xform * (c as Node3D).transform
		_collect(c, cx, boxes)
