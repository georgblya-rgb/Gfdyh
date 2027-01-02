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

## --- блок 5: категории громкости и лупы окружения
var step_stream_a: AudioStreamWAV
var step_stream_b: AudioStreamWAV
var bark_stream: AudioStreamWAV
var reload_stream: AudioStreamWAV
var chirp_stream: AudioStreamWAV
var rain_loop: AudioStreamWAV
var wind_loop: AudioStreamWAV
var music_loop: AudioStreamWAV
var engine_loop: AudioStreamWAV
var _sfx_bus: int = -1
var _music_bus: int = -1
var _rain_player: AudioStreamPlayer
var _wind_player: AudioStreamPlayer
var _music_player: AudioStreamPlayer
var _time: float = 0.0
var _bird_t: float = 7.0


func _ready() -> void:
	FeatureFlags.apply_all()
	_diag_stage("Sfx _ready: rung=%d audio=%s" % [FeatureFlags.rung, FeatureFlags.audio])
	if FeatureFlags.rung == 43:
		return # T4C: построение отложено — сцена вызовет activate() после паузы
	if not FeatureFlags.audio:
		enabled = false
		return # звук выключен: ни плееров, ни шин, ни потоков не создаём
	_build_all()
	_diag_stage("Sfx _ready ок: звук построен")


## T4C: отложенная активация (сцена-лесенка включает Sfx после паузы 3 сек).
func activate() -> void:
	if _players.is_empty() and _wind_player == null and FeatureFlags.audio:
		_build_all()


func _diag_stage(text: String) -> void:
	if FeatureFlags.rung >= 40:
		FeatureFlags.write_last_stage("[%s] %s" % [Time.get_datetime_string_from_system(), text])


func _build_all() -> void:
	_ensure_buses()
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "SfxBus"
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
	step_stream_a = _make_step(0.25)
	step_stream_b = _make_step(0.4)
	bark_stream = _make_bark()
	reload_stream = _make_reload()
	chirp_stream = _make_tone(2400.0, 3200.0, 0.16, 0.25, false)
	rain_loop = _make_noise_loop(2.0, 0.35, 0.5)
	wind_loop = _make_wind_loop()
	music_loop = _make_music_loop()
	engine_loop = _make_engine_loop()
	_rain_player = _make_loop_player(rain_loop, "SfxBus", -40.0)
	_wind_player = _make_loop_player(wind_loop, "SfxBus", -26.0)
	_music_player = _make_loop_player(music_loop, "MusicBus", -40.0)
	_wind_player.play()


func set_enabled(value: bool) -> void:
	enabled = value and FeatureFlags.audio
	if not enabled:
		for p in _players:
			p.stop()
		if _music_player != null:
			_music_player.stop()
		if _wind_player != null:
			_wind_player.stop()
		if _rain_player != null:
			_rain_player.stop()
	elif _wind_player != null and not _wind_player.playing:
		_wind_player.play()


## Шины Master/SfxBus/MusicBus создаются кодом (в проекте только Master).
func _ensure_buses() -> void:
	_sfx_bus = AudioServer.get_bus_index("SfxBus")
	if _sfx_bus < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, "SfxBus")
		AudioServer.set_bus_send(i, "Master")
		_sfx_bus = i
	_music_bus = AudioServer.get_bus_index("MusicBus")
	if _music_bus < 0:
		var j := AudioServer.bus_count
		AudioServer.add_bus(j)
		AudioServer.set_bus_name(j, "MusicBus")
		AudioServer.set_bus_send(j, "Master")
		_music_bus = j


## Раздельная громкость (0..1 линейно) из настроек/GameState.
func set_volumes(master: float, sfx: float, music: float) -> void:
	_apply_bus(0, master)
	_apply_bus(_sfx_bus, sfx)
	_apply_bus(_music_bus, music)


func _apply_bus(idx: int, v: float) -> void:
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, v <= 0.001)
	if v > 0.001:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.0001)))


