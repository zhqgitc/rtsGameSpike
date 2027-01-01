class_name SoundFX
extends Node
## Procedural sound effects and subtle ambience synthesized in code at startup,
## matching the project's procedural art style with zero external assets.
## Purely presentation: simulation code never reads or waits on this node, and
## world sounds outside visible fog of war are suppressed.

const GROUP := &"sound_fx"
const SAMPLE_RATE := 22050
const WORLD_POOL_SIZE := 16
const UI_POOL_SIZE := 6

## Per-sound minimum gap in milliseconds to avoid clipping during big fights.
const COOLDOWNS_MS := {
	&"chainsaw_cut": 180,
	&"chainsaw_rev": 450,
	&"rifle": 70,
	&"melee": 90,
	&"hit": 65,
	&"death": 110,
	&"panic": 400,
	&"build_complete": 250,
	&"collapse": 300,
	&"ui_click": 40,
	&"ui_order": 50,
	&"ui_attack_order": 60,
	&"ui_error": 120,
}

var muted: bool = false

var _headless: bool = false
var _streams: Dictionary = {} ## StringName -> AudioStreamWAV
var _world_pool: Array[AudioStreamPlayer3D] = []
var _ui_pool: Array[AudioStreamPlayer] = []
var _ambient: AudioStreamPlayer
var _world_cursor: int = 0
var _ui_cursor: int = 0
var _last_played_ms: Dictionary = {}
var _pitch_rng := RandomNumberGenerator.new()


static func find(tree: SceneTree) -> SoundFX:
	return tree.get_first_node_in_group(GROUP) as SoundFX


func _ready() -> void:
	add_to_group(GROUP)
	_headless = DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy"
	_pitch_rng.seed = 42
	_build_streams()
	_build_pools()


func toggle_mute() -> bool:
	muted = not muted
	if _ambient != null:
		_ambient.stream_paused = muted
	return muted


func has_sound(sound_id: StringName) -> bool:
	return _streams.has(sound_id)


func stream_names() -> Array:
	return _streams.keys()


func start_ambience() -> void:
	if _headless or _ambient == null or _ambient.playing:
		return
	_ambient.stream = _streams.get(&"ambient_wind")
	_ambient.volume_db = -24.0
	_ambient.stream_paused = muted
	_ambient.play()


## Positional sound effect in the 3D world (suppressed if muted, headless, or fogged).
func play_world(sound_id: StringName, pos: Vector3, volume_db: float = 0.0, pitch_jitter: float = 0.08) -> void:
	if muted or _headless or not _streams.has(sound_id):
		return
	if not _can_hear(pos) or not _cooldown_ready(sound_id):
		return
	var player := _world_pool[_world_cursor]
	_world_cursor = (_world_cursor + 1) % _world_pool.size()
	player.global_position = pos
	player.stream = _streams[sound_id]
	player.volume_db = volume_db
	player.pitch_scale = 1.0 + _pitch_rng.randf_range(-pitch_jitter, pitch_jitter)
	player.play()


## Global non-positional UI or match-event sound.
func play_ui(sound_id: StringName, volume_db: float = -4.0, pitch: float = 1.0) -> void:
	if muted or _headless or not _streams.has(sound_id):
		return
	if not _cooldown_ready(sound_id):
		return
	var player := _ui_pool[_ui_cursor]
	_ui_cursor = (_ui_cursor + 1) % _ui_pool.size()
	player.stream = _streams[sound_id]
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


func _cooldown_ready(sound_id: StringName) -> bool:
	var gap := int(COOLDOWNS_MS.get(sound_id, 0))
	if gap <= 0:
		return true
	var now := Time.get_ticks_msec()
	if now - int(_last_played_ms.get(sound_id, -10000)) < gap:
		return false
	_last_played_ms[sound_id] = now
	return true


func _can_hear(pos: Vector3) -> bool:
	var fog := get_tree().get_first_node_in_group(FogOfWar.GROUP) as FogOfWar
	return fog == null or fog.is_visible_at(pos)


func _build_pools() -> void:
	for i in WORLD_POOL_SIZE:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 24.0
		p.max_distance = 100.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_world_pool.append(p)
	for i in UI_POOL_SIZE:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_ui_pool.append(p)
	_ambient = AudioStreamPlayer.new()
	add_child(_ambient)


# --- Procedural synthesis ---------------------------------------------------

