extends Node
## Lightweight procedural SFX (16-bit PCM, no audio files). Web-safe.
## Respects a simple mute toggle stored in user://sfx.cfg.

const MIX_RATE := 22050
const PATH := "user://sfx.cfg"

var muted := false
var _players: Array[AudioStreamPlayer] = []


func _ready() -> void:
	_load_muted()


func set_muted(value: bool) -> void:
	muted = value
	_save_muted()
	if muted:
		for p in _players:
			if p and is_instance_valid(p) and p.playing:
				p.stop()


func toggle_muted() -> bool:
	set_muted(not muted)
	return muted


func play(kind: String) -> void:
	if muted:
		return
	var samples: PackedFloat32Array
	var volume := -6.0
	match kind:
		"spawn":
			samples = _spawn()
			volume = -8.0
		"pickup":
			samples = _pickup()
			volume = -7.0
		"shapeshift":
			samples = _shapeshift()
			volume = -8.0
		"death":
			samples = _death()
			volume = -5.0
		"explosion":
			samples = _explosion()
			volume = -4.0
		"atm":
			samples = _atm()
			volume = -6.0
		"stageup":
			samples = _stageup()
			volume = -7.0
		"stunt":
			samples = _stageup()
			volume = -8.0
		"error":
			samples = _error()
			volume = -8.0
		"deposit":
			samples = _deposit()
			volume = -5.0
		"blastoff":
			samples = _blastoff()
			volume = -4.0
		_:
			return
	_play_samples(samples, volume)


func _play_samples(samples: PackedFloat32Array, volume_db: float) -> void:
	if samples.is_empty():
		return
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var s := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, s)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	var player := AudioStreamPlayer.new()
	player.volume_db = volume_db
	player.stream = wav
	add_child(player)
	_players.append(player)
	player.finished.connect(func() -> void:
		_players.erase(player)
		if is_instance_valid(player):
			player.queue_free()
	)
	player.play()


func _env(t: float, attack: float, hold: float, release: float) -> float:
	if t < 0.0:
		return 0.0
	if t < attack:
		return t / maxf(attack, 0.0001)
	if t < attack + hold:
		return 1.0
	var u := (t - attack - hold) / maxf(release, 0.0001)
	return maxf(0.0, 1.0 - u)


func _sin(t: float, freq: float) -> float:
	return sin(t * TAU * freq)


func _sq(t: float, freq: float) -> float:
	return 1.0 if _sin(t, freq) >= 0.0 else -1.0


func _noise() -> float:
	return randf() * 2.0 - 1.0


func _alloc(seconds: float) -> PackedFloat32Array:
	var n := int(ceil(seconds * float(MIX_RATE)))
	var out := PackedFloat32Array()
	out.resize(n)
	return out


func _spawn() -> PackedFloat32Array:
	# Rising sci-fi beam plus a soft plop.
	var out := _alloc(0.42)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var f := lerpf(220.0, 980.0, clampf(t / 0.28, 0.0, 1.0))
		var beam := _sin(t, f) * 0.38 * _env(t, 0.01, 0.18, 0.16)
		var plop := _sin(t, 140.0) * 0.45 * _env(t - 0.26, 0.005, 0.03, 0.1)
		out[i] = beam + plop
	return out


func _pickup() -> PackedFloat32Array:
	# Snappy register / coin pop.
	var out := _alloc(0.22)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var a := _sin(t, 1840.0) * 0.4 * _env(t, 0.002, 0.03, 0.07)
		var b := _sin(t, 2460.0) * 0.28 * _env(t - 0.04, 0.002, 0.04, 0.08)
		var c := _sin(t, 1240.0) * 0.18 * _env(t, 0.001, 0.02, 0.05)
		out[i] = a + b + c
	return out


func _shapeshift() -> PackedFloat32Array:
	# Alien morph warble.
	var out := _alloc(0.32)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var f := 420.0 + 280.0 * sin(t * TAU * 6.0) + 180.0 * (t / 0.32)
		out[i] = _sin(t, f) * 0.4 * _env(t, 0.01, 0.14, 0.14)
		out[i] += _sin(t, f * 1.5) * 0.12 * _env(t, 0.01, 0.1, 0.12)
	return out


