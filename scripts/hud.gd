class_name GameHud
extends CanvasLayer
## Весь интерфейс на русском: HUD, сенсорное управление (джойстик, свайп-
## обзор, кнопки), стартовое меню и пауза с настройками графики/звука.
## Кнопки сенсорного UI не ниже 52 px, шрифт Montserrat (кириллица) из
## assets/fonts — если файла нет, работает встроенный шрифт Godot.

signal play_requested
signal resume_requested
signal pause_requested
signal quality_cycle_requested
signal sound_toggle_requested
signal reset_requested
signal weapon_requested
signal shop_requested
signal village_requested
signal car_requested
signal crouch_requested
signal bait_requested
signal blind_requested
signal flashlight_requested
## Сенсорная кнопка «Цель» зажата/отпущена (main -> Weapon.set_aiming).
signal aim_changed(on: bool)
## Большая карта открыта/закрыта (main глушит сенсорный джойстик).
signal bigmap_toggled(open: bool)
signal look_delta(delta_rad: Vector2)

const RES_FONT := "res://assets/fonts/Montserrat-Regular.ttf"
const RES_FONT_BOLD := "res://assets/fonts/Montserrat-Bold.ttf"
const COL_PANEL := Color(0.070, 0.102, 0.086, 0.92)
const COL_ACCENT := Color(0.545, 0.831, 0.314)
const COL_ACCENT2 := Color(0.878, 0.643, 0.294)
const COL_DANGER := Color(0.878, 0.337, 0.247)
const COL_TEXT := Color(0.914, 0.945, 0.902)
const COL_MUTED := Color(0.624, 0.690, 0.639)

## Ставит main до add_child (аргумент командной строки --touch-ui).
var force_touch_ui: bool = false
var touch_mode: bool = false
## Истина, пока зажата сенсорная кнопка «Огонь» (читает main).
var fire_pressed: bool = false
## Истина, пока открыты панели магазина/деревни (main выставляет).
var touch_ui_blocked: bool = false

var _font: Font
var _font_bold: Font
var _hp_bar: ProgressBar
var _hp_fill: StyleBoxFlat
var _money_label: Label
var _stock_label: Label
var _weapon_name_label: Label
var _ammo_label: Label
var _hitmarker: Label
var _hit_timer: float = 0.0
var _toast_box: VBoxContainer
var _hint_pill: PanelContainer
var _hint_label: Label
var _danger_label: Label
var _lock_hint_pill: PanelContainer
var _help_pill: PanelContainer
var _damage_rect: ColorRect
var _dmg_tween: Tween
var _prev_health_frac: float = 1.0
var _start_root: Control
var _start_note: Label
var _pause_root: Control
var _fps_label: Label
var _sound_buttons: Array[Button] = []
var _quality_buttons: Array[Button] = []
var _touch_ui: Control
var _joystick: Joystick
var _touch_buttons: Array[Button] = []
var _look_id: int = -1
var _cache_weapon_name: String = ""
var _cache_ammo_text: String = ""
var _minimap: Minimap
## --- блок 5: большая карта, кнопки, safe area
var _fire_btn: Button
var _aim_btn: Button
var _harvest_btn: Button
var _touch_btn_scale: float = 1.0
var _bigmap: BigMap
var _bigmap_root: Control
var _bigmap_open: bool = false
var _last_points: Array = []
var _last_player_pos := Vector3.ZERO
## --- этап 2 блок 0: оверлей производительности
var _perf_panel: PanelContainer
var _perf_label: Label
var _perf_on: bool = false
var _perf_snapshot: Dictionary = {}
var _perf_buttons: Array[Button] = []
var _wind_widget: WindIndicator
var _zone_label: Label


class Joystick:
	extends Control
	## Плавающий виртуальный джойстик: начало — точка касания, значение
	## value = (вправо, вперёд), длина <= 1, мёртвая зона 0.12.
	var value := Vector2.ZERO
	var use_mouse: bool = false
	var _active_id: int = -1
	var _origin := Vector2.ZERO
	var _mouse_down: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		var c := _origin if _origin != Vector2.ZERO else size * 0.5
		var r := minf(size.x, size.y) * 0.5
		if r <= 0.0:
			return
		draw_circle(c, r, Color(1, 1, 1, 0.10))
		draw_arc(c, r - 1.5, 0.0, TAU, 40, Color(1, 1, 1, 0.35), 2.0, true)
		var knob := c + Vector2(value.x, -value.y) * (r * 0.58)
		draw_circle(knob, r * 0.36, Color(1, 1, 1, 0.30))
		draw_arc(knob, r * 0.36, 0.0, TAU, 32, Color(1, 1, 1, 0.55), 2.0, true)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			var t := event as InputEventScreenTouch
			if t.pressed and _active_id == -1:
				_active_id = t.index
				_origin = t.position - global_position
				_update(t.position)
				accept_event()
			elif not t.pressed and t.index == _active_id:
				_active_id = -1
				_reset()
				accept_event()
		elif event is InputEventScreenDrag:
			var d := event as InputEventScreenDrag
			if d.index == _active_id:
				_update(d.position)
				accept_event()
		elif use_mouse and event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed and not _mouse_down:
					_mouse_down = true
					_origin = mb.position - global_position
					_update(mb.position)
					accept_event()
				elif not mb.pressed and _mouse_down:
					_mouse_down = false
					_reset()
					accept_event()
		elif use_mouse and event is InputEventMouseMotion and _mouse_down:
			var mm := event as InputEventMouseMotion
			_update(mm.position)
			accept_event()

	func _update(global_pos: Vector2) -> void:
		var center := _origin + global_position
		var d := global_pos - center
		var max_r := 56.0
		if d.length() > max_r:
			d = d.normalized() * max_r
		var v := Vector2(d.x / max_r, -d.y / max_r)
		if v.length() < 0.12:
			v = Vector2.ZERO
		value = v
		queue_redraw()

	func _reset() -> void:
		value = Vector2.ZERO
		_origin = Vector2.ZERO
		queue_redraw()


