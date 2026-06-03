extends Node3D

# In-game top-down TRACK EDITOR. No 3D-camera wrestling, no Bézier handles:
#   • Left-click empty ground  → add a track point (inserted into the loop near where you clicked)
#   • Left-drag a yellow dot    → move that point
#   • Right-click a dot         → delete it
#   • Scroll                    → zoom    • Arrow keys → pan
#   • Save button               → store the track (the playable scene loads it)
#   • Test Drive button         → save + jump into the car on your track
# The smooth road rebuilds live after every edit (Catmull-Rom through the points).

@export var track_path: NodePath
@export var camera_path: NodePath
@export var grab_radius: float = 8.0     # metres around a dot you can grab/delete it
@export var pan_speed: float = 1.0

var _track: Path3D
var _cam: Camera3D
var _markers: Node3D
var _drag_idx: int = -1
# Placement mode: 0=POINTS, 1=RAMPS, 2=BOOST Normal, 3=BOOST Super, 4=BOOST Ultra.
# Boost modes 2..4 map to a tier via (_place_mode - 2).
var _place_mode: int = 0
var _mode_btn: Button
var _marker_mesh: SphereMesh
var _mat: StandardMaterial3D

const MODE_LABELS := [
	"Mode: POINTS",
	"Mode: RAMPS (click=jump)",
	"Mode: BOOST · Normal",
	"Mode: BOOST · Super",
	"Mode: BOOST · Ultra",
]

func _ready() -> void:
	_track = get_node_or_null(track_path) as Path3D
	_cam = get_node_or_null(camera_path) as Camera3D
	if _cam != null:
		# Force the top-down ortho rig in code, so a stray editor save of the camera node can't
		# break the view (which leaves you staring at grey sky).
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.size = 460.0
		_cam.far = 4000.0
		_cam.global_position = Vector3(0.0, 300.0, 0.0)
		_cam.look_at(Vector3.ZERO, Vector3(0.0, 0.0, -1.0))
		_cam.make_current()
	_marker_mesh = SphereMesh.new()
	_marker_mesh.radius = 2.4
	_marker_mesh.height = 4.8
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(1.0, 0.82, 0.1)
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_markers = Node3D.new()
	add_child(_markers)
	_build_ui()
	_refresh_markers()

# --- input --------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var w := _ground(mb.position)
				if _place_mode == 1:
					_track.call("add_ramp", w)
				elif _place_mode >= 2:
						_track.call("add_boost", w, _place_mode - 2)
				else:
					var idx := _nearest(w)
					if idx >= 0:
						_drag_idx = idx
					else:
						_add_point(w)
			else:
				_drag_idx = -1
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var w := _ground(mb.position)
			if _place_mode == 1:
				_track.call("remove_ramp_near", w)
			elif _place_mode >= 2:
				_track.call("remove_boost_near", w)
			else:
				var idx := _nearest(w)
				if idx >= 0:
					_delete_point(idx)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom(-1.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom(1.0)
	elif event is InputEventMouseMotion and _drag_idx >= 0:
		_move_point(_drag_idx, _ground((event as InputEventMouseMotion).position))

func _process(delta: float) -> void:
	if _cam == null:
		return
	var pan := Vector3.ZERO
	if Input.is_key_pressed(KEY_UP): pan.z -= 1.0
	if Input.is_key_pressed(KEY_DOWN): pan.z += 1.0
	if Input.is_key_pressed(KEY_LEFT): pan.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT): pan.x += 1.0
	if pan != Vector3.ZERO:
		_cam.global_position += pan.normalized() * _cam.size * delta * pan_speed

func _zoom(dir: float) -> void:
	if _cam != null:
		_cam.size = clampf(_cam.size + dir * _cam.size * 0.12, 40.0, 1400.0)

# --- editing ------------------------------------------------------------------
func _ground(screen: Vector2) -> Vector3:
	if _cam == null:
		return Vector3.ZERO
	var from := _cam.project_ray_origin(screen)
	var dir := _cam.project_ray_normal(screen)
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(from, dir)
	return hit if hit != null else Vector3.ZERO

func _nearest(w: Vector3) -> int:
	if _track == null or _track.curve == null:
		return -1
	var best := -1
	var bd := grab_radius * grab_radius
	for i in _track.curve.point_count:
		var p := _track.curve.get_point_position(i)
		var d := Vector2(p.x - w.x, p.z - w.z).length_squared()
		if d < bd:
			bd = d
			best = i
	return best

func _add_point(w: Vector3) -> void:
	var c := _track.curve
	if c == null:
		return
	var n := c.point_count
	var best_i := n - 1
	var bd := INF
	for i in n:
		var a := c.get_point_position(i)
		var b := c.get_point_position((i + 1) % n)
		var mid := (a + b) * 0.5
		var d := Vector2(mid.x - w.x, mid.z - w.z).length_squared()
		if d < bd:
			bd = d
			best_i = i
	c.add_point(Vector3(w.x, 0.0, w.z), Vector3.ZERO, Vector3.ZERO, best_i + 1)
	_apply()

func _move_point(i: int, w: Vector3) -> void:
	_track.curve.set_point_position(i, Vector3(w.x, 0.0, w.z))
	_apply()

func _delete_point(i: int) -> void:
	if _track.curve.point_count <= 4:
		return
	_track.curve.remove_point(i)
	_apply()

func _apply() -> void:
	_track.call("rebuild")
	_refresh_markers()

func _refresh_markers() -> void:
	for c in _markers.get_children():
		c.free()
	if _track == null or _track.curve == null:
		return
	for i in _track.curve.point_count:
		var m := MeshInstance3D.new()
		m.mesh = _marker_mesh
		m.material_override = _mat
		m.position = _track.curve.get_point_position(i) + Vector3.UP * 1.5
		_markers.add_child(m)

# --- UI / actions -------------------------------------------------------------
func _build_ui() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	var box := VBoxContainer.new()
	box.position = Vector2(18, 18)
	ui.add_child(box)
	var help := Label.new()
	help.text = "TRACK EDITOR\nLeft-click: add (point / ramp / boost)\nDrag a dot: move   Right-click: delete\nMode button cycles points > ramps > boost tiers\nScroll: zoom   Arrows: pan"
	box.add_child(help)
	_mode_btn = Button.new()
	_mode_btn.text = MODE_LABELS[_place_mode]
	_mode_btn.custom_minimum_size = Vector2(220, 34)
	_mode_btn.pressed.connect(_cycle_mode)
	box.add_child(_mode_btn)
	_add_button(box, "Save", _save_track)
	_add_button(box, "Test Drive  >", _test_drive)
	_add_button(box, "Reset", _reset_track)

func _cycle_mode() -> void:
	_place_mode = (_place_mode + 1) % MODE_LABELS.size()
	_mode_btn.text = MODE_LABELS[_place_mode]

func _add_button(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 34)
	b.pressed.connect(cb)
	parent.add_child(b)

func _save_track() -> void:
	_track.call("save_curve")
	_track.call("save_ramps")
	_track.call("save_boosts")

func _test_drive() -> void:
	_track.call("save_curve")
	_track.call("save_ramps")
	_track.call("save_boosts")
	get_tree().change_scene_to_file("res://scenes/tracks/track_path.tscn")

func _reset_track() -> void:
	_track.call("_make_default_curve")
	_apply()
