extends Node3D

# Phase 12: the car's voice. Child of the Car node; reads its state each frame and drives:
#   - engine: 3 synthesized layers crossfaded by RPM (idle <2000, mid ~3500, high >5000)
#             and pitched lerp(0.85, 1.3) by rpm/redline,
#   - tires:  one screech-noise player per wheel, volume = wheel skid_amount, pitch by speed,
#   - wind:   low-passed noise, volume = (speed/ref)^1.5,
#   - surface: per-surface noise bed swapped on the wheel's surface, gated above 5 m/s.
# Looking back (C) ducks the engine for a soft muffle (full bus low-pass deferred).
# Streams are procedural placeholders (AudioSynth) — assign real .ogg here to upgrade.

const TOP_SPEED_REF := 75.0  # m/s, reference for speed-based ramps
const SILENT_DB := -60.0

@export_range(0.0, 2.0) var master_gain: float = 0.7  # global level; raise/lower to taste

var _car: Node
var _engine: Array[AudioStreamPlayer3D] = []  # idle, mid, high
var _tires: Array[AudioStreamPlayer3D] = []
var _wind: AudioStreamPlayer3D
var _surface: AudioStreamPlayer3D
var _surface_streams: Dictionary = {}
var _surface_pitch: Dictionary = {}
var _surface_loud: Dictionary = {}
var _current_surface: int = -1

func _ready() -> void:
	_car = get_parent()
	_setup_engine()
	_setup_tires()
	_setup_wind()
	_setup_surface()

func _process(_delta: float) -> void:
	if _car == null or not _car.has_method("engine_rpm"):
		return
	var speed: float = _car.linear_velocity.length()
	_update_engine(_car.engine_rpm(), _car.redline())
	_update_tires(_car.wheels(), speed)
	_update_wind(speed)
	_update_surface(_car.wheels(), speed)

# --- Engine -------------------------------------------------------------------
func _setup_engine() -> void:
	var layers := [
		_stream("res://assets/audio/engine/rpm_low.ogg", AudioSynth.engine_layer(58.0, 0.25)),
		_stream("res://assets/audio/engine/rpm_mid.ogg", AudioSynth.engine_layer(92.0, 0.4)),
		_stream("res://assets/audio/engine/rpm_high.ogg", AudioSynth.engine_layer(132.0, 0.6)),
	]
	for layer in layers:
		_engine.append(_make_player(layer, 10.0))

func _update_engine(rpm: float, redline: float) -> void:
	var pitch := lerpf(0.8, 2.3, clampf(rpm / redline, 0.0, 1.0))  # wide sweep so one steady loop covers idle→redline
	var muffle := 0.45 if Input.is_action_pressed("look_back") else 1.0
	var weights := [
		clampf(1.0 - rpm / 2500.0, 0.0, 1.0),                          # idle
		clampf(1.0 - absf(rpm - 3500.0) / 2500.0, 0.0, 1.0),           # mid hump
		clampf((rpm - 4000.0) / maxf(redline - 4000.0, 1.0), 0.0, 1.0) # high
	]
	for i in _engine.size():
		_engine[i].pitch_scale = pitch
		_set_volume(_engine[i], weights[i] * muffle * 0.6)

# --- Tires --------------------------------------------------------------------
func _setup_tires() -> void:
	var screech := _stream("res://assets/audio/tires/screech.ogg", AudioSynth.noise_loop(0.55, 0.7))
	for _i in 4:
		_tires.append(_make_player(screech, 7.0))

func _update_tires(wheels: Array, speed: float) -> void:
	var pitch := lerpf(0.9, 1.2, clampf(speed / TOP_SPEED_REF, 0.0, 1.0))
	for i in _tires.size():
		var amt: float = wheels[i].skid_amount() if i < wheels.size() else 0.0
		_tires[i].pitch_scale = pitch
		_set_volume(_tires[i], amt * 0.5)

# --- Wind ---------------------------------------------------------------------
func _setup_wind() -> void:
	_wind = _make_player(_stream("res://assets/audio/wind.ogg", AudioSynth.noise_loop(0.08, 1.0)), 9.0)

func _update_wind(speed: float) -> void:
	_set_volume(_wind, pow(clampf(speed / TOP_SPEED_REF, 0.0, 1.0), 1.5) * 0.5)

# --- Surface ------------------------------------------------------------------
func _setup_surface() -> void:
	# Distinct texture per surface: smooth high tarmac hum, low crunchy dirt rumble, mid
	# swishy grass, faint glassy ice. Loudness scales with how rough the surface is, so
	# going off-road is obviously louder and ice goes near-silent.
	_surface_streams = {
		SurfaceType.Type.ASPHALT: _stream("res://assets/audio/tires/surface_asphalt.ogg", AudioSynth.surface_bed(0.5, 0.1, 1.0)),
		SurfaceType.Type.DIRT: _stream("res://assets/audio/tires/surface_dirt.ogg", AudioSynth.surface_bed(0.18, 0.85, 1.0)),
		SurfaceType.Type.GRASS: _stream("res://assets/audio/tires/surface_grass.ogg", AudioSynth.surface_bed(0.3, 0.6, 1.0)),
		SurfaceType.Type.ICE: _stream("res://assets/audio/tires/surface_ice.ogg", AudioSynth.surface_bed(0.6, 0.05, 1.0)),
	}
	_surface_pitch = {SurfaceType.Type.ASPHALT: 1.1, SurfaceType.Type.DIRT: 0.8, SurfaceType.Type.GRASS: 1.0, SurfaceType.Type.ICE: 1.4}
	_surface_loud = {SurfaceType.Type.ASPHALT: 0.4, SurfaceType.Type.DIRT: 1.0, SurfaceType.Type.GRASS: 0.85, SurfaceType.Type.ICE: 0.15}
	_surface = _make_player(_surface_streams[SurfaceType.Type.ASPHALT], 7.0)

func _update_surface(wheels: Array, speed: float) -> void:
	var surf: int = SurfaceType.Type.ASPHALT
	for w in wheels:
		if w.is_grounded():
			surf = w._surface_type
			break
	if surf != _current_surface:
		_current_surface = surf
		_surface.stream = _surface_streams.get(surf, _surface_streams[SurfaceType.Type.ASPHALT])
		_surface.pitch_scale = _surface_pitch.get(surf, 1.0)
		_surface.play()
	var gate := clampf((speed - 4.0) / 12.0, 0.0, 1.0)  # silent below ~4 m/s
	_set_volume(_surface, gate * float(_surface_loud.get(surf, 0.5)) * 0.25)

# --- helpers ------------------------------------------------------------------
# Load a real .ogg/.wav/.mp3 from assets/ if it's there (forced to loop), else use the
# synth fallback. Drop files into assets/audio/ (see its README) to upgrade the sound.
func _stream(path: String, fallback: AudioStream) -> AudioStream:
	if not ResourceLoader.exists(path):
		return fallback
	var s: AudioStream = load(path)
	if s == null:
		return fallback
	if s is AudioStreamOggVorbis or s is AudioStreamMP3:
		s.loop = true
	elif s is AudioStreamWAV:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	return s

func _make_player(stream: AudioStream, unit_size: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = unit_size
	p.volume_db = SILENT_DB
	add_child(p)
	p.play()
	return p

func _set_volume(p: AudioStreamPlayer3D, linear: float) -> void:
	p.volume_db = linear_to_db(maxf(linear * master_gain, 0.0001))
