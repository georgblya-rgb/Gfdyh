extends Node3D
## T4 лесенки: autoloads игры на месте, звук играет через настоящий
## аудиодрайвер. Скрипт не ссылается на синглтоны напрямую (T1-T3
## собираются без autoload — парсер не должен ругаться на имя Sfx).

func _ready() -> void:
	print("BOOT: T4 sound test ready")
	FeatureFlags.boot_log("T4 autoload+sound test")
	var lbl := get_node_or_null("Label3D") as Label3D
	if lbl != null:
		lbl.text = "T4: autoload OK, играю тон..."
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null:
		sfx.call("set_music", true)
	var player := AudioStreamPlayer.new()
	add_child(player)
	player.stream = _tone()
	player.play()
	await get_tree().create_timer(1.5).timeout
	if lbl != null:
		lbl.text = "T4: звук должен был играть"
	FeatureFlags.boot_log("T4 tone played")


func _tone() -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.stereo = false
	var data := PackedByteArray()
	var n := 22050
	for i in n:
		var s := int(sin(TAU * 660.0 * float(i) / 22050.0) * 12000.0)
		data.append(s & 0xFF)
		data.append((s >> 8) & 0xFF)
	w.data = data
	return w
