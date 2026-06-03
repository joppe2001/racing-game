extends Node3D

# Renders the car to a PNG so we can verify materials/wheels without the editor.
# Run NON-headless: Godot --path . res://tools/shoot.tscn
# Toggle the livery test with apply_skin.

@export var apply_skin: bool = false  # the car paints itself via CarCosmetics now
@export var settle_frames: int = 80
@export var out_name: String = "_shot.png"

var _f: int = 0

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	get_window().size = Vector2i(1280, 720)
	var cam := $Camera3D as Camera3D
	if apply_skin:
		_apply_skin($Car)
	# `-- <steer_deg>` forces a steer+spin pose and frames a front-wheel close-up.
	var args := OS.get_cmdline_user_args()
	var steer_deg := float(args[0]) if args.size() > 0 else 0.0
	if steer_deg != 0.0:
		var cos := $Car.get_node_or_null("CarCosmetics")
		if cos != null:
			cos.set("test_force", true)
			cos.set("test_steer_deg", steer_deg)
			cos.set("test_spin_deg", 40.0)
		cam.look_at_from_position(Vector3(2.7, 0.95, -4.1), Vector3(0.75, 0.25, -1.75), Vector3.UP)
	else:
		cam.look_at_from_position(Vector3(4.6, 1.15, -6.0), Vector3(0.0, 0.5, -0.2), Vector3.UP)
	cam.current = true

func _apply_skin(root: Node) -> void:
	var skin := load("res://assets/models/textures/pink_EXT_Skin_1.png") as Texture2D
	if skin == null:
		push_error("skin texture failed to load")
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = skin
	mat.metallic = 0.0
	mat.roughness = 0.45
	# Body UV1 V lives in [1,2]; flip V onto the [0,1] atlas (V' = 2 - V).
	mat.uv1_scale = Vector3(1.0, -1.0, 1.0)
	mat.uv1_offset = Vector3(0.0, 2.0, 0.0)
	var n := _paint(root, "EXT_Carpaint_Inst", mat)
	print("painted %d carpaint surface(s)" % n)

func _paint(node: Node, mat_name: String, mat: Material) -> int:
	var count := 0
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in mi.mesh.get_surface_count():
				var m := mi.get_active_material(s)
				if m != null and m.resource_name == mat_name:
					mi.set_surface_override_material(s, mat)
					count += 1
	for c in node.get_children():
		count += _paint(c, mat_name, mat)
	return count

func _process(_d: float) -> void:
	_f += 1
	if _f == settle_frames:
		var img := get_viewport().get_texture().get_image()
		var p := ProjectSettings.globalize_path("res://tools/" + out_name)
		img.save_png(p)
		print("SHOT: ", p)
		get_tree().quit()
