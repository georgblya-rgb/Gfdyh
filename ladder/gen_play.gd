extends Node3D
## T4E: весь звук из заранее сгенерированных WAV-файлов (ladder/gen/),
## без синтеза в коде и без autoload. Лупы выставляет код по размеру файла
## (loop_end = число кадров — как в исходном Sfx).

var _ov: DiagOverlay
var _player: AudioStreamPlayer


func _ready() -> void:
	_ov = DiagOverlay.new()
	add_child(_ov)
	_player = AudioStreamPlayer.new()
	add_child(_player)
	await _ov.stage("T4E: играю tone.wav из файла (1 сек)")
	if not _play_file("res://ladder/gen/tone.wav", false):
		return
	await _ov.wait_sec(2.0)
	await _ov.stage("T4E: играю shot.wav три раза")
	for i in 3:
		_play_file("res://ladder/gen/shot.wav", false)
		await _ov.wait_sec(0.6)
	await _ov.wait_sec(1.5)
	await _ov.stage("T4E: играю wind_loop.wav (луп из файла) — жду 5 сек (круг 4 сек)")
	if not _play_file("res://ladder/gen/wind_loop.wav", true):
		return
	await _ov.wait_sec(5.0)
	await _ov.stage("T4E: играю music_loop.wav (луп из файла) — жду 9 сек (круг 8 сек)")
	if not _play_file("res://ladder/gen/music_loop.wav", true):
		return
	await _ov.wait_sec(9.0)
	await _ov.stage("T4E OK ФИНАЛ: файловые звуки и лупы — краша нет")


func _play_file(path: String, loop: bool) -> bool:
	var w := load(path) as AudioStreamWAV
	if w == null:
		_ov.stage("T4E ОШИБКА: не загрузился %s" % path)
		return false
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = w.data.size() / 2
	_player.stream = w
	_player.play()
	return true