func _ready() -> void:
	_load_fonts()
	touch_mode = force_touch_ui or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	_build_hud()
	_build_touch_ui()
	_build_menus()
	_build_bigmap()
	_build_perf_panel()
	apply_touch_button_scale(GameState.touch_btn_scale)
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)
	if _joystick != null:
		_joystick.use_mouse = force_touch_ui
	show_start()


func _process(delta: float) -> void:
	if _hit_timer > 0.0:
		_hit_timer -= delta
		if _hit_timer <= 0.0 and _hitmarker != null:
			_hitmarker.visible = false


class WindIndicator:
	extends Control
	## Ветер и шум (этап 2): стрелка ветра относительно взгляда (вверх=по ветру
	## впереди), 3 полоски шума игрока, красный глаз — зверь встревожен.
	var wind_angle: float = 0.0 ## atan2(вправо, вперёд): 0 — ветер дует вперёд
	var noise01: float = 0.0
	var alert01: float = 0.0

	func _draw() -> void:
		var c := size * 0.5
		c.y = size.y * 0.38
		draw_circle(c, size.y * 0.34, Color(0.04, 0.07, 0.05, 0.72))
		draw_arc(c, size.y * 0.34, 0.0, TAU, 28, Color(1, 1, 1, 0.30), 1.5, true)
		# стрелка ветра (поворот по часовой): верх = направление взгляда
		draw_set_transform(c, wind_angle, Vector2.ONE)
		var r := size.y * 0.26
		draw_colored_polygon(PackedVector2Array([
			Vector2(0, -r), Vector2(r * 0.45, r * 0.3), Vector2(0, r * 0.05), Vector2(-r * 0.45, r * 0.3)]),
			Color(0.62, 0.82, 0.95, 0.95))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# шум: три сегмента снизу
		var bw := size.x * 0.22
		var bh := size.y * 0.10
		var y0 := size.y * 0.82
		for i in 3:
			var on := noise01 * 3.0 > float(i)
			var col := Color(0.545, 0.831, 0.314, 0.95) if i == 0 else (Color(0.95, 0.75, 0.30, 0.95) if i == 1 else Color(0.93, 0.38, 0.28, 0.95))
			if not on:
				col.a = 0.25
			draw_rect(Rect2(c.x - bw * 1.6 + float(i) * bw * 1.15, y0, bw, bh), col, true)
		if alert01 > 0.35:
			var ec := Vector2(size.x - size.y * 0.18, size.y * 0.18)
			draw_circle(ec, size.y * 0.10, Color(0.93, 0.38, 0.28, 0.95))
			draw_circle(ec, size.y * 0.045, Color(0.05, 0.05, 0.05))


class Minimap:
	extends Control
	## Миникарта 400x400 м (как в старом Three.js HUD): магазин, звери,
	## машина и игрок. Данные кормит main каждый кадр через set_minimap().
	var player_pos := Vector3.ZERO
	var points: Array = []
	var show_player: bool = false

	func _map(p: Vector3) -> Vector2:
		return Vector2((p.x + 200.0) / 400.0 * size.x, (p.z + 200.0) / 400.0 * size.y)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.07, 0.05, 0.78), true)
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.28), false, 2.0)
		for pt in points:
			var kind := String(pt.get("kind", "animal"))
			var pos: Vector3 = pt.get("pos", Vector3.ZERO)
			var c := _map(pos)
			match kind:
				"shop":
					draw_rect(Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)), Color(0.878, 0.643, 0.294), true)
				"car":
					draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), Color(0.45, 0.80, 1.0), true)
				"dog_target":
					draw_circle(c, 4.2, Color(1.0, 0.85, 0.25, 0.35))
					draw_arc(c, 4.2, 0.0, TAU, 20, Color(1.0, 0.85, 0.25), 1.6, true)
				_:
					var col := Color(0.815, 0.902, 0.690)
					if bool(pt.get("aggressive", false)):
						col = Color(0.878, 0.337, 0.247)
					draw_circle(c, 2.6, col)
		if show_player:
			var pc := _map(player_pos)
			draw_circle(pc, 4.0, Color(0.545, 0.831, 0.314))
			draw_arc(pc, 4.0, 0.0, TAU, 20, Color(1, 1, 1, 0.9), 1.5, true)


class BigMap:
	extends Control
	## Большая карта (N / кнопка «Карта»): вся карта 400x400 м, те же точки,
	## что у миникарты, сетка 100 м и легенда. Данные — из set_minimap.
	var player_pos := Vector3.ZERO
	var points: Array = []
	var show_player: bool = false

	func _map(p: Vector3) -> Vector2:
		return Vector2((p.x + 200.0) / 400.0 * size.x, (p.z + 200.0) / 400.0 * size.y)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.07, 0.05, 0.92), true)
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.35), false, 2.0)
		for i in range(1, 4):
			var gx := float(i) * size.x / 4.0
			var gz := float(i) * size.y / 4.0
			draw_line(Vector2(gx, 0), Vector2(gx, size.y), Color(1, 1, 1, 0.10), 1.0)
			draw_line(Vector2(0, gz), Vector2(size.x, gz), Color(1, 1, 1, 0.10), 1.0)
		for pt in points:
			var kind := String(pt.get("kind", "animal"))
			var pos: Vector3 = pt.get("pos", Vector3.ZERO)
			var c := _map(pos)
			match kind:
				"shop":
					draw_rect(Rect2(c - Vector2(6, 6), Vector2(12, 12)), Color(0.878, 0.643, 0.294), true)
				"car":
					draw_rect(Rect2(c - Vector2(5, 5), Vector2(10, 10)), Color(0.45, 0.80, 1.0), true)
				"dog_target":
					draw_circle(c, 9.0, Color(1.0, 0.85, 0.25, 0.35))
					draw_arc(c, 9.0, 0.0, TAU, 24, Color(1.0, 0.85, 0.25), 2.4, true)
				_:
					var col := Color(0.815, 0.902, 0.690)
					if bool(pt.get("aggressive", false)):
						col = Color(0.878, 0.337, 0.247)
					draw_circle(c, 4.5, col)
		if show_player:
			var pc := _map(player_pos)
			draw_circle(pc, 7.0, Color(0.545, 0.831, 0.314))
			draw_arc(pc, 7.0, 0.0, TAU, 24, Color(1, 1, 1, 0.9), 2.0, true)
		var font := get_theme_default_font()
		if font != null:
			draw_string(font, Vector2(10, size.y - 36.0), "Оранжевый квадрат — магазин, синий — машина,", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.85))
			draw_string(font, Vector2(10, size.y - 14.0), "точки — звери (красные — опасные), жёлтый круг — цель собаки", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.85))


