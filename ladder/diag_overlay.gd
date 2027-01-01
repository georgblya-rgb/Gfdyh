class_name DiagOverlay
extends CanvasLayer
## Крупный экран этапов для лесенки T4A-T4E: этап + время пишется ДО
## действия — на экран, в boot_stage.txt (переживает краш) и в boot.log.
## При следующем запуске показывает прошлый этап + кнопка «Скопировать».

var _label: Label
var _history: Array[String] = []


func _ready() -> void:
	layer = 128
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.09, 0.94)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 34)
	_label.text = "Диагностика: старт…"
	add_child(_label)
	var prev := FeatureFlags.read_last_stage()
	if prev != "":
		_history.append("прошлый запуск: " + prev)
		_label.text = "Прошлый запуск умер на этапе:\n%s" % prev
	var btn := Button.new()
	btn.text = "Скопировать этапы и boot.log"
	btn.add_theme_font_size_override("font_size", 26)
	btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	btn.offset_left = -270.0
	btn.offset_right = 270.0
	btn.offset_top = -140.0
	btn.offset_bottom = -70.0
	btn.pressed.connect(_copy_all)
	add_child(btn)


func _copy_all() -> void:
	var text := "\n".join(_history) + "\n--- boot.log ---\n" + FeatureFlags.boot_tail(50)
	DisplayServer.clipboard_set(text)


## Этап ДО действия: сначала пишем этап (экран+файл), потом вызывающий код действует.
func stage(text: String) -> void:
	var stamp := Time.get_datetime_string_from_system()
	var line := "[%s] %s" % [stamp, text]
	_history.append(line)
	FeatureFlags.write_last_stage(line)
	FeatureFlags.boot_log("stage: " + line)
	if _label != null:
		_label.text = "Этап:\n" + text + "\n" + stamp
	await get_tree().process_frame
	await get_tree().process_frame


func wait_sec(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
