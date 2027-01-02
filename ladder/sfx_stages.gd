extends Node3D
## T4D: настоящий звук Sfx по одному с паузами: ветер (уже играет) ->
## музыка -> выстрелы -> дождь -> двигатель -> второй круг музыки.

var _ov: DiagOverlay
var _sfx: Node


func _ready() -> void:
	_ov = DiagOverlay.new()
	add_child(_ov)
	_sfx = get_node_or_null("/root/Sfx")
	if _sfx == null:
		await _ov.stage("T4D ОШИБКА: /root/Sfx не найден")
		return
	await _ov.stage("T4D: ветер играет с загрузки Sfx. Жду 3 сек (круг ветра — 4 сек)")
	await _ov.wait_sec(3.0)
	await _ov.stage("T4D: включаю музыку (луп 8 сек). Жду 3 сек")
	_sfx.call("set_music", true)
	await _ov.wait_sec(3.0)
	await _ov.stage("T4D: выстрел rifle. Жду 2 сек")
	_sfx.call("play_shot", "rifle")
	await _ov.wait_sec(2.0)
	await _ov.stage("T4D: выстрелы shotgun и sniper. Жду 2 сек")
	_sfx.call("play_shot", "shotgun")
	_sfx.call("play_shot", "sniper")
	await _ov.wait_sec(2.0)
	await _ov.stage("T4D: дождь set_rain(true) (луп 2 сек). Жду 3 сек")
	_sfx.call("set_rain", true)
	await _ov.wait_sec(3.0)
	await _ov.stage("T4D: звук двигателя (engine_loop своим плеером). Жду 3 сек")
	var eng := AudioStreamPlayer.new()
	add_child(eng)
	var es = _sfx.get("engine_loop")
	if es is AudioStream:
		eng.stream = es as AudioStream
	eng.play()
	await _ov.wait_sec(3.0)
	await _ov.stage("T4D: жду ещё 5 сек — суммарно больше 8 сек с включения музыки (её круг)")
	await _ov.wait_sec(5.0)
	await _ov.stage("T4D OK ФИНАЛ: все лупы пережили круг, краша нет")