# -------------------------------------------------------------- сенсорный обзор

func _input(event: InputEvent) -> void:
	if not touch_mode or touch_ui_blocked:
		return
	if (_start_root != null and _start_root.visible) or (_pause_root != null and _pause_root.visible):
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _look_id == -1:
			if _is_ui_touch(t.position):
				return
			_look_id = t.index
		elif not t.pressed and t.index == _look_id:
			_look_id = -1
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _look_id:
			# Чувствительность свайпа как в старом коде (Po = 0.0042).
			look_delta.emit(d.relative * 0.0042)


func _is_ui_touch(pos: Vector2) -> bool:
	if _joystick != null and _joystick.get_global_rect().has_point(pos):
		return true
	for b in _touch_buttons:
		if b.visible and b.get_global_rect().has_point(pos):
			return true
	return false


func get_touch_move() -> Vector2:
	if _joystick != null:
		return _joystick.value
	return Vector2.ZERO


func is_touch_sprinting() -> bool:
	return _joystick != null and _joystick.value.length() > 0.92


# ------------------------------------------------------------------ публичное

## Диагностика на экране (safe mode): boot-лог с прошлого запуска.
func set_start_note(t: String) -> void:
	if _start_note != null:
		_start_note.text = t
		_start_note.visible = t != ""


func show_start() -> void:
	_start_root.visible = true
	_pause_root.visible = false
	_refresh_touch()


func show_pause() -> void:
	_pause_root.visible = true
	_refresh_touch()


func hide_menus() -> void:
	_start_root.visible = false
	_pause_root.visible = false
	_refresh_touch()


func _refresh_touch() -> void:
	_touch_ui.visible = touch_mode and not touch_ui_blocked and not _start_root.visible and not _pause_root.visible


func set_touch_ui_blocked(value: bool) -> void:
	touch_ui_blocked = value
	_refresh_touch()


func set_minimap(player_position: Vector3, minimap_points: Array, show: bool = true) -> void:
	_last_player_pos = player_position
	_last_points = minimap_points
	if _minimap != null:
		_minimap.player_pos = player_position
		_minimap.points = minimap_points
		_minimap.show_player = show
		_minimap.queue_redraw()
	if _bigmap != null and _bigmap_root != null and _bigmap_root.visible:
		_bigmap.player_pos = player_position
		_bigmap.points = minimap_points
		_bigmap.show_player = show
		_bigmap.queue_redraw()


func set_sound_label(text: String) -> void:
	for b in _sound_buttons:
		b.text = text


func set_quality_label(text: String) -> void:
	for b in _quality_buttons:
		b.text = text


## Панель оверлея (этап 2): FPS, кадр, draw calls, треугольники, память, чанки.
func _build_perf_panel() -> void:
	_perf_panel = _pill()
	_perf_panel.name = "PerfPanel"
	_perf_panel.anchor_left = 1.0
	_perf_panel.anchor_right = 1.0
	_perf_panel.offset_left = -322
	_perf_panel.offset_right = -12
	_perf_panel.offset_top = 168
	_perf_panel.offset_bottom = 168
	_perf_label = _label("…", 13, COL_TEXT)
	_perf_label.add_theme_constant_override("line_spacing", 2)
	_perf_panel.add_child(_perf_label)
	_perf_panel.visible = false
	add_child(_perf_panel)


func set_perf_visible(on: bool) -> void:
	_perf_on = on
	if _perf_panel != null:
		_perf_panel.visible = on
	for b in _perf_buttons:
		b.text = "Производительность: вкл" if on else "Производительность: выкл"


func set_perf_stats(st: Dictionary) -> void:
	_perf_snapshot = st.duplicate()
	if _perf_label == null or not _perf_on:
		return
	var lines: Array[String] = []
	lines.append("FPS: %d  кадр: %.2f мс" % [int(st.get("fps", 0)), float(st.get("frame_ms", 0.0))])
	lines.append("худший: %.2f мс  p95: %.2f мс" % [float(st.get("worst_ms", 0.0)), float(st.get("p95_ms", 0.0))])
	lines.append("draw calls: %d" % int(st.get("draw_calls", 0)))
	lines.append("треугольники: %d" % int(st.get("triangles", 0)))
	lines.append("текстуры: %.1f МБ  память: %.1f МБ" % [float(st.get("tex_mem_mb", 0.0)), float(st.get("mem_mb", 0.0))])
	lines.append("чанков: %d/%d  зверей: %d" % [int(st.get("chunks_loaded", 0)), int(st.get("chunks_total", 0)), int(st.get("animals", 0))])
	_perf_label.text = "\n".join(lines)


## Отчёт для пользователя: устройство, настройки и свежие цифры (в буфер обмена).
func copy_perf_report() -> void:
	var st := _perf_snapshot
	var version := String(ProjectSettings.get_setting("application/config/version", "0.2.0"))
	var method := String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "?"))
	var lines := PackedStringArray([
		"Охота 3D — отчёт о производительности (версия %s)" % version,
		"Устройство: %s | ОС: %s | рендер: %s" % [OS.get_model_name(), OS.get_name(), method],
		"Качество: %s | чувствительность: %.2f | громкость: %.2f/%.2f/%.2f | кнопки: %.2f" % [
			String(GameState.quality_mode), GameState.mouse_sens, GameState.vol_master, GameState.vol_sfx, GameState.vol_music, GameState.touch_btn_scale],
		"FPS: %d | кадр: %.2f мс | худший: %.2f мс | p95: %.2f мс" % [
			int(st.get("fps", 0)), float(st.get("frame_ms", 0.0)), float(st.get("worst_ms", 0.0)), float(st.get("p95_ms", 0.0))],
		"draw calls: %d | треугольники: %d" % [int(st.get("draw_calls", 0)), int(st.get("triangles", 0))],
		"текстуры: %.1f МБ | память процесса: %.1f МБ" % [float(st.get("tex_mem_mb", 0.0)), float(st.get("mem_mb", 0.0))],
		"чанков загружено: %d/%d | зверей: %d" % [int(st.get("chunks_loaded", 0)), int(st.get("chunks_total", 0)), int(st.get("animals", 0))],
	])
	DisplayServer.clipboard_set("\n".join(lines))
	toast("Отчёт о производительности скопирован — вставьте в письмо/чат", 3.0)


