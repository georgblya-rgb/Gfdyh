extends Node3D
## T4C: autoload по одному с паузой 3 сек. GameState грузится при старте
## (его _ready — только load_save), а Sfx при rung=43 ничего не строит в
## _ready: сцена активирует его через activate() после паузы. Имена
## синглтонов напрямую не трогаем (доступ через /root/...).

var _ov: DiagOverlay


func _ready() -> void:
	_ov = DiagOverlay.new()
	add_child(_ov)
	var sfx := get_node_or_null("/root/Sfx")
	var kids := sfx.get_child_count() if sfx != null else -1
	await _ov.stage("T4C: сцена стартовала. GameState загружен, Sfx активирован=%s (детей %d). Жду 3 сек" % [sfx != null and kids > 0, kids])
	await _ov.wait_sec(3.0)
	await _ov.stage("T4C: активирую Sfx (activate): шины, синтез, плееры, ветер")
	if sfx != null:
		sfx.call("activate")
	await _ov.wait_sec(1.0)
	await _ov.stage("T4C: Sfx активирован, ветер играет. Жду 3 сек")
	await _ov.wait_sec(3.0)
	await _ov.stage("T4C: включаю музыку set_music(true). Жду 3 сек")
	if sfx != null:
		sfx.call("set_music", true)
	await _ov.wait_sec(3.0)
	await _ov.stage("T4C: играю выстрел play_shot(rifle). Жду 3 сек")
	if sfx != null:
		sfx.call("play_shot", "rifle")
	await _ov.wait_sec(3.0)
	await _ov.stage("T4C OK ФИНАЛ: всё по одному с паузами — краша нет")
