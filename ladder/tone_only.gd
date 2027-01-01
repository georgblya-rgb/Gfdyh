extends Node3D
## T4A: куб + только звук из кода (AudioStreamWAV), без autoload и Sfx.
## Сначала тон без лупа, потом тот же тон с лупом (loop_end = конец данных).

var _ov: DiagOverlay
var _player: AudioStreamPlayer


func _ready() -> void:
	_ov = DiagOverlay.new()
	add_child(_ov)
	_player = AudioStreamPlayer.new()
	add_child(_player)
	await _ov.stage("T4A: играю тон из кода 1 сек, БЕЗ лупа")
	_player.stream = _tone(false)
	_player.play()
	await _ov.wait_sec(2.0)
	await _ov.stage("T4A: играю тон с лупом (loop_end=22050) — жду 3 сек, будут повторы")
	_player.stream = _tone(true)
	_player.play()
	await _ov.wait_sec(3.0)
	await _ov.stage("T4A OK ФИНАЛ: тон без лупа и с лупом сыграли, краша нет")


func _tone(loop: bool) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.stereo = false
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = 22050
	var data := PackedByteArray()
	data.resize(22050 * 2)
	for i in 22050:
		var v := clampi(int(sin(TAU * 660.0 * float(i) / 22050.0) * 12000.0), -32767, 32767)
		data.encode_s16(i * 2, v)
	w.data = data
	return w