func _build_streams() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	_streams[&"chainsaw_cut"] = _synth_chainsaw_cut(rng)
	_streams[&"chainsaw_rev"] = _synth_chainsaw_rev(rng)
	_streams[&"rifle"] = _synth_rifle(rng)
	_streams[&"melee"] = _synth_melee(rng)
	_streams[&"hit"] = _synth_hit(rng)
	_streams[&"death"] = _synth_death(rng)
	_streams[&"panic"] = _synth_panic()
	_streams[&"build_complete"] = _synth_build_complete(rng)
	_streams[&"collapse"] = _synth_collapse(rng)
	_streams[&"ui_click"] = _synth_click()
	_streams[&"ui_order"] = _synth_ping(520.0, 680.0, 0.09, 0.35)
	_streams[&"ui_attack_order"] = _synth_double_ping()
	_streams[&"ui_error"] = _synth_error()
	_streams[&"victory"] = _synth_chord_seq([261.63, 329.63, 392.0, 523.25], 0.95, 0.45)
	_streams[&"defeat"] = _synth_chord_seq([220.0, 196.0, 174.61, 146.83], 0.95, 0.42)
	_streams[&"ambient_wind"] = _synth_wind(rng)


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v := clampi(roundi(samples[i] * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


func _saw(phase: float) -> float:
	return (phase - floorf(phase)) * 2.0 - 1.0


## 2-stroke chainsaw biting through targets: modulated sawtooth + grit noise.
func _synth_chainsaw_cut(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.42)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var env := minf(1.0, t / 0.025) * pow(1.0 - t / 0.42, 0.65)
		var freq := lerpf(95.0, 138.0, minf(1.0, t * 5.0)) + sin(t * TAU * 36.0) * 14.0
		phase += freq / float(SAMPLE_RATE)
		var buzz := _saw(phase) * 0.45 + _saw(phase * 2.01) * 0.25
		var pulse := 0.65 + 0.35 * sin(t * TAU * 36.0)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.38)
		s[i] = clampf((buzz * pulse + lp * 0.42) * env * 0.85, -1.0, 1.0)
	return _make_wav(s)


## Revving chainsaw throttle sweep (spawn & attack orders).
func _synth_chainsaw_rev(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.65)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var norm := t / 0.65
		var freq := 75.0 + 105.0 * sin(norm * PI) * sin(norm * PI) + sin(t * TAU * 28.0) * 10.0
		var env := minf(1.0, t / 0.04) * pow(1.0 - norm, 0.5)
		phase += freq / float(SAMPLE_RATE)
		var motor := _saw(phase) * 0.5 + sin(phase * TAU) * 0.25
		var chug := 0.6 + 0.4 * sin(t * TAU * 28.0)
		var grit := rng.randf_range(-1.0, 1.0) * 0.18
		s[i] = clampf((motor * chug + grit) * env * 0.8, -1.0, 1.0)
	return _make_wav(s)


func _synth_rifle(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.16)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var crack := exp(-t * 42.0) * rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.15)
		var tail := exp(-t * 18.0) * lp * 0.65
		var freq := lerpf(190.0, 58.0, minf(1.0, t / 0.08))
		phase += freq / float(SAMPLE_RATE)
		var thump := exp(-t * 28.0) * sin(phase * TAU) * 0.6
		s[i] = clampf((crack * 0.7 + tail + thump) * 0.75, -1.0, 1.0)
	return _make_wav(s)


func _synth_melee(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.14)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.22)
		var whoosh := sin(minf(1.0, t / 0.14) * PI) * lp * 0.45
		phase += lerpf(140.0, 55.0, t / 0.14) / float(SAMPLE_RATE)
		var thud := exp(-t * 32.0) * sin(phase * TAU) * 0.45
		s[i] = clampf(whoosh + thud, -1.0, 1.0)
	return _make_wav(s)


func _synth_hit(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.09)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		phase += lerpf(210.0, 80.0, t / 0.09) / float(SAMPLE_RATE)
		var env := exp(-t * 45.0)
		s[i] = clampf((sin(phase * TAU) * 0.6 + rng.randf_range(-1.0, 1.0) * 0.25) * env, -1.0, 1.0)
	return _make_wav(s)


