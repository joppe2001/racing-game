extends Node

# Globals autoload — shared dev state and global input handlers.
# Runs while paused so debug_pause can toggle back out.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_pause"):
		get_tree().paused = not get_tree().paused
