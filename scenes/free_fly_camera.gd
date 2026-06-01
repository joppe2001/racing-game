extends Camera3D

# Debug free-fly camera. Phase 1 only — replaced by car cameras in Phase 11.
# F1 toggles capture; WASD/QE moves; Shift boosts; mouse looks.

@export var move_speed: float = 12.0
@export var boost_multiplier: float = 4.0
@export var mouse_sensitivity: float = 0.0025

var _active: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0

func _ready() -> void:
	_yaw = rotation.y
	_pitch = rotation.x

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("free_cam_toggle"):
		_set_active(not _active)
		return
	if _active and event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		_yaw -= motion.relative.x * mouse_sensitivity
		_pitch -= motion.relative.y * mouse_sensitivity
		_pitch = clamp(_pitch, -PI * 0.5 + 0.01, PI * 0.5 - 0.01)
		rotation = Vector3(_pitch, _yaw, 0.0)

func _set_active(active: bool) -> void:
	_active = active
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if active else Input.MOUSE_MODE_VISIBLE

func _process(delta: float) -> void:
	if not _active:
		return
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): dir.z -= 1.0
	if Input.is_key_pressed(KEY_S): dir.z += 1.0
	if Input.is_key_pressed(KEY_A): dir.x -= 1.0
	if Input.is_key_pressed(KEY_D): dir.x += 1.0
	if Input.is_key_pressed(KEY_Q): dir.y -= 1.0
	if Input.is_key_pressed(KEY_E): dir.y += 1.0
	if dir == Vector3.ZERO:
		return
	var speed := move_speed
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= boost_multiplier
	var b := transform.basis
	position += (b.x * dir.x + b.y * dir.y + b.z * dir.z) * speed * delta