## Кнопка разделки видна, когда рядом туша (этап 2; ставит main).
func set_harvest_visible(on: bool) -> void:
	if _harvest_btn != null:
		_harvest_btn.visible = on and touch_mode


## Ветер относительно взгляда (рад), шум игрока 0..1, тревога зверей 0..1.
func set_wind_indicator(angle: float, noise01: float, alert01: float) -> void:
	if _wind_widget == null:
		return
	_wind_widget.wind_angle = angle
	_wind_widget.noise01 = clampf(noise01, 0.0, 1.0)
	_wind_widget.alert01 = clampf(alert01, 0.0, 1.0)
	_wind_widget.queue_redraw()


func set_zone_text(text: String) -> void:
	if _zone_label != null and _zone_label.text != text:
		_zone_label.text = text


func set_fps(value: int) -> void:
	if _fps_label != null:
		_fps_label.text = "FPS: %d" % value


func set_health(frac: float) -> void:
	var f := clampf(frac, 0.0, 1.0)
	if f < _prev_health_frac - 0.001:
		_flash_damage()
	_prev_health_frac = f
	if _hp_bar != null:
		_hp_bar.value = f * 100.0
	if _hp_fill != null:
		_hp_fill.bg_color = COL_DANGER.lerp(COL_ACCENT, f)


func set_money(value: int) -> void:
	var s := "%d $" % value
	if _money_label.text != s:
		_money_label.text = s


func set_stock(used_count: int, cap: int) -> void:
	var s := "%d/%d" % [used_count, cap]
	var w := GameState.carried_weight()
	if w >= 20.0:
		s += " · %.0f кг" % w
	if _stock_label.text != s:
		_stock_label.text = s


## ammo_text: "в магазине / запас" (блок 3: магазин+перезарядка).
func set_weapon(weapon_name: String, ammo_text: String) -> void:
	if weapon_name != _cache_weapon_name:
		_cache_weapon_name = weapon_name
		_weapon_name_label.text = weapon_name
	if ammo_text != _cache_ammo_text:
		_cache_ammo_text = ammo_text
		_ammo_label.text = ammo_text


func set_hint(text: String) -> void:
	if text.is_empty():
		_hint_pill.visible = false
	else:
		_hint_pill.visible = true
		if _hint_label.text != text:
			_hint_label.text = text


func set_danger(text: String) -> void:
	_danger_label.visible = not text.is_empty()
	if _danger_label.text != text:
		_danger_label.text = text


func set_lock_hint(value: bool) -> void:
	_lock_hint_pill.visible = value


func toggle_help() -> void:
	_help_pill.visible = not _help_pill.visible


func flash_hitmarker() -> void:
	_hitmarker.visible = true
	_hit_timer = 0.18


func toast(text: String, duration: float = 2.4) -> void:
	if _toast_box.get_child_count() >= 5:
		var first := _toast_box.get_child(0)
		_toast_box.remove_child(first)
		first.queue_free()
	var pill := _pill()
	var l := _label(text, 15)
	pill.add_child(l)
	pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_toast_box.add_child(pill)
	var tw := create_tween()
	tw.tween_interval(duration)
	tw.tween_property(pill, "modulate:a", 0.0, 0.4)
	tw.tween_callback(pill.queue_free)


func _flash_damage() -> void:
	_damage_rect.color.a = 0.32
	if _dmg_tween != null and _dmg_tween.is_valid():
		_dmg_tween.kill()
	_dmg_tween = create_tween()
	_dmg_tween.tween_property(_damage_rect, "color:a", 0.0, 0.45)


func _on_ui_click() -> void:
	Sfx.play_ui()


func _on_fire_down() -> void:
	fire_pressed = true


func _on_fire_up() -> void:
	fire_pressed = false


# --------------------------------------------------------------------- шрифты

func _load_fonts() -> void:
	if ResourceLoader.exists(RES_FONT):
		_font = ResourceLoader.load(RES_FONT) as Font
	if ResourceLoader.exists(RES_FONT_BOLD):
		_font_bold = ResourceLoader.load(RES_FONT_BOLD) as Font


func _apply_font(c: Control, bold: bool = false) -> void:
	var f: Font = _font_bold if bold else _font
	if f != null:
		c.add_theme_font_override("font", f)


# --------------------------------------------------------------------- стили

func _sb(bg: Color, radius: int = 12, border_col := Color(1, 1, 1, 0.09), bw: int = 1, margin: float = 12.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	if bw > 0:
		s.set_border_width_all(bw)
		s.border_color = border_col
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin * 0.7
	s.content_margin_bottom = margin * 0.7
	return s


func _pill() -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _sb(Color(0.070, 0.102, 0.086, 0.88), 10))
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pc


