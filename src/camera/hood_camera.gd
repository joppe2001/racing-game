extends Camera3D

# Phase 11: hood camera — rigidly attached to the car (inherits its pitch/roll for a
# planted cockpit feel), with a slight vertical bob driven by average suspension travel.

@export var offset: Vector3 = Vector3(0.0, 1.15, -0.2)  # just above the COM, near the windscreen
@export var bob_scale: float = 0.6
@export var base_fov: float = 75.0

var _target: Node3D

func set_target(t: Node3D) -> void:
	_target = t

func _process(_delta: float) -> void:
	if _target == null:
		return
	var bob := 0.0
	if _target.has_method("avg_suspension_compression"):
		bob = _target.avg_suspension_compression() * bob_scale
	# Compression > rest pushes the body down toward the wheels → drop the cam slightly.
	var local := offset - Vector3(0.0, bob, 0.0)
	global_transform = _target.global_transform * Transform3D(Basis(), local)
	fov = base_fov
