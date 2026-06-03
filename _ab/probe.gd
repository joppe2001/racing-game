extends SceneTree

# Standalone probe: print the valid values for the 3D physics-engine project setting
# and the currently-active one. Run headless:
#   Godot --headless --path . --script res://_ab/probe.gd

func _initialize() -> void:
	var hint := "<no hint found>"
	for p in ProjectSettings.get_property_list():
		if p.get("name", "") == "physics/3d/physics_engine":
			hint = str(p.get("hint_string", "<empty>"))
	print("PHYSICS_ENGINE_HINT=", hint)
	print("PHYSICS_ENGINE_CURRENT=", ProjectSettings.get_setting("physics/3d/physics_engine", "<unset>"))
	print("GODOT_VERSION=", Engine.get_version_info().get("string", "?"))
	quit()