func _label(text: String, size: int = 16, color: Color = COL_TEXT, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	_apply_font(l, bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, accent: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 52)
	_apply_font(b, accent)
	b.add_theme_font_size_override("font_size", 17)
	var font_col := Color(0.05, 0.08, 0.05) if accent else COL_TEXT
	b.add_theme_color_override("font_color", font_col)
	b.add_theme_color_override("font_hover_color", font_col)
	b.add_theme_color_override("font_pressed_color", font_col)
	b.add_theme_color_override("font_disabled_color", COL_MUTED)
	var normal_bg := COL_ACCENT if accent else Color(1, 1, 1, 0.08)
	var border := Color(0, 0, 0, 0.18) if accent else Color(1, 1, 1, 0.10)
	b.add_theme_stylebox_override("normal", _sb(normal_bg, 12, border))
	b.add_theme_stylebox_override("hover", _sb(normal_bg.lightened(0.12), 12, border))
	b.add_theme_stylebox_override("pressed", _sb(normal_bg.darkened(0.12), 12, border))
	b.add_theme_stylebox_override("disabled", _sb(Color(1, 1, 1, 0.04), 12, border))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _full_rect(c: Control) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0
	return c


# ----------------------------------------------------------------------- HUD

func _build_hud() -> void:
	var root := Control.new()
	root.name = "Root"
	_full_rect(root)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_damage_rect = ColorRect.new()
	_damage_rect.color = Color(0.85, 0.20, 0.12, 0.0)
	_full_rect(_damage_rect)
	_damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_damage_rect)

	# Верхний левый угол: здоровье / деньги / склад.
	var tl := VBoxContainer.new()
	tl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl.offset_left = 12
	tl.offset_top = 10
	tl.offset_right = 300
	tl.offset_bottom = 180
	tl.add_theme_constant_override("separation", 6)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tl)

	var pill_hp := _pill()
	pill_hp.custom_minimum_size = Vector2(230, 0)
	var row_hp := HBoxContainer.new()
	row_hp.add_theme_constant_override("separation", 10)
	row_hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill_hp.add_child(row_hp)
	row_hp.add_child(_label("Здоровье", 14, COL_MUTED))
	_hp_bar = ProgressBar.new()
	_hp_bar.min_value = 0.0
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(140, 14)
	_hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bar.add_theme_stylebox_override("background", _sb(Color(1, 1, 1, 0.12), 7, Color(0, 0, 0, 0), 0))
	_hp_fill = _sb(COL_ACCENT, 7, Color(0, 0, 0, 0), 0)
	_hp_bar.add_theme_stylebox_override("fill", _hp_fill)
	row_hp.add_child(_hp_bar)
	tl.add_child(pill_hp)

	var pill_money := _pill()
	var row_money := HBoxContainer.new()
	row_money.add_theme_constant_override("separation", 10)
	row_money.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill_money.add_child(row_money)
	row_money.add_child(_label("Деньги", 14, COL_MUTED))
	_money_label = _label("0 $", 16, COL_ACCENT2, true)
	row_money.add_child(_money_label)
	tl.add_child(pill_money)

	var pill_stock := _pill()
	var row_stock := HBoxContainer.new()
	row_stock.add_theme_constant_override("separation", 10)
	row_stock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill_stock.add_child(row_stock)
	row_stock.add_child(_label("Склад", 14, COL_MUTED))
	_stock_label = _label("0/20", 16, COL_TEXT, true)
	row_stock.add_child(_stock_label)
	tl.add_child(pill_stock)

	# Низ центра: оружие и патроны.
	var weapon_pill := _pill()
	weapon_pill.anchor_left = 0.5
	weapon_pill.anchor_right = 0.5
	weapon_pill.anchor_top = 1.0
	weapon_pill.anchor_bottom = 1.0
	weapon_pill.offset_left = -120
	weapon_pill.offset_right = 120
	weapon_pill.offset_top = -98
	weapon_pill.offset_bottom = -16
	var weapon_box := VBoxContainer.new()
	weapon_box.add_theme_constant_override("separation", 2)
	weapon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_pill.add_child(weapon_box)
	_weapon_name_label = _label("Винтовка", 15, COL_ACCENT, true)
	_weapon_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	weapon_box.add_child(_weapon_name_label)
	_ammo_label = _label("30", 30, COL_TEXT, true)
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	weapon_box.add_child(_ammo_label)
	root.add_child(weapon_pill)

	# Прицел и маркер попадания.
	_hitmarker = _label("×", 36, COL_DANGER, true)
	_hitmarker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hitmarker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hitmarker.anchor_left = 0.5
	_hitmarker.anchor_right = 0.5
	_hitmarker.anchor_top = 0.5
	_hitmarker.anchor_bottom = 0.5
	_hitmarker.offset_left = -25
	_hitmarker.offset_right = 25
	_hitmarker.offset_top = -30
	_hitmarker.offset_bottom = 30
	_hitmarker.visible = false
	root.add_child(_hitmarker)

	var cross := _label("+", 26, Color(1, 1, 1, 0.9), true)
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cross.anchor_left = 0.5
	cross.anchor_right = 0.5
	cross.anchor_top = 0.5
	cross.anchor_bottom = 0.5
	cross.offset_left = -20
	cross.offset_right = 20
	cross.offset_top = -24
	cross.offset_bottom = 24
	root.add_child(cross)

	# Тосты сверху по центру.
	_toast_box = VBoxContainer.new()
	_toast_box.anchor_left = 0.5
	_toast_box.anchor_right = 0.5
	_toast_box.offset_left = -240
	_toast_box.offset_right = 240
	_toast_box.offset_top = 64
	_toast_box.offset_bottom = 64
	_toast_box.add_theme_constant_override("separation", 6)
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast_box)

	_danger_label = _label("", 20, COL_DANGER, true)
	_danger_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_danger_label.anchor_left = 0.5
	_danger_label.anchor_right = 0.5
	_danger_label.offset_left = -220
	_danger_label.offset_right = 220
	_danger_label.offset_top = 120
	_danger_label.offset_bottom = 152
	_danger_label.visible = false
	root.add_child(_danger_label)

	_hint_pill = _pill()
	_hint_pill.anchor_left = 0.5
	_hint_pill.anchor_right = 0.5
	_hint_pill.anchor_top = 1.0
	_hint_pill.anchor_bottom = 1.0
	_hint_pill.offset_left = -280
	_hint_pill.offset_right = 280
	_hint_pill.offset_top = -146
	_hint_pill.offset_bottom = -106
	_hint_label = _label("", 15, COL_TEXT)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_pill.add_child(_hint_label)
	_hint_pill.visible = false
	root.add_child(_hint_pill)

	_lock_hint_pill = _pill()
	_lock_hint_pill.anchor_left = 0.5
	_lock_hint_pill.anchor_right = 0.5
	_lock_hint_pill.anchor_top = 1.0
	_lock_hint_pill.anchor_bottom = 1.0
	_lock_hint_pill.offset_left = -300
	_lock_hint_pill.offset_right = 300
	_lock_hint_pill.offset_top = -196
	_lock_hint_pill.offset_bottom = -156
	var lock_label := _label("Кликните по экрану, чтобы продолжить", 15, COL_TEXT)
	lock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lock_hint_pill.add_child(lock_label)
	_lock_hint_pill.visible = false
	root.add_child(_lock_hint_pill)

	_help_pill = _pill()
	_help_pill.anchor_right = 1.0
	_help_pill.anchor_top = 1.0
	_help_pill.anchor_bottom = 1.0
	_help_pill.offset_left = -340
	_help_pill.offset_right = -12
	_help_pill.offset_top = -238
	_help_pill.offset_bottom = -110
	var help_label := _label(_controls_text(), 14, COL_TEXT)
	help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_pill.add_child(help_label)
	_help_pill.visible = false
	root.add_child(_help_pill)

	# Миникарта справа вверху.
	_minimap = Minimap.new()
	_minimap.name = "Minimap"
	_minimap.anchor_left = 1.0
	_minimap.anchor_right = 1.0
	_minimap.offset_left = -162
	_minimap.offset_right = -12
	_minimap.offset_top = 10
	_minimap.offset_bottom = 160
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_minimap)

	# Ветер/шум слева от тостов (ставит main каждые 0.25 с).
	_wind_widget = WindIndicator.new()
	_wind_widget.name = "WindIndicator"
	_wind_widget.anchor_left = 0.5
	_wind_widget.anchor_right = 0.5
	_wind_widget.offset_left = -335
	_wind_widget.offset_right = -258
	_wind_widget.offset_top = 8
	_wind_widget.offset_bottom = 82
	_wind_widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_wind_widget)
	_zone_label = _label("", 13, COL_MUTED)
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_label.anchor_left = 0.5
	_zone_label.anchor_right = 0.5
	_zone_label.offset_left = -335
	_zone_label.offset_right = -258
	_zone_label.offset_top = 84
	_zone_label.offset_bottom = 106
	_zone_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_zone_label)