func _make_loop_player(stream: AudioStreamWAV, bus_name: String, vol_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = bus_name
	p.volume_db = vol_db
	add_child(p)
	return p


## Дождь: плавный вход/выход лупа (зовёт main из погоды).
func set_rain(on: bool) -> void:
	if _rain_player == null or not enabled:
		return
	var target := -13.0 if on else -45.0
	if on and not _rain_player.playing:
		_rain_player.play()
	var tw := create_tween()
	tw.tween_property(_rain_player, "volume_db", target, 0.9)
	if not on:
		tw.tween_callback(_rain_player.stop)


## Музыка меню (луп): вкл/выкл из main по состоянию START/PAUSED.
func set_music(on: bool) -> void:
	if _music_player == null:
		return
	if on and enabled and not _music_player.playing:
		_music_player.volume_db = -17.0
		_music_player.play()
	elif not on and _music_player.playing:
		_music_player.stop()


func _process(delta: float) -> void:
	_time += delta
	# Ветер: медленные порывы громкости.
	if _wind_player != null and _wind_player.playing:
		var gust := 0.5 + 0.28 * sin(_time * 0.11) + 0.22 * sin(_time * 0.043 + 1.7)
		_wind_player.volume_db = lerpf(-30.0, -19.0, clampf(gust, 0.0, 1.0))
	# Дневные птицы: изредка щебет, только днём и только когда звук включён.
	if enabled:
		_bird_t -= delta
		if _bird_t <= 0.0:
			_bird_t = randf_range(6.0, 18.0)
			var phase := GameState.day_clock / GameState.DAY_LENGTH
			if sin(phase * TAU) > 0.3:
				play(chirp_stream, -27.0, randf_range(0.9, 1.25))


func play(stream: AudioStreamWAV, volume_db: float = -8.0, pitch: float = 1.0) -> void:
	if not enabled or stream == null or _players.is_empty():
		return
	var p := _players[_idx]
	_idx = (_idx + 1) % _players.size()
	if p.playing:
		p.stop() # не меняем поток на играющем плеере (подозрение на краш AudioTrack)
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


## Шаги игрока (сигнал Player.footstep через main): бег громче.
func play_step(sprint: bool) -> void:
	var st := step_stream_a if randf() < 0.5 else step_stream_b
	play(st, -11.0 if sprint else -17.0, randf_range(0.94, 1.06))


## Лай собаки (Dog нашла раненую добычу).
func play_bark() -> void:
	play(bark_stream, -6.0, randf_range(0.95, 1.08))


## Щелчки перезарядки (Weapon.start_reload/start).
func play_reload() -> void:
	play(reload_stream, -10.0, 1.0)


# -------------------------------------------------------------- синтез

func _wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = maxi(0, samples.size() - 1)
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


# ------------------------------------------------- блок 5: шаги/лай/лупы

## Бесшовный зацикливатель: хвост кроссфейдится с головой.
func _loopify(samples: PackedFloat32Array, fade_sec: float = 0.25) -> PackedFloat32Array:
	var fade := mini(int(RATE * fade_sec), samples.size() / 2)
	for i in fade:
		var k := float(i) / float(maxi(1, fade))
		var tail_idx := samples.size() - fade + i
		samples[tail_idx] = lerpf(samples[tail_idx], samples[i], k)
	return samples


func _make_noise_loop(dur: float, smooth: float, gain: float) -> AudioStreamWAV:
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in n:
		var noise := randf() * 2.0 - 1.0
		lp += smooth * (noise - lp)
		samples[i] = clampf(lp * gain * 1.6, -1.0, 1.0)
	return _wav(_loopify(samples), true)


func _make_wind_loop() -> AudioStreamWAV:
	var dur := 4.0
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		lp += 0.05 * (noise - lp)
		var lfo := 0.55 + 0.45 * sin(TAU * t / dur * 2.0) # целая цикличная волна
		samples[i] = clampf(lp * 2.4 * lfo, -1.0, 1.0)
	return _wav(_loopify(samples), true)


func _make_music_loop() -> AudioStreamWAV:
	## Тихий падовый луп меню: Am-F-C-G, по 2 с на аккорд, стык в нуле.
	var dur := 8.0
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var roots := [110.0, 87.31, 130.81, 98.0]
	for i in n:
		var t := float(i) / RATE
		var seg := int(t / 2.0) % 4
		var frac := fmod(t, 2.0) / 2.0
		var env := pow(sin(PI * frac), 1.5)
		var root: float = roots[seg]
		var v := sin(TAU * root * t) + 0.6 * sin(TAU * root * 1.5 * t) + 0.35 * sin(TAU * root * 2.0 * t)
		samples[i] = clampf(v * 0.16 * env, -1.0, 1.0)
	return _wav(samples, true)


func _make_engine_loop() -> AudioStreamWAV:
	## Гул мотора: пила 55 Гц (22 целых цикла за 0.4 с — бесшовно) + саб.
	var dur := 0.4
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var t := float(i) / RATE
		var cyc := fmod(TAU * 55.0 * t, TAU) / TAU
		var saw := cyc * 2.0 - 1.0
		var lp := sin(TAU * 55.0 * t) * 0.6 + sin(TAU * 110.0 * t) * 0.25
		samples[i] = clampf((saw * 0.35 + lp) * 0.5, -1.0, 1.0)
	return _wav(samples, true)


func _make_step(smooth: float) -> AudioStreamWAV:
	var dur := 0.1
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		lp += smooth * (noise - lp)
		var env := exp(-t * 42.0)
		samples[i] = clampf((lp * 0.8 + sin(TAU * 85.0 * t) * 0.5) * env, -1.0, 1.0)
	return _wav(samples)


func _make_bark() -> AudioStreamWAV:
	var dur := 0.5
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in n:
		var t := float(i) / RATE
		var gate := 0.0
		if t < 0.14:
			gate = exp(-t * 30.0)
		elif t > 0.2 and t < 0.36:
			gate = exp(-(t - 0.2) * 30.0)
		var freq := lerpf(320.0, 150.0, clampf(t / 0.14, 0.0, 1.0))
		var cyc := fmod(TAU * freq * t, TAU) / TAU
		samples[i] = clampf((cyc * 2.0 - 1.0) * 0.55 * gate + sin(TAU * freq * 0.5 * t) * 0.3 * gate, -1.0, 1.0)
	return _wav(samples)


func _make_reload() -> AudioStreamWAV:
	var dur := 0.42
	var n := int(RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		lp += 0.6 * (noise - lp)
		var v := 0.0
		for hit_t in [0.02, 0.17, 0.31]:
			if t >= hit_t:
				v += lp * exp(-(t - hit_t) * 55.0) * (0.7 if hit_t < 0.3 else 0.35)
		v += sin(TAU * 2300.0 * t) * 0.12 * exp(-maxf(0.0, t - 0.31) * 60.0) if t > 0.31 else 0.0
		samples[i] = clampf(v, -1.0, 1.0)
	return _wav(samples)
