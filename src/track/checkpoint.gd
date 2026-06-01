class_name Checkpoint extends Area3D

# Phase 13: an ordered checkpoint gate. Emits its index when the car drives through.
# The track wires `passed` into the LapTimer and uses it to update the respawn point.

signal passed(index: int)

@export var index: int = 0

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if body is Car:
		passed.emit(index)
