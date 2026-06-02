extends Node3D

# Phase 16: tire smoke. One CPUParticles3D per wheel, repositioned to that wheel's contact
# point each tick and emitting while the wheel skids (drift / lock-up / wheelspin). World-space
# (local_coords = false) so the puffs hang in the air as the car drives on, like the skid-mark
# ribbon. Soft round billowing puffs that grow and fade. Reads car.wheels().

@export var car_path: NodePath
@export var skid_threshold: float = 0.22   # skid_amount above which a wheel smokes
@export var amount_per_wheel: int = 20
@export var lift: float = 0.15             # spawn just above the contact patch

var _wheels: Array = []
var _emitters: Array[CPUParticles3D] = []

func _ready() -> void:
	var car := get_node_or_null(car_path)
	if car != null and car.has_method("wheels"):
		_wheels = car.wheels()
	var puff := _puff_mesh()
	for _i in _wheels.size():
		var p := CPUParticles3D.new()
		p.local_coords = false      # puffs stay in world space as the car drives on
		p.emitting = false
		p.amount = amount_per_wheel
		p.lifetime = 1.1
		p.mesh = puff
		p.direction = Vector3.UP
		p.spread = 35.0
		p.gravity = Vector3(0.0, 1.0, 0.0)   # smoke billows upward
		p.initial_velocity_min = 0.8
		p.initial_velocity_max = 2.0
		p.damping_min = 1.0
		p.damping_max = 2.0
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.1
		var sc := Curve.new()
		sc.add_point(Vector2(0.0, 0.3))
		sc.add_point(Vector2(1.0, 1.6))      # puffs grow as they rise
		p.scale_amount_curve = sc
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.82, 0.82, 0.85, 0.55))
		ramp.set_color(1, Color(0.82, 0.82, 0.85, 0.0))  # fade out over life
		p.color_ramp = ramp
		add_child(p)
		_emitters.append(p)

func _physics_process(_delta: float) -> void:
	for i in _wheels.size():
		var w: Object = _wheels[i]
		var p := _emitters[i]
		var on: bool = w.is_grounded() and w.skid_amount() > skid_threshold
		if on:
			p.global_position = w.contact_point() + Vector3.UP * lift
		p.emitting = on

func _puff_mesh() -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.7, 0.7)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true   # CPUParticles per-particle colour/alpha
	mat.albedo_texture = _puff_texture()
	mesh.material = mat
	return mesh

func _puff_texture() -> Texture2D:
	# Soft round puff: radial white centre → transparent edge.
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 64
	tex.height = 64
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 1.0)
	return tex
