class_name StartFinish extends Area3D

# Phase 13: the start/finish line. Emits when the car crosses; the track forwards it to
# LapTimer.cross_start_finish() (first crossing starts timing, later ones close laps).

signal crossed()

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if body is Car:
		crossed.emit()
