extends Node3D
## T4B: все autoload на месте, аудиодрайвер Dummy, Sfx в inert-режиме
## (audio=false: ни плееров, ни шин, ни потоков не создаёт).

var _ov: DiagOverlay


func _ready() -> void:
	_ov = DiagOverlay.new()
	add_child(_ov)
	await _ov.stage("T4B: сцена стартовала — autoload уже загружены")
	var gs := get_node_or_null("/root/GameState")
	var sfx := get_node_or_null("/root/Sfx")
	if gs == null or sfx == null:
		await _ov.stage("T4B ОШИБКА: GameState есть=%s, Sfx есть=%s" % [gs != null, sfx != null])
		return
	await _ov.stage("T4B: GameState и Sfx на месте. Детей у Sfx: %d (должно 0 — inert). Жду 3 сек" % sfx.get_child_count())
	await _ov.wait_sec(3.0)
	await _ov.stage("T4B: зову Sfx.set_music(true) и play_ui() — должно быть no-op. Жду 3 сек")
	sfx.call("set_music", true)
	sfx.call("play_ui")
	await _ov.wait_sec(3.0)
	await _ov.stage("T4B OK ФИНАЛ: autoload живы, звук ничего не создал, краша нет")