func _controls_text() -> String:
	if touch_mode:
		return "Джойстик слева — движение (до края — бег), свайп справа — обзор.\n«Огонь» — выстрел, «Цель» — прицеливание, «Присед» — тихо подобраться."
	return "WASD — движение · Shift — бег · мышь — обзор · ПКМ — прицеливание\nЛКМ — выстрел · 1/2/3 — оружие · R — перезарядка · B — магазин\nV — деревня · F — машина · C — присед · T — фонарь · N — карта\nH — справка · Esc — пауза · F9 — скриншот"


## Большая карта: затемнение + карта во весь экран с полями + кнопка закрытия.
func _build_bigmap() -> void:
	_bigmap_root = Control.new()
	_bigmap_root.name = "BigMapRoot"
	_full_rect(_bigmap_root)
	_bigmap_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.02, 0.55)
	_full_rect(dim)
	_bigmap_root.add_child(dim)
	_bigmap = BigMap.new()
	_bigmap.name = "BigMap"
	_bigmap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bigmap.offset_left = 56.0
	_bigmap.offset_top = 48.0
	_bigmap.offset_right = -56.0
	_bigmap.offset_bottom = -88.0
	_bigmap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bigmap_root.add_child(_bigmap)
	var close_btn := _button("Закрыть карту (N)", true)
	close_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	close_btn.offset_left = -115.0
	close_btn.offset_right = 115.0
	close_btn.offset_top = -68.0
	close_btn.offset_bottom = -14.0
	close_btn.pressed.connect(_on_ui_click)
	close_btn.pressed.connect(func() -> void: toggle_bigmap())
	_bigmap_root.add_child(close_btn)
	_bigmap_root.visible = false
	add_child(_bigmap_root)


## Переключить большую карту (N / сенсорная «Карта»); main глушит джойстик.
func toggle_bigmap() -> void:
	if _bigmap_root == null:
		return
	_bigmap_open = not _bigmap_open
	_bigmap_root.visible = _bigmap_open
	if _bigmap_open and _bigmap != null:
		_bigmap.player_pos = _last_player_pos
		_bigmap.points = _last_points
		_bigmap.show_player = true
		_bigmap.queue_redraw()
	bigmap_toggled.emit(_bigmap_open)


func is_bigmap_open() -> bool:
	return _bigmap_open


## Вырезы экрана: все полноэкранные корни HUD сдвигаем внутрь safe area.
func _apply_safe_area() -> void:
	var win := get_viewport().get_visible_rect().size
	if win.x <= 0.0 or win.y <= 0.0:
		return
	var safe := DisplayServer.get_display_safe_area()
	var l := clampf(float(safe.position.x), 0.0, win.x)
	var t := clampf(float(safe.position.y), 0.0, win.y)
	var r := clampf(float(safe.position.x + safe.size.x), 0.0, win.x)
	var b := clampf(float(safe.position.y + safe.size.y), 0.0, win.y)
	for c in get_children():
		if c is Control:
			var ctl := c as Control
			ctl.offset_left = l
			ctl.offset_top = t
			ctl.offset_right = -(win.x - r)
			ctl.offset_bottom = -(win.y - b)


## Размер сенсорных кнопок из настроек (0.8..1.35).
func apply_touch_button_scale(sc: float) -> void:
	_touch_btn_scale = clampf(sc, 0.8, 1.35)
	for b in _touch_buttons:
		b.custom_minimum_size.y = 52.0 * _touch_btn_scale
	if _fire_btn != null and is_instance_valid(_fire_btn):
		var s := 108.0 * _touch_btn_scale
		_fire_btn.offset_left = -20.0 - s
		_fire_btn.offset_right = -20.0
		_fire_btn.offset_top = -32.0 - s
		_fire_btn.offset_bottom = -32.0
		_fire_btn.custom_minimum_size = Vector2(s, s)
	if _aim_btn != null and is_instance_valid(_aim_btn):
		var s2 := 108.0 * _touch_btn_scale
		_aim_btn.offset_left = -20.0 - s2
		_aim_btn.offset_right = -20.0
		_aim_btn.offset_top = -32.0 - s2 - 12.0 - s2
		_aim_btn.offset_bottom = -32.0 - s2 - 12.0
		_aim_btn.custom_minimum_size = Vector2(s2, s2)


