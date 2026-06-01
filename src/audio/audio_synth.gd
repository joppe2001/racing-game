class_name AudioSynth extends RefCounted

# Phase 12: procedural placeholder audio. No .ogg assets in the repo yet, so engine layers
# and noise beds are synthesized into looping AudioStreamWAVs at load time. Swap in real
# samples later by assigning .ogg streams to the players in car_audio.gd.

const MIX_RATE := 22050

static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = samples.size()
	w.data = bytes
	return w

# Harmonic engine layer. An integer number of cycles makes the loop seamless; brightness
# weights the upper harmonics (idle = dull, high = buzzy).
static func engine_layer(base_freq: float, brightness: float) -> AudioStreamWAV:
	var cycles := 30
	var n := int(round(float(MIX_RATE) / base_freq * cycles))
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var phase := float(i) / float(MIX_RATE) * base_freq
		var v := 0.0
		for h in range(1, 5):  # fewer harmonics → less buzz
			v += pow(brightness, float(h - 1)) * sin(TAU * phase * float(h)) / float(h)
		samples[i] = v * 0.12
	return _wav(samples)

# One-pole low-passed noise loop. alpha (0..1): low = smooth (wind), high = bright (screech).
# The wrap is crossfaded so the loop point doesn't click.
static func noise_loop(alpha: float, duration: float) -> AudioStreamWAV:
	var n := int(float(MIX_RATE) * duration)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var y := 0.0
	for i in n:
		var x := randf() * 2.0 - 1.0
		y += alpha * (x - y)
		samples[i] = y
	var peak := 0.0
	for i in n:
		peak = maxf(peak, absf(samples[i]))
	if peak > 0.0001:
		for i in n:
			samples[i] = samples[i] / peak
	var cf := mini(n / 8, 1024)
	for i in cf:
		samples[i] = lerpf(samples[n - cf + i], samples[i], float(i) / float(cf))
	return _wav(samples)