func _synth_death(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.24)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		phase += lerpf(120.0, 42.0, t / 0.24) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.12)
		var env := exp(-t * 14.0)
		s[i] = clampf((sin(phase * TAU) * 0.55 + lp * 0.3) * env, -1.0, 1.0)
	return _make_wav(s)


func _synth_panic() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.22)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var freq := lerpf(640.0, 310.0, t / 0.22) + sin(t * TAU * 18.0) * 20.0
		phase += freq / float(SAMPLE_RATE)
		var env := minf(1.0, t / 0.02) * exp(-t * 10.0)
		s[i] = sin(phase * TAU) * env * 0.35
	return _make_wav(s)


func _synth_build_complete(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.42)
	var s := PackedFloat32Array()
	s.resize(n)
	var p1 := 0.0
	var p2 := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var tap := exp(-t * 50.0) * rng.randf_range(-1.0, 1.0) * 0.35
		p1 += 440.0 / float(SAMPLE_RATE)
		p2 += 659.25 / float(SAMPLE_RATE)
		var c1 := sin(p1 * TAU) * exp(-t * 8.0) * 0.35
		var c2 := sin(p2 * TAU) * exp(-maxf(0.0, t - 0.1) * 7.0) * (0.35 if t >= 0.1 else 0.0)
		s[i] = clampf(tap + c1 + c2, -1.0, 1.0)
	return _make_wav(s)


func _synth_collapse(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.85)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	var lp := 0.0
	var crack_lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var env := minf(1.0, t / 0.03) * pow(1.0 - t / 0.85, 1.35)
		phase += lerpf(62.0, 28.0, t / 0.85) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.08)
		crack_lp = lerpf(crack_lp, rng.randf_range(-1.0, 1.0), 0.45)
		var crumble := lp * 0.7 + crack_lp * (0.28 if rng.randf() < 0.12 else 0.08)
		s[i] = clampf((sin(phase * TAU) * 0.65 + crumble) * env * 0.9, -1.0, 1.0)
	return _make_wav(s)


func _synth_click() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.04)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		phase += 980.0 / float(SAMPLE_RATE)
		s[i] = sin(phase * TAU) * exp(-t * 95.0) * 0.38
	return _make_wav(s)


func _synth_ping(f0: float, f1: float, duration: float, gain: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		phase += lerpf(f0, f1, t / duration) / float(SAMPLE_RATE)
		var env := minf(1.0, t / 0.008) * exp(-t * 24.0)
		s[i] = sin(phase * TAU) * env * gain
	return _make_wav(s)


func _synth_double_ping() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.12)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var local := t if t < 0.055 else t - 0.055
		var freq := 620.0 if t < 0.055 else 820.0
		phase += freq / float(SAMPLE_RATE)
		var env := minf(1.0, local / 0.005) * exp(-local * 40.0)
		s[i] = sin(phase * TAU) * env * 0.32
	return _make_wav(s)


func _synth_error() -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 0.16)
	var s := PackedFloat32Array()
	s.resize(n)
	var p1 := 0.0
	var p2 := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		p1 += 185.0 / float(SAMPLE_RATE)
		p2 += 242.0 / float(SAMPLE_RATE)
		var env := exp(-t * 14.0)
		s[i] = (_saw(p1) * 0.25 + _saw(p2) * 0.2) * env
	return _make_wav(s)


func _synth_chord_seq(freqs: Array, duration: float, gain: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	var step := duration / float(freqs.size())
	var phases: Array[float] = []
	phases.resize(freqs.size())
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var sample := 0.0
		for j in freqs.size():
			var start := j * step * 0.65
			if t >= start:
				var dt := t - start
				phases[j] += float(freqs[j]) / float(SAMPLE_RATE)
				sample += (sin(phases[j] * TAU) * 0.7 + _saw(phases[j]) * 0.12) * exp(-dt * 2.8)
		s[i] = clampf(sample * gain / float(freqs.size()) * 2.0, -1.0, 1.0)
	return _make_wav(s)


func _synth_wind(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * 3.0)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var swell := 0.65 + 0.35 * sin(t * TAU / 3.0)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.03)
		s[i] = lp * swell * 0.55
	# Smooth loop seam over the last 0.1 s.
	var fade := int(SAMPLE_RATE * 0.1)
	for i in fade:
		var k := float(i) / float(fade)
		s[n - fade + i] = lerpf(s[n - fade + i], s[i], k)
	return _make_wav(s, true)