func _death() -> PackedFloat32Array:
	# Meaty splat + downward wah/crunch.
	var out := _alloc(0.48)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var splat := _noise() * 0.55 * _env(t, 0.001, 0.03, 0.08)
		var crunch := _sq(t, lerpf(180.0, 60.0, clampf(t / 0.2, 0.0, 1.0))) * 0.22 * _env(t, 0.002, 0.05, 0.12)
		var wah := _sin(t, lerpf(420.0, 70.0, clampf(t / 0.4, 0.0, 1.0))) * 0.4 * _env(t, 0.01, 0.12, 0.28)
		out[i] = splat + crunch + wah
	return out


func _explosion() -> PackedFloat32Array:
	# Low-end boom + crackle.
	var out := _alloc(0.7)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var boom := _sin(t, lerpf(70.0, 38.0, clampf(t / 0.35, 0.0, 1.0))) * 0.7 * _env(t, 0.004, 0.08, 0.4)
		var body := _sin(t, 48.0) * 0.25 * _env(t, 0.008, 0.1, 0.35)
		var crackle := _noise() * 0.35 * _env(t, 0.001, 0.05, 0.22)
		out[i] = boom + body + crackle
	return out


func _atm() -> PackedFloat32Array:
	# Metallic crunch + coin cascade.
	var out := _alloc(0.55)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var metal := (_sq(t, 210.0) * 0.2 + _noise() * 0.25) * _env(t, 0.001, 0.05, 0.12)
		var c1 := _sin(t, 1320.0) * 0.22 * _env(t - 0.08, 0.002, 0.04, 0.08)
		var c2 := _sin(t, 1760.0) * 0.2 * _env(t - 0.16, 0.002, 0.04, 0.09)
		var c3 := _sin(t, 2200.0) * 0.18 * _env(t - 0.24, 0.002, 0.05, 0.1)
		var c4 := _sin(t, 1480.0) * 0.14 * _env(t - 0.32, 0.002, 0.05, 0.1)
		out[i] = metal + c1 + c2 + c3 + c4
	return out


func _stageup() -> PackedFloat32Array:
	# Triumphant major chord (C-E-G) with a high sparkle.
	var out := _alloc(0.62)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var e := _env(t, 0.01, 0.22, 0.35)
		var chord := (_sin(t, 523.25) + _sin(t, 659.25) * 0.85 + _sin(t, 783.99) * 0.7) * 0.22 * e
		var sparkle := _sin(t, 1046.5) * 0.12 * _env(t, 0.01, 0.1, 0.25)
		out[i] = chord + sparkle
	return out


func _error() -> PackedFloat32Array:
	# Short low dissonant buzz.
	var out := _alloc(0.2)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var e := _env(t, 0.004, 0.07, 0.1)
		out[i] = (_sq(t, 130.0) * 0.28 + _sq(t, 146.0) * 0.2) * e
	return out


func _blastoff() -> PackedFloat32Array:
	# Longer triumphant fanfare: rising fifths into a bright major chord.
	var out := _alloc(1.15)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var e := _env(t, 0.02, 0.45, 0.45)
		var climb := 392.0 + 220.0 * clampf(t / 0.35, 0.0, 1.0)
		var bass := _sin(t, climb) * 0.18 * e
		var chord := (_sin(t, 523.25) + _sin(t, 659.25) * 0.9 + _sin(t, 783.99) * 0.75 + _sin(t, 1046.5) * 0.4) * 0.2 * e
		var sparkle := _sin(t, 1568.0) * 0.1 * _env(t, 0.05, 0.2, 0.5)
		out[i] = bass + chord + sparkle
	return out


func _deposit() -> PackedFloat32Array:
	# Same two-note chime as the original pad (880 then 1320).
	var out := _alloc(0.5)
	for i in out.size():
		var t := float(i) / float(MIX_RATE)
		var freq := 880.0 if t < 0.12 else 1320.0
		var env := 1.0
		if t < 0.02:
			env = t / 0.02
		elif t > 0.12 and t < 0.14:
			env = (0.14 - t) / 0.02
		elif t >= 0.14:
			env = maxf(0.0, 1.0 - (t - 0.14) / 0.28)
		out[i] = _sin(t, freq) * 0.35 * env
	return out


func _load_muted() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		muted = bool(cfg.get_value("audio", "muted", false))


func _save_muted() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "muted", muted)
	cfg.save(PATH)