# ------------------------------------------------------------- сенсорный UI

func _build_touch_ui() -> void:
	_touch_ui = Control.new()
	_touch_ui.name = "TouchUI"
	_full_rect(_touch_ui)
	_touch_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_touch_ui)

	_joystick = Joystick.new()
	_joystick.name = "Joystick"
	_joystick.anchor_top = 1.0
	_joystick.anchor_bottom = 1.0
	_joystick.offset_left = 16
	_joystick.offset_right = 196
	_joystick.offset_top = -196
	_joystick.offset_bottom = -16
	_touch_ui.add_child(_joystick)

	var fire_btn := _button("Огонь", true)
	fire_btn.custom_minimum_size = Vector2(96, 96)
	fire_btn.add_theme_font_size_override("font_size", 19)
	fire_btn.anchor_left = 1.0
	fire_btn.anchor_right = 1.0
	fire_btn.anchor_top = 1.0
	fire_btn.anchor_bottom = 1.0
	fire_btn.offset_left = -128
	fire_btn.offset_right = -20
	fire_btn.offset_top = -140
	fire_btn.offset_bottom = -32
	_fire_btn = fire_btn
	fire_btn.button_down.connect(_on_fire_down)
	fire_btn.button_up.connect(_on_fire_up)
	_touch_ui.add_child(fire_btn)
	_touch_buttons.append(fire_btn)

	_harvest_btn = _button("Разделать")
	_harvest_btn.custom_minimum_size = Vector2(96, 64)
	_harvest_btn.anchor_left = 1.0
	_harvest_btn.anchor_right = 1.0
	_harvest_btn.anchor_top = 1.0
	_harvest_btn.anchor_bottom = 1.0
	_harvest_btn.offset_left = -240
	_harvest_btn.offset_right = -140
	_harvest_btn.offset_top = -140
	_harvest_btn.offset_bottom = -32
	_harvest_btn.button_down.connect(func() -> void: Input.action_press("harvest"))
	_harvest_btn.button_up.connect(func() -> void: Input.action_release("harvest"))
	_harvest_btn.visible = false
	_touch_ui.add_child(_harvest_btn)

	_aim_btn = _button("Цель")
	_aim_btn.custom_minimum_size = Vector2(96, 96)
	_aim_btn.add_theme_font_size_override("font_size", 18)
	_aim_btn.anchor_left = 1.0
	_aim_btn.anchor_right = 1.0
	_aim_btn.anchor_top = 1.0
	_aim_btn.anchor_bottom = 1.0
	_aim_btn.offset_left = -128
	_aim_btn.offset_right = -20
	_aim_btn.offset_top = -262
	_aim_btn.offset_bottom = -152
	_aim_btn.button_down.connect(func() -> void: aim_changed.emit(true))
	_aim_btn.button_up.connect(func() -> void: aim_changed.emit(false))
	_touch_ui.add_child(_aim_btn)
	_touch_buttons.append(_aim_btn)

	var column := VBoxContainer.new()
	column.anchor_left = 1.0
	column.anchor_right = 1.0
	column.anchor_top = 0.5
	column.anchor_bottom = 0.5
	column.offset_left = -130
	column.offset_right = -16
	column.offset_top = -272
	column.offset_bottom = 272
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_ui.add_child(column)

	var defs: Array = [
		["Оружие", "weapon"],
		["Магазин", "shop"],
		["Дом", "village"],
		["Машина", "car"],
		["Пауза", "pause"],
		["Присед", "crouch"],
		["Фонарь", "flash"],
		["Карта", "map"],
		["Приманка", "bait"],
		["Засидка", "blind"],
	]
	for def in defs:
		var b := _button(def[0])
		b.custom_minimum_size = Vector2(0, 52)
		b.pressed.connect(_on_ui_click)
		match def[1]:
			"weapon":
				b.pressed.connect(func() -> void: weapon_requested.emit())
			"shop":
				b.pressed.connect(func() -> void: shop_requested.emit())
			"village":
				b.pressed.connect(func() -> void: village_requested.emit())
			"car":
				b.pressed.connect(func() -> void: car_requested.emit())
			"pause":
				b.pressed.connect(func() -> void: pause_requested.emit())
			"crouch":
				b.pressed.connect(func() -> void: crouch_requested.emit())
			"flash":
				b.pressed.connect(func() -> void: flashlight_requested.emit())
			"map":
				b.pressed.connect(func() -> void: toggle_bigmap())
			"bait":
				b.pressed.connect(func() -> void: bait_requested.emit())
			"blind":
				b.pressed.connect(func() -> void: blind_requested.emit())
		column.add_child(b)
		_touch_buttons.append(b)

	_touch_ui.visible = false


# --------------------------------------------------------------------- меню

func _make_menu() -> Dictionary:
	var root := Control.new()
	_full_rect(root)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.04, 0.72)
	_full_rect(dim)
	root.add_child(dim)
	var center := CenterContainer.new()
	_full_rect(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(430, 0)
	panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, 18, Color(1, 1, 1, 0.10), 1, 26.0))
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)
	add_child(root)
	return {"root": root, "vbox": vbox}


func _center_label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := _label(text, size, color, bold)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(380, 0)
	return l


