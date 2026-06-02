extends CanvasLayer

# Phase 16: screen-space "sense of speed" post-FX. A full-screen ColorRect samples the rendered
# frame and runs speed_fx.gdshader (radial zoom-blur + chromatic aberration + faint speed-line
# streaks). Intensity ramps from 0 at fx_start_speed to 1 at fx_full_speed, so it's an identity
# passthrough at low speed and builds toward top speed. Reads the car's speed each frame.
#
# layer = 0 so it draws over the 3D scene but UNDER the HUD (CanvasLayer at the default layer 1),
# keeping the HUD crisp.

@export var car_path: NodePath
@export var fx_start_speed: float = 33.0   # m/s (~120 km/h): FX begin to show
@export var fx_full_speed: float = 67.0    # m/s (~240 km/h): FX at full strength
@export var smoothing: float = 6.0         # rate /s the intensity eases toward its target
@export var enabled: bool = true

var _car: Node
var _mat: ShaderMaterial
var _rect: ColorRect
var _intensity: float = 0.0

func _ready() -> void:
	_car = get_node_or_null(car_path)
	layer = 0
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://src/fx/speed_fx.gdshader")
	_rect.material = _mat
	_rect.visible = false   # only shown once the FX actually engages (see _process)
	add_child(_rect)

func _process(delta: float) -> void:
	if not enabled or _car == null or _mat == null:
		return
	var speed: float = _car.linear_velocity.length() if _car is RigidBody3D else 0.0
	var target := clampf((speed - fx_start_speed) / maxf(fx_full_speed - fx_start_speed, 1.0), 0.0, 1.0)
	_intensity = lerpf(_intensity, target, 1.0 - exp(-smoothing * delta))
	# Only draw the full-screen pass when the FX is actually active — at low speed the overlay is
	# hidden entirely, so normal driving is never touched by it.
	if _rect != null:
		_rect.visible = _intensity > 0.005
	_mat.set_shader_parameter("intensity", _intensity)
