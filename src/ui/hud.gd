extends CanvasLayer

# Phase 17: reads the car (speed / rpm / gear) and the track's LapTimer (current / best /
# last) each frame and updates the on-screen widgets. Glanceable, non-intrusive.

@export var car_path: NodePath
@export var track_path: NodePath

var _car: Node
var _track: Node

@onready var _speed: Label = $Speed
@onready var _gear: Label = $Tacho/Gear
@onready var _tacho: Control = $Tacho
@onready var _cur: Label = $Timer/Current
@onready var _best: Label = $Timer/Best
@onready var _last: Label = $Timer/Last

func _ready() -> void:
	_car = get_node_or_null(car_path)
	_track = get_node_or_null(track_path)

func _process(_delta: float) -> void:
	if _car == null or not _car.has_method("engine_rpm"):
		return
	_speed.text = "%d\nKM/H" % int(round(_car.linear_velocity.length() * 3.6))
	_gear.text = _gear_label(_car.current_gear())
	_tacho.set_rpm(_car.engine_rpm(), _car.redline())
	if _track != null and _track.has_method("lap_timer"):
		var lt = _track.lap_timer()
		if lt != null:
			_cur.text = _fmt(lt.current_time)
			_best.text = "BEST  " + _fmt(lt.best_time)
			_last.text = "LAST  " + _fmt(lt.last_time)

func _gear_label(g: int) -> String:
	if g < 0:
		return "R"
	if g == 0:
		return "N"
	return str(g)

func _fmt(t: float) -> String:
	if t < 0.0:
		return "--:--.---"
	var m := int(t / 60.0)
	var s := t - float(m) * 60.0
	return "%d:%06.3f" % [m, s]
