extends Node
## Sfx (автозагрузка): процедурные звуки без внешних файлов.
## Шумовые burst'ы и тона синтезируются в AudioStreamWAV при старте —
## так не нужны аудиофайлы, а на Android всё работает из коробки.
## На этапе 6 звуки можно заменить записанными семплами (WAV/OGG).

const RATE := 22050

var enabled: bool = true
var shot_rifle: AudioStreamWAV
var shot_shotgun: AudioStreamWAV
var shot_sniper: AudioStreamWAV
var hit_stream: AudioStreamWAV
var kill_stream: AudioStreamWAV
var sell_stream: AudioStreamWAV
var buy_stream: AudioStreamWAV
var hurt_stream: AudioStreamWAV
var ui_stream: AudioStreamWAV

var _players: Array[AudioStreamPlayer] = []
var _idx: int = 0


func _ready() -> void:
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)
	shot_rifle = _make_shot(11.0, 0.25, 130.0, 0.85)
	shot_shotgun = _make_shot(7.5, 0.45, 80.0, 1.0)
	shot_sniper = _make_shot(5.5, 0.55, 65.0, 1.0)
	hit_stream = _make_hit()
	kill_stream = _make_tone(520.0, 240.0, 0.28, 0.5, false)
	sell_stream = _make_sell()
	buy_stream = _make_tone(660.0, 990.0, 0.18, 0.45, false)
	hurt_stream = _make_tone(160.0, 65.0, 0.28, 0.55, true)
	ui_stream = _make_tone(1200.0, 900.0, 0.06, 0.35, false)


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		for p in _players:
			p.stop()


func play(stream: AudioStreamWAV, volume_db: float = -8.0, pitch: float = 1.0) -> void:
	if not enabled or stream == null or _players.is_empty():
		return
	var p := _players[_idx]
	_idx = (_idx + 1) % _players.size()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func play_shot(weapon_key: String) -> void:
	var s: AudioStreamWAV = shot_rifle
	match weapon_key:
		"shotgun":
			s = shot_shotgun
		"sniper":
			s = shot_sniper
	play(s, -4.0, randf_range(0.96, 1.05))


func play_hit() -> void:
	play(hit_stream, -10.0, randf_range(0.95, 1.08))


func play_kill() -> void:
	play(kill_stream, -8.0)


func play_sell() -> void:
	play(sell_stream, -9.0)


func play_buy() -> void:
	play(buy_stream, -9.0)


func play_hurt() -> void:
	play(hurt_stream, -7.0)


func play_ui() -> void:
	play(ui_stream, -14.0)


# -------------------------------------------------------------- синтез

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v := clampi(int(samples[i] * 32767.0), -32767, 32767)
		bytes.encode_s16(i * 2, v)
	w.data = bytes
	return w


func _make_shot(decay: float, smooth: float, thump_hz: float, gain: float) -> AudioStreamWAV:
	var dur := 0.35
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		lp += smooth * (noise - lp)
		var env := exp(-t * decay)
		var thump := sin(TAU * thump_hz * t) * exp(-t * decay * 0.75)
		samples[i] = clampf((lp * 0.95 + thump * 0.55) * env * gain, -1.0, 1.0)
	return _wav(samples)


func _make_hit() -> AudioStreamWAV:
	var dur := 0.08
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		lp += 0.5 * (noise - lp)
		var env := exp(-t * 55.0)
		samples[i] = clampf((lp * 0.8 + sin(TAU * 650.0 * t) * 0.35) * env, -1.0, 1.0)
	return _wav(samples)


func _make_tone(f0: float, f1: float, dur: float, gain: float, sawtooth: bool) -> AudioStreamWAV:
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var frac := float(i) / float(maxi(1, n - 1))
		var freq := lerpf(f0, f1, frac)
		phase += TAU * freq / RATE
		var v := 0.0
		if sawtooth:
			var cyc := fmod(phase, TAU) / TAU
			v = cyc * 2.0 - 1.0
		else:
			v = sin(phase) + 0.3 * sin(phase * 2.0)
		var env := 1.0 - frac * 0.85
		samples[i] = clampf(v * gain * env, -1.0, 1.0)
	return _wav(samples)


func _make_sell() -> AudioStreamWAV:
	var dur := 0.3
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var t := float(i) / RATE
		var freq := 880.0 if t < 0.11 else 1318.0
		var local_t := t if t < 0.11 else t - 0.11
		var env := exp(-local_t * 14.0)
		samples[i] = clampf(sin(TAU * freq * t) * 0.45 * env, -1.0, 1.0)
	return _wav(samples)
