extends Node3D

# Boost-pad testbench: full throttle down a straight, driving over a Normal, then Super, then Ultra
# turbo pad. For each pad it logs the speed when the boost arms and the peak speed during that boost
# window — the per-pad gain should rank Normal < Super < Ultra, and all three pads must actually
# trigger. Validates the whole chain: Area3D detects the car body -> apply_boost_level -> speed gain.

@export var test_max_seconds: float = 30.0

var _car: Car
var _cam: Camera3D
var _t: float = 0.0
var _was_boosting: bool = false
var _hit: int = 0            # pads armed so far
var _trigger_kmh: float = 0.0
var _peak_kmh: float = 0.0
var _results: Array = []     # [{trigger, peak, delta}] per pad
var _done: bool = false

func _ready() -> void:
	_car = $Car as Car
	_cam = get_node_or_null("ChaseCamera") as Camera3D
	await get_tree().physics_frame
	_car.set_inputs(1.0, 0.0, 0.0, 0.0)  # full throttle, straight

func _process(_d: float) -> void:
	if _cam == null or _car == null:
		return
	var p := _car.global_position
	_cam.global_position = p + Vector3(0.0, 8.0, 16.0)
	_cam.look_at(p + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _physics_process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var fwd := -_car.global_transform.basis.z
	var kmh: float = _car.linear_velocity.dot(fwd) * 3.6
	var boosting := _car.is_boosting()
	if boosting and not _was_boosting:
		_hit += 1
		_trigger_kmh = kmh
		_peak_kmh = kmh
		print("pad #%d armed at %.0f km/h (t=%.2fs)" % [_hit, kmh, _t])
	if boosting:
		_peak_kmh = maxf(_peak_kmh, kmh)
	if (not boosting) and _was_boosting:
		var d := _peak_kmh - _trigger_kmh
		_results.append({"trigger": _trigger_kmh, "peak": _peak_kmh, "delta": d})
		print("pad #%d boost ended: peak %.0f km/h (+%.0f)" % [_hit, _peak_kmh, d])
	_was_boosting = boosting
	if _hit >= 3 and not boosting and _results.size() >= 3:
		_finish()
	if _t > test_max_seconds:
		_finish()

func _finish() -> void:
	if _done:
		return
	_done = true
	print("--- BOOST PAD TESTBENCH RESULTS ---")
	print("pads triggered: %d / 3" % _hit)
	var names := ["Normal", "Super", "Ultra"]
	for i in _results.size():
		var r = _results[i]
		var nm: String = names[i] if i < names.size() else "?"
		print("%-7s pad: trigger=%.0f km/h  peak=%.0f km/h  gain=+%.0f km/h" % [nm, r.trigger, r.peak, r.delta])
	var ranked: bool = _results.size() >= 3 and _results[0].delta < _results[1].delta and _results[1].delta < _results[2].delta
	print("all three fired: %s" % ("PASS" if _hit >= 3 else "FAIL"))
	print("gain ranking Normal<Super<Ultra: %s" % ("PASS" if ranked else "CHECK"))
	get_tree().quit()
