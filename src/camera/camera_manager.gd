extends Node3D

# Phase 11: owns the three car cameras and cycles them with the camera_toggle action
# (Tab). Each camera is a child whose script exposes set_target(); the manager points
# them at the car and calls make_current() on the active one. The chosen index persists
# for the session.

@export var target_path: NodePath

var _target: Node3D
var _cameras: Array[Camera3D] = []
var _active: int = 0

func _ready() -> void:
	_target = get_node_or_null(target_path) as Node3D
	for child in get_children():
		if child is Camera3D:
			_cameras.append(child)
			if child.has_method("set_target"):
				child.set_target(_target)
	assert(not _cameras.is_empty(), "CameraManager: no Camera3D children")
	_activate(_active)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera_toggle"):
		_activate((_active + 1) % _cameras.size())

func _activate(index: int) -> void:
	_active = index
	_cameras[index].make_current()