## Строка настройки паузы: подпись + слайдер. on_end(v, commit):
## применение живьём при движении, сохранение в сейв — по drag_ended.
func _add_slider_row(parent: VBoxContainer, text: String, minv: float, maxv: float, value: float, on_end: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lab := _label(text, 14, COL_MUTED)
	lab.custom_minimum_size = Vector2(200, 0)
	row.add_child(lab)
	var sl := HSlider.new()
	sl.min_value = minv
	sl.max_value = maxv
	sl.step = 0.05
	sl.value = value
	sl.custom_minimum_size = Vector2(170, 52)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.value_changed.connect(func(v: float) -> void: on_end.call(v, false))
	sl.drag_ended.connect(func(_c: bool) -> void: on_end.call(sl.value, true))
	row.add_child(sl)
	parent.add_child(row)
	return sl


func _build_menus() -> void:
	# Стартовое меню.
	var start := _make_menu()
	_start_root = start["root"]
	var sv: VBoxContainer = start["vbox"]
	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(_label("Охота ", 42, COL_TEXT, true))
	title_row.add_child(_label("3D", 42, COL_ACCENT, true))
	sv.add_child(title_row)
	sv.add_child(_center_label("Броди по лесу, стреляй в зверей, продавай добычу и улучшай снаряжение", 15, COL_MUTED))
	var play_btn := _button("Играть", true)
	play_btn.custom_minimum_size = Vector2(240, 56)
	play_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	play_btn.pressed.connect(_on_ui_click)
	play_btn.pressed.connect(func() -> void: play_requested.emit())
	sv.add_child(play_btn)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sound_btn := _button("Звук: вкл")
	sound_btn.custom_minimum_size = Vector2(180, 52)
	sound_btn.pressed.connect(_on_ui_click)
	sound_btn.pressed.connect(func() -> void: sound_toggle_requested.emit())
	row.add_child(sound_btn)
	_sound_buttons.append(sound_btn)
	var quality_btn := _button("Качество: …")
	quality_btn.custom_minimum_size = Vector2(190, 52)
	quality_btn.pressed.connect(_on_ui_click)
	quality_btn.pressed.connect(func() -> void: quality_cycle_requested.emit())
	row.add_child(quality_btn)
	_quality_buttons.append(quality_btn)
	sv.add_child(row)
	sv.add_child(_center_label(_controls_text(), 14, COL_MUTED))
	sv.add_child(_center_label("Версия " + String(ProjectSettings.get_setting("application/config/version", "0.2.0")), 12, COL_MUTED))
	_start_note = _center_label("", 12, COL_MUTED)
	_start_note.visible = false
	sv.add_child(_start_note)
	_start_root.visible = false

	# Пауза.
	var pause := _make_menu()
	_pause_root = pause["root"]
	var pv: VBoxContainer = pause["vbox"]
	pv.add_child(_center_label("Пауза", 32, COL_TEXT, true))
	var resume_btn := _button("Продолжить", true)
	resume_btn.pressed.connect(_on_ui_click)
	resume_btn.pressed.connect(func() -> void: resume_requested.emit())
	pv.add_child(resume_btn)
	var p_quality := _button("Качество: …")
	p_quality.pressed.connect(_on_ui_click)
	p_quality.pressed.connect(func() -> void: quality_cycle_requested.emit())
	pv.add_child(p_quality)
	_quality_buttons.append(p_quality)
	var p_sound := _button("Звук: вкл")
	p_sound.pressed.connect(_on_ui_click)
	p_sound.pressed.connect(func() -> void: sound_toggle_requested.emit())
	pv.add_child(p_sound)
	var p_perf := _button("Производительность: выкл")
	p_perf.pressed.connect(_on_ui_click)
	p_perf.pressed.connect(func() -> void:
		GameState.perf_overlay_on = not GameState.perf_overlay_on
		GameState.save()
		set_perf_visible(GameState.perf_overlay_on))
	pv.add_child(p_perf)
	_perf_buttons.append(p_perf)
	var p_report := _button("Скопировать отчёт о производительности")
	p_report.pressed.connect(_on_ui_click)
	p_report.pressed.connect(copy_perf_report)
	pv.add_child(p_report)
	# Настройки под себя (блок 5): чувствительность, громкости, размер кнопок.
	_add_slider_row(pv, "Чувствительность обзора", 0.4, 2.0, GameState.mouse_sens, func(v: float, commit: bool) -> void:
		GameState.mouse_sens = v
		if commit:
			GameState.save())
	_add_slider_row(pv, "Громкость общая", 0.0, 1.0, GameState.vol_master, func(v: float, commit: bool) -> void:
		GameState.vol_master = v
		Sfx.set_volumes(GameState.vol_master, GameState.vol_sfx, GameState.vol_music)
		if commit:
			GameState.save())
	_add_slider_row(pv, "Звуки игры", 0.0, 1.0, GameState.vol_sfx, func(v: float, commit: bool) -> void:
		GameState.vol_sfx = v
		Sfx.set_volumes(GameState.vol_master, GameState.vol_sfx, GameState.vol_music)
		if commit:
			GameState.save())
	_add_slider_row(pv, "Музыка меню", 0.0, 1.0, GameState.vol_music, func(v: float, commit: bool) -> void:
		GameState.vol_music = v
		Sfx.set_volumes(GameState.vol_master, GameState.vol_sfx, GameState.vol_music)
		if commit:
			GameState.save())
	_add_slider_row(pv, "Размер сенсорных кнопок", 0.8, 1.35, GameState.touch_btn_scale, func(v: float, commit: bool) -> void:
		GameState.touch_btn_scale = v
		apply_touch_button_scale(v)
		if commit:
			GameState.save())
	_sound_buttons.append(p_sound)
	var help_btn := _button("Справка")
	help_btn.pressed.connect(_on_ui_click)
	help_btn.pressed.connect(toggle_help)
	pv.add_child(help_btn)
	var reset_btn := _button("Сбросить прогресс")
	reset_btn.add_theme_color_override("font_color", COL_DANGER)
	reset_btn.add_theme_color_override("font_hover_color", COL_DANGER)
	reset_btn.pressed.connect(_on_ui_click)
	reset_btn.pressed.connect(func() -> void: reset_requested.emit())
	pv.add_child(reset_btn)
	_fps_label = _center_label("FPS: —", 14, COL_MUTED)
	pv.add_child(_fps_label)
	_pause_root.visible = false
