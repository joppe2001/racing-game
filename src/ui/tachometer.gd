extends Control

# Phase 17: circular RPM gauge — a 270° arc with a redline zone and a needle. Driven by
# set_rpm() from the HUD each frame; redraws on change.

const START_DEG := 135.0   # sweep start (bottom-left)
const SWEEP_DEG := 270.0    # total sweep, clockwise to bottom-right
const REDLINE_FRAC := 0.88  # fraction of the sweep that turns red

var _rpm: float = 0.0
var _redline: float = 7500.0

func set_rpm(rpm: float, redline: float) -> void:
	_rpm = rpm
	_redline = maxf(redline, 1.0)
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.46
	var start := deg_to_rad(START_DEG)
	var end := deg_to_rad(START_DEG + SWEEP_DEG)
	var red_start := deg_to_rad(START_DEG + SWEEP_DEG * REDLINE_FRAC)
	# Track background, then the redline zone on top of its tail.
	draw_arc(center, radius, start, end, 64, Color(0.18, 0.18, 0.2, 0.9), 10.0, true)
	draw_arc(center, radius, red_start, end, 16, Color(0.85, 0.12, 0.12, 0.95), 10.0, true)
	# Needle at the current rpm.
	var frac := clampf(_rpm / _redline, 0.0, 1.0)
	var ang := deg_to_rad(START_DEG + SWEEP_DEG * frac)
	var dir := Vector2(cos(ang), sin(ang))
	draw_line(center, center + dir * radius * 0.92, Color(0.95, 0.95, 1.0), 4.0)
	draw_circle(center, radius * 0.08, Color(0.1, 0.1, 0.12))
