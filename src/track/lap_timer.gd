class_name LapTimer extends RefCounted

# Phase 13: lap timing + validity. Checkpoints must be crossed in order between two
# start/finish crossings; skipping or hitting one out of order invalidates the lap.
# Time accrues via update(delta) while a lap is active.

signal lap_completed(time: float, is_best: bool)
signal lap_invalidated()

var total_checkpoints: int = 0
var current_time: float = 0.0
var best_time: float = -1.0   # <0 = none yet
var last_time: float = -1.0
var lap_active: bool = false
var lap_valid: bool = false
var _next_index: int = 0

func _init(checkpoint_count: int) -> void:
	total_checkpoints = checkpoint_count

func update(delta: float) -> void:
	if lap_active:
		current_time += delta

# Crossing the line: complete a valid full lap (all checkpoints in order), then start the
# next one. The very first crossing just starts timing.
func cross_start_finish() -> void:
	if lap_active and lap_valid and _next_index == total_checkpoints:
		last_time = current_time
		var is_best := best_time < 0.0 or current_time < best_time
		if is_best:
			best_time = current_time
		lap_completed.emit(current_time, is_best)
	current_time = 0.0
	lap_active = true
	lap_valid = true
	_next_index = 0

# Returns true if this was the expected next checkpoint (so the caller can update respawn).
func pass_checkpoint(index: int) -> bool:
	if not lap_active:
		return false
	if index == _next_index:
		_next_index += 1
		return true
	if index != _next_index - 1:  # re-touching the last one is harmless; anything else invalidates
		if lap_valid:
			lap_invalidated.emit()
		lap_valid = false
	return false

func checkpoints_passed() -> int:
	return _next_index
