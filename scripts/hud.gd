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
signal reload_requested
## Кнопка «Точки съёмки А/Б/В» в паузе (main телепортирует и показывает кадр).
signal screenshot_points_requested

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
var _fire_id: int = -1 ## палец на кнопке «Огонь» (он же ведёт обзор при драге)
var _btns: Dictionary = {} ## имя -> Button/Control перетаскиваемых кнопок
var _base_rects: Dictionary = {} ## имя -> Rect2 базовой раскладки (без сдвигов)
var _ring: RingOverlay
var _action_btn: Button
var _action_kind: String = ""
var _menu_btn: Button
var _menu_panel: PanelContainer
var _pause_btn: Button
var _reload_btn: Button
var _crouch_btn: Button
var _flash_btn: Button
var _map_tap_btn: Button
var _drag_mode: bool = false
var _drag_id: int = -1
var _drag_name: String = ""
var _drag_grab_off := Vector2.ZERO
var _safe_insets := Vector4.ZERO ## (l, t, r, b) safe area в пикселях вьюпорта
var _lefty_btn: Button
var _drag_btn: Button
var _size_slider: HSlider
var _opacity_slider: HSlider
var _shot_root: Control
var _shot_rect: TextureRect
var _shot_label: Label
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
var _last_yaw: float = 0.0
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
	## ФИКСИРОВАННЫЙ джойстик (этап 1): центр всегда в середине зоны, круг не
	## переезжает за пальцем. Касание ловится по индексу внутри зоны, ручка
	## упирается в край (value длина <= 1), у края — бег (HUD смотрит длину).
	var value := Vector2.ZERO
	var use_mouse: bool = false
	var _active_id: int = -1
	var _mouse_down: bool = false
	var _knob := Vector2.ZERO

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _center() -> Vector2:
		return size * 0.5

	func _max_r() -> float:
		return minf(size.x, size.y) * 0.38

	func _draw() -> void:
		var c := _center()
		var r := minf(size.x, size.y) * 0.5
		if r <= 0.0:
			return
		draw_circle(c, r, Color(1, 1, 1, 0.10))
		draw_arc(c, r - 1.5, 0.0, TAU, 40, Color(1, 1, 1, 0.35), 2.0, true)
		var col := Color(1, 1, 1, 0.30)
		if value.length() > 0.92:
			col = Color(0.878, 0.643, 0.294, 0.55) # бег у края круга
		draw_circle(c + _knob, r * 0.34, col)
		draw_arc(c + _knob, r * 0.34, 0.0, TAU, 32, Color(1, 1, 1, 0.55), 2.0, true)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			var t := event as InputEventScreenTouch
			if t.pressed and _active_id == -1:
				_active_id = t.index
				_update(t.position)
				accept_event()
			elif not t.pressed and t.index == _active_id:
				reset_all()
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
					_update(mb.position)
					accept_event()
				elif not mb.pressed and _mouse_down:
					reset_all()
					accept_event()
		elif use_mouse and event is InputEventMouseMotion and _mouse_down:
			var mm := event as InputEventMouseMotion
			_update(mm.position)
			accept_event()

	func _update(local_pos: Vector2) -> void:
		var d := local_pos - _center()
		var max_r := _max_r()
		if max_r <= 0.0:
			return
		if d.length() > max_r:
			d = d.normalized() * max_r
		_knob = d
		var v := Vector2(d.x / max_r, -d.y / max_r)
		if v.length() < 0.12:
			v = Vector2.ZERO
		value = v
		queue_redraw()

	## Сброс касаний (пауза/сворачивание): зовёт HUD.reset_touches().
	func reset_all() -> void:
		_active_id = -1
		_mouse_down = false
		value = Vector2.ZERO
		_knob = Vector2.ZERO
		queue_redraw()


class RingOverlay:
	extends Control
	## Кольцо прогресса перезарядки поверх кнопки (рисует дугу по frac 0..1).
	var frac: float = 0.0

	func _draw() -> void:
		if frac <= 0.0:
			return
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 4.0
		draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * clampf(frac, 0.0, 1.0), 40, Color(0.878, 0.643, 0.294, 0.95), 6.0, true)


func _ready() -> void:
	_load_fonts()
	touch_mode = force_touch_ui or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	_build_hud()
	_build_touch_ui()
	_build_menus()
	_build_bigmap()
	_build_shot_preview()
	_build_perf_panel()
	apply_touch_button_scale(GameState.touch_btn_scale)
	apply_touch_opacity(GameState.touch_opacity)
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
	var player_yaw: float = 0.0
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
				"waypoint":
					draw_colored_polygon(PackedVector2Array([
						c + Vector2(0, -6), c + Vector2(4.5, 0), c + Vector2(0, 6), c + Vector2(-4.5, 0)]),
						Color(1.0, 0.80, 0.25))
				_:
					var col := Color(0.815, 0.902, 0.690)
					if bool(pt.get("aggressive", false)):
						col = Color(0.878, 0.337, 0.247)
					draw_circle(c, 2.6, col)
		if show_player:
			var pc := _map(player_pos)
			var fwd := Vector2(-sin(player_yaw), -cos(player_yaw))
			var per := Vector2(-fwd.y, fwd.x)
			draw_colored_polygon(PackedVector2Array([
				pc + fwd * 8.0, pc - fwd * 4.0 + per * 5.0, pc - fwd * 4.0 - per * 5.0]),
				Color(0.545, 0.831, 0.314))


class BigMap:
	extends Control
	## Большая карта: масштаб щипком, перетаскивание, тап ставит путевую
	## метку (signal waypoint_picked). Преобразования координат — статики
	## GameHud.map_* (покрыты тестами). Данные — из set_minimap.
	signal waypoint_picked(world: Vector3)

	var player_pos := Vector3.ZERO
	var player_yaw: float = 0.0
	var points: Array = []
	var show_player: bool = false
	var waypoint_xz := Vector2.ZERO
	var has_waypoint: bool = false
	var zoom: float = 1.6
	var pan := Vector2.ZERO
	var _touches: Dictionary = {} ## index -> локальная позиция
	var _pinch_dist: float = 0.0
	var _pinch_zoom: float = 1.6
	var _pinch_anchor := Vector2.ZERO ## базовая точка под серединой щипка
	var _down_pos := Vector2.ZERO
	var _down_msec: int = 0
	var _dragged: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func reset_view() -> void:
		zoom = 1.6
		pan = Vector2.ZERO
		focus_on(player_pos)

	func focus_on(world: Vector3) -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		pan = -(GameHud.map_base_point(world, size) - size * 0.5) * zoom
		queue_redraw()

	func _s(w: Vector3) -> Vector2:
		return GameHud.map_world_to_screen(w, size, zoom, pan)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.07, 0.05, 0.92), true)
		if size.x > 0.0 and size.y > 0.0:
			_draw_terrain_cells()
			_draw_grid()
		for pt in points:
			var kind := String(pt.get("kind", "animal"))
			var pos: Vector3 = pt.get("pos", Vector3.ZERO)
			var c := _s(pos)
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
		if has_waypoint:
			var wp := Vector3(waypoint_xz.x, 0.0, waypoint_xz.y)
			var wc := _s(wp)
			draw_colored_polygon(PackedVector2Array([
				wc + Vector2(0, -11), wc + Vector2(8, 0), wc + Vector2(0, 11), wc + Vector2(-8, 0)]),
				Color(1.0, 0.80, 0.25))
			draw_arc(wc, 15.0, 0.0, TAU, 28, Color(1.0, 0.80, 0.25, 0.7), 2.0, true)
			var font := get_theme_default_font()
			if font != null:
				var dist := int(player_pos.distance_to(wp))
				draw_string(font, wc + Vector2(12, -8), "%d м" % dist, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.85, 0.35))
		if show_player:
			var pc := _s(player_pos)
			var fwd := Vector2(-sin(player_yaw), -cos(player_yaw))
			var per := Vector2(-fwd.y, fwd.x)
			draw_colored_polygon(PackedVector2Array([
				pc + fwd * 16.0, pc - fwd * 8.0 + per * 9.0, pc - fwd * 8.0 - per * 9.0]),
				Color(0.545, 0.831, 0.314))
		var font2 := get_theme_default_font()
		if font2 != null:
			draw_string(font2, Vector2(10, size.y - 58.0), "Тап по карте — путевая метка · щипок — масштаб · тяни — сдвиг", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.9))
			draw_string(font2, Vector2(10, size.y - 36.0), "Оранжевый квадрат — магазин, синий — машина,", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.85))
			draw_string(font2, Vector2(10, size.y - 14.0), "точки — звери (красные — опасные), жёлтый круг — цель собаки", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.85))

	func _draw_terrain_cells() -> void:
		# Клетки 40 м: оттенок по высоте (вода ниже WATER_Y, холмы бурее).
		var view := Rect2(Vector2.ZERO, size)
		for gx in range(-200, 200, 40):
			for gz in range(-200, 200, 40):
				var a := _s(Vector3(gx, 0, gz))
				var b := _s(Vector3(gx + 40, 0, gz + 40))
				var r := Rect2(minf(a.x, b.x), minf(a.y, b.y), absf(b.x - a.x), absf(b.y - a.y))
				if not view.intersects(r):
					continue
				var h := TerrainMath.height_at(gx + 20.0, gz + 20.0)
				var col: Color
				if h < TerrainMath.WATER_Y + 0.05:
					col = Color(0.20, 0.32, 0.42)
				else:
					var t := clampf((h + 2.0) / 14.0, 0.0, 1.0)
					col = Color(0.24, 0.34, 0.18).lerp(Color(0.45, 0.38, 0.26), t)
				draw_rect(r, col, true)

	func _draw_grid() -> void:
		for g in range(-200, 201, 100):
			var a1 := _s(Vector3(g, 0, -200))
			var a2 := _s(Vector3(g, 0, 200))
			draw_line(a1, a2, Color(1, 1, 1, 0.12), 1.0)
			var b1 := _s(Vector3(-200, 0, g))
			var b2 := _s(Vector3(200, 0, g))
			draw_line(b1, b2, Color(1, 1, 1, 0.12), 1.0)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			var t := event as InputEventScreenTouch
			if t.pressed:
				_touches[t.index] = t.position
				if _touches.size() == 1:
					_down_pos = t.position
					_down_msec = Time.get_ticks_msec()
					_dragged = false
				elif _touches.size() == 2:
					var pts: Array = _touches.values()
					_pinch_dist = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
					_pinch_zoom = zoom
					var mid: Vector2 = (pts[0] + pts[1]) * 0.5
					_pinch_anchor = (mid - size * 0.5 - pan) / maxf(zoom, 0.001) + size * 0.5
					_dragged = true
				accept_event()
			else:
				var was_single := _touches.size() == 1 and _touches.has(t.index)
				_touches.erase(t.index)
				if was_single and not _dragged and Time.get_ticks_msec() - _down_msec < 400:
					var w := GameHud.map_screen_to_world(t.position, size, zoom, pan)
					waypoint_xz = Vector2(clampf(w.x, -200.0, 200.0), clampf(w.z, -200.0, 200.0))
					has_waypoint = true
					waypoint_picked.emit(Vector3(waypoint_xz.x, 0.0, waypoint_xz.y))
					queue_redraw()
				accept_event()
		elif event is InputEventScreenDrag:
			var d := event as InputEventScreenDrag
			if _touches.has(d.index):
				_touches[d.index] = d.position
			if _touches.size() == 2:
				var pts2: Array = _touches.values()
				var mid2: Vector2 = (pts2[0] + pts2[1]) * 0.5
				var dist := (pts2[0] as Vector2).distance_to(pts2[1] as Vector2)
				if _pinch_dist > 1.0:
					zoom = clampf(_pinch_zoom * dist / _pinch_dist, 1.0, 6.0)
				pan = mid2 - size * 0.5 - (_pinch_anchor - size * 0.5) * zoom
				_dragged = true
			elif _touches.size() == 1 and d.index == _touches.keys()[0]:
				pan += d.relative
				if d.position.distance_to(_down_pos) > 12.0:
					_dragged = true
			pan.x = clampf(pan.x, -size.x, size.x)
			pan.y = clampf(pan.y, -size.y, size.y)
			queue_redraw()
			accept_event()


## Базовая точка карты (без масштаба/сдвига): мир 400x400 м -> размер контрола.
static func map_base_point(w: Vector3, size: Vector2) -> Vector2:
	return Vector2((w.x + 200.0) / 400.0 * size.x, (w.z + 200.0) / 400.0 * size.y)


static func map_world_to_screen(w: Vector3, size: Vector2, zoom: float, pan: Vector2) -> Vector2:
	return size * 0.5 + (map_base_point(w, size) - size * 0.5) * zoom + pan


static func map_screen_to_world(scr: Vector2, size: Vector2, zoom: float, pan: Vector2) -> Vector3:
	var base := (scr - size * 0.5 - pan) / maxf(zoom, 0.001) + size * 0.5
	return Vector3(base.x / maxf(size.x, 1.0) * 400.0 - 200.0, 0.0,
		base.y / maxf(size.y, 1.0) * 400.0 - 200.0)


# -------------------------------------------------------------- сенсорный обзор

func _input(event: InputEvent) -> void:
	if not touch_mode:
		return
	# Перетаскивание кнопок в настройках работает и при открытой паузе.
	if _drag_mode and _input_drag_edit(event):
		return
	if touch_ui_blocked:
		return
	if (_start_root != null and _start_root.visible) or (_pause_root != null and _pause_root.visible):
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			# Палец на «Огне»: тот же палец может вести обзор при драге.
			if _fire_id == -1 and _fire_btn != null and _fire_btn.visible and _fire_btn.get_global_rect().has_point(t.position):
				_fire_id = t.index
				return
			if _look_id == -1 and not _is_ui_touch(t.position):
				_look_id = t.index
		else:
			if t.index == _look_id:
				_look_id = -1
			if t.index == _fire_id:
				_fire_id = -1
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _look_id or d.index == _fire_id:
			# Чувствительность свайпа как в старом коде (Po = 0.0042);
			# множитель из настроек применяет main в _on_look_delta.
			look_delta.emit(d.relative * 0.0042)


## Режим перетаскивания кнопок (настройка в паузе): ведём кнопку за палец,
## сдвиг от базовой раскладки пишем в GameState.touch_layout и в сейв.
func _input_drag_edit(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _drag_id == -1:
			for name in _btns.keys():
				var b := _btns[name] as Control
				if b != null and b.visible and b.get_global_rect().has_point(t.position):
					_drag_id = t.index
					_drag_name = String(name)
					_drag_grab_off = b.position - t.position
					get_viewport().set_input_as_handled()
					return true
		elif not t.pressed and t.index == _drag_id:
			_drag_id = -1
			if _drag_name != "" and _btns.has(_drag_name) and _base_rects.has(_drag_name):
				var b2 := _btns[_drag_name] as Control
				var base := _base_rects[_drag_name] as Rect2
				var delta := b2.position - base.position
				if delta.length() > 1.0:
					GameState.touch_layout[_drag_name] = [delta.x, delta.y]
				else:
					GameState.touch_layout.erase(_drag_name)
				GameState.save()
			_drag_name = ""
			get_viewport().set_input_as_handled()
			return true
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _drag_id and _btns.has(_drag_name):
			var b3 := _btns[_drag_name] as Control
			var vp := get_viewport().get_visible_rect().size
			var np := d.position + _drag_grab_off
			np.x = clampf(np.x, 0.0, maxf(0.0, vp.x - b3.size.x))
			np.y = clampf(np.y, 0.0, maxf(0.0, vp.y - b3.size.y))
			b3.position = np
			get_viewport().set_input_as_handled()
			return true
	return false


## Сброс всех касаний (пауза/сворачивание приложения): джойстик, обзор,
## огонь и перетаскивание отпускают пальцы разом.
func reset_touches() -> void:
	_look_id = -1
	_fire_id = -1
	_drag_id = -1
	_drag_name = ""
	fire_pressed = false
	if _joystick != null:
		_joystick.reset_all()
	if _fire_btn != null and is_instance_valid(_fire_btn):
		_fire_btn.button_pressed = false


func _is_ui_touch(pos: Vector2) -> bool:
	if _joystick != null and _joystick.visible and _joystick.get_global_rect().has_point(pos):
		return true
	if _minimap != null and _minimap.visible and _minimap.get_global_rect().has_point(pos):
		return true
	if _menu_panel != null and _menu_panel.visible and _menu_panel.get_global_rect().has_point(pos):
		return true
	for b in _touch_buttons:
		if is_instance_valid(b) and b.visible and b.get_global_rect().has_point(pos):
			return true
	return false


## Контекстная кнопка «Действие» вместо постоянных Магазин/Дом/Машина:
## kind = "" прячет кнопку; shop/car/blind эмитят старые сигналы main.
func set_action_context(kind: String, text: String) -> void:
	_action_kind = kind
	if _action_btn != null:
		_action_btn.visible = kind != ""
		if text != "" and _action_btn.text != text:
			_action_btn.text = text


func _on_action_pressed() -> void:
	match _action_kind:
		"shop":
			shop_requested.emit()
		"village":
			village_requested.emit()
		"car":
			car_requested.emit()
		"blind":
			blind_requested.emit()


## Доля перезарядки для кольца на кнопке (кормит main из Weapon).
func set_reload_frac(f: float) -> void:
	if _ring != null and not is_equal_approx(_ring.frac, f):
		_ring.frac = f
		_ring.queue_redraw()


func _set_toggle_tint(btn: Button, on: bool) -> void:
	if btn == null:
		return
	if on:
		btn.add_theme_color_override("font_color", COL_ACCENT)
	else:
		btn.remove_theme_color_override("font_color")


func set_crouch_on(on: bool) -> void:
	_set_toggle_tint(_crouch_btn, on)


func set_flash_on(on: bool) -> void:
	_set_toggle_tint(_flash_btn, on)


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
	reset_touches()
	_pause_root.visible = true
	_refresh_setting_buttons()
	_refresh_touch()


func hide_menus() -> void:
	_start_root.visible = false
	_pause_root.visible = false
	if _drag_mode:
		_set_drag_mode(false)
	_refresh_touch()


func _refresh_touch() -> void:
	_touch_ui.visible = touch_mode and (_drag_mode or (not touch_ui_blocked and not _start_root.visible and not _pause_root.visible))


func set_touch_ui_blocked(value: bool) -> void:
	touch_ui_blocked = value
	_refresh_touch()


func set_minimap(player_position: Vector3, minimap_points: Array, show: bool = true, player_yaw: float = 0.0) -> void:
	_last_player_pos = player_position
	_last_yaw = player_yaw
	_last_points = minimap_points
	var pts := minimap_points.duplicate()
	if GameState.has_waypoint:
		pts.append({"kind": "waypoint", "pos": Vector3(GameState.waypoint_xz.x, 0.0, GameState.waypoint_xz.y)})
	if _minimap != null:
		_minimap.player_pos = player_position
		_minimap.player_yaw = player_yaw
		_minimap.points = pts
		_minimap.show_player = show
		_minimap.queue_redraw()
	if _bigmap != null and _bigmap_root != null and _bigmap_root.visible:
		_bigmap.player_pos = player_position
		_bigmap.player_yaw = player_yaw
		_bigmap.points = pts
		_bigmap.show_player = show
		_bigmap.waypoint_xz = GameState.waypoint_xz
		_bigmap.has_waypoint = GameState.has_waypoint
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
	_minimap.set_meta("skip_safe", true)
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
	_bigmap_root.set_meta("skip_safe", true)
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
	_bigmap.mouse_filter = Control.MOUSE_FILTER_STOP
	_bigmap_root.add_child(_bigmap)
	_bigmap.waypoint_picked.connect(_on_waypoint_picked)
	var close_btn := _button("Закрыть карту (N)", true)
	close_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	close_btn.offset_left = -115.0
	close_btn.offset_right = 115.0
	close_btn.offset_top = -68.0
	close_btn.offset_bottom = -14.0
	close_btn.pressed.connect(_on_ui_click)
	close_btn.pressed.connect(func() -> void: toggle_bigmap())
	_bigmap_root.add_child(close_btn)
	var clear_btn := _button("Сбросить метку", true)
	clear_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	clear_btn.offset_left = -352.0
	clear_btn.offset_right = -127.0
	clear_btn.offset_top = -68.0
	clear_btn.offset_bottom = -14.0
	clear_btn.pressed.connect(_on_ui_click)
	clear_btn.pressed.connect(_on_clear_waypoint)
	_bigmap_root.add_child(clear_btn)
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
		_bigmap.player_yaw = _last_yaw
		_bigmap.points = _last_points
		_bigmap.show_player = true
		_bigmap.waypoint_xz = GameState.waypoint_xz
		_bigmap.has_waypoint = GameState.has_waypoint
		_bigmap.reset_view()
		_bigmap.queue_redraw()
	bigmap_toggled.emit(_bigmap_open)


func _on_waypoint_picked(w: Vector3) -> void:
	GameState.waypoint_xz = Vector2(w.x, w.z)
	GameState.has_waypoint = true
	GameState.save()
	toast("Путевая метка: %d м" % int(_last_player_pos.distance_to(w)), 2.5)


func _on_clear_waypoint() -> void:
	GameState.has_waypoint = false
	GameState.save()
	if _bigmap != null:
		_bigmap.has_waypoint = false
		_bigmap.queue_redraw()
	toast("Путевая метка сброшена", 1.8)


func is_bigmap_open() -> bool:
	return _bigmap_open


## Превью кадра точки съёмки (А/Б/В): кадр на весь экран, пользователь
## снимает его кнопками телефона; PNG также лежит в user://shots/.
func _build_shot_preview() -> void:
	_shot_root = Control.new()
	_shot_root.name = "ShotRoot"
	_full_rect(_shot_root)
	_shot_root.set_meta("skip_safe", true)
	_shot_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.88)
	_full_rect(bg)
	_shot_root.add_child(bg)
	_shot_rect = TextureRect.new()
	_shot_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shot_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shot_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_shot_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shot_root.add_child(_shot_rect)
	_shot_label = _label("", 17, COL_TEXT)
	_shot_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_shot_label.offset_left = -440.0
	_shot_label.offset_right = 440.0
	_shot_label.offset_top = 12.0
	_shot_label.offset_bottom = 66.0
	_shot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shot_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shot_root.add_child(_shot_label)
	var close_btn := _button("Закрыть", true)
	close_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	close_btn.offset_left = -110.0
	close_btn.offset_right = 110.0
	close_btn.offset_top = -76.0
	close_btn.offset_bottom = -18.0
	close_btn.pressed.connect(_on_ui_click)
	close_btn.pressed.connect(_close_shot)
	_shot_root.add_child(close_btn)
	_shot_root.visible = false
	add_child(_shot_root)


func show_shot_preview(tex: Texture2D, caption: String) -> void:
	if _shot_root == null:
		_build_shot_preview()
	_shot_rect.texture = tex
	_shot_label.text = caption
	_shot_root.visible = true
	touch_ui_blocked = true
	_refresh_touch()


func _close_shot() -> void:
	if _shot_root != null:
		_shot_root.visible = false
	touch_ui_blocked = false
	_refresh_touch()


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
	_safe_insets = Vector4(l, t, win.x - r, win.y - b)
	for c in get_children():
		if c is Control:
			var ctl := c as Control
			# Полноэкранные затемнения (меню/карта/превью) НЕ сдвигаем: иначе
			# полоса у выреза остаётся без затемнения. TouchUI тоже на месте —
			# вырезы учитывает touch_layout через _safe_insets.
			if bool(ctl.get_meta("skip_safe", false)):
				continue
			ctl.offset_left = l
			ctl.offset_top = t
			ctl.offset_right = -(win.x - r)
			ctl.offset_bottom = -(win.y - b)
	apply_touch_layout()


## Раскладка сенсорного управления (этап 1, схема стр. 3 задания):
## rect'ы в пикселях вьюпорта; lefty зеркалит по X; sc — масштаб кнопок;
## insets (l, t, r, b) — вырезы экрана. Никаких наложений при sc=1
## на 19.5:9 / 20:9 / 16:9 (покрыто тестом touch_layout).
static func touch_layout(vp: Vector2, lefty: bool, sc: float = 1.0, insets: Vector4 = Vector4.ZERO) -> Dictionary:
	var x0 := insets.x
	var y0 := insets.y
	var x1 := vp.x - insets.z
	var y1 := vp.y - insets.w
	var u := clampf((y1 - y0) / 720.0, 0.4, 2.0)
	# Если масштаб кнопок большой — колонка не должна достать до миникарты.
	var stack_h := (118.0 + 84.0 + 84.0 + 76.0 + 76.0) * sc + 14.0 + 14.0 + 12.0 + 12.0 + 28.0
	var avail := (y1 - y0) - (12.0 + 150.0 + 16.0)
	if stack_h * u > avail and avail > 0.0:
		u *= avail / (stack_h * u)
	var out := {}
	var fire := 118.0 * u * sc
	var mid := 84.0 * u * sc
	var small := 76.0 * u * sc
	var fx := x1 - 20.0 * u - fire
	var fy := y1 - 28.0 * u - fire
	out["joystick"] = Rect2(x0 + 18.0 * u, y1 - 18.0 * u - 190.0 * u * sc, 190.0 * u * sc, 190.0 * u * sc)
	out["fire"] = Rect2(fx, fy, fire, fire)
	var ry := fy - 14.0 * u - mid
	out["reload"] = Rect2(x1 - 20.0 * u - mid, ry, mid, mid)
	var ay := ry - 14.0 * u - mid
	out["aim"] = Rect2(x1 - 20.0 * u - mid, ay, mid, mid)
	var cy := ay - 12.0 * u - small
	out["crouch"] = Rect2(x1 - 20.0 * u - small, cy, small, small)
	var ly := cy - 12.0 * u - small
	out["flash"] = Rect2(x1 - 20.0 * u - small, ly, small, small)
	var act := 100.0 * u * sc
	out["action"] = Rect2(fx - 14.0 * u - act, fy + fire - act, act, act)
	var harv_h := 64.0 * u * sc
	out["harvest"] = Rect2(fx - 14.0 * u - act, fy - 12.0 * u - harv_h, act, harv_h)
	var pause_s := 64.0 * u
	var mm := 150.0 * u
	out["pause"] = Rect2(x1 - 12.0 * u - pause_s, y0 + 12.0 * u, pause_s, pause_s)
	out["minimap"] = Rect2(x1 - 12.0 * u - pause_s - 10.0 * u - mm, y0 + 12.0 * u, mm, mm)
	out["menu"] = Rect2(x1 - 12.0 * u - pause_s - 10.0 * u - mm - 10.0 * u - pause_s, y0 + 12.0 * u, pause_s, pause_s)
	if lefty:
		for k in out.keys():
			var r: Rect2 = out[k]
			out[k] = Rect2(vp.x - r.position.x - r.size.x, r.position.y, r.size.x, r.size.y)
	return out


## Применить раскладку к живым контролам (+ сдвиги перетаскивания из сейва).
func apply_touch_layout() -> void:
	if _touch_ui == null:
		return
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var rects := touch_layout(vp, GameState.touch_lefty, _touch_btn_scale, _safe_insets)
	_base_rects = rects
	var named := {
		"joystick": _joystick, "fire": _fire_btn, "reload": _reload_btn,
		"aim": _aim_btn, "crouch": _crouch_btn, "flash": _flash_btn,
		"action": _action_btn, "harvest": _harvest_btn,
		"pause": _pause_btn, "menu": _menu_btn,
	}
	for name in named.keys():
		var c := named[name] as Control
		if c == null or not is_instance_valid(c) or not rects.has(name):
			continue
		var r: Rect2 = rects[name]
		c.position = r.position + _layout_delta(name)
		c.size = r.size
		_btns[name] = c
	if _ring != null and rects.has("reload"):
		var rr: Rect2 = rects["reload"]
		_ring.position = rr.position + _layout_delta("reload")
		_ring.size = rr.size
	if rects.has("minimap"):
		var mr: Rect2 = rects["minimap"]
		if _minimap != null:
			_minimap.position = mr.position
			_minimap.size = mr.size
		if _map_tap_btn != null:
			_map_tap_btn.position = mr.position
			_map_tap_btn.size = mr.size
	if _menu_panel != null and rects.has("menu"):
		var mr2: Rect2 = rects["menu"]
		_menu_panel.reset_size()
		if GameState.touch_lefty:
			_menu_panel.position = Vector2(mr2.position.x, mr2.position.y + mr2.size.y + 8.0)
		else:
			_menu_panel.position = Vector2(mr2.position.x + mr2.size.x - _menu_panel.size.x, mr2.position.y + mr2.size.y + 8.0)
	var fs := clampf(vp.y / 720.0, 1.0, 1.8)
	_set_btn_font(_fire_btn, int(19.0 * fs))
	_set_btn_font(_action_btn, int(17.0 * fs))
	_set_btn_font(_reload_btn, int(16.0 * fs))
	_set_btn_font(_aim_btn, int(18.0 * fs))
	_set_btn_font(_crouch_btn, int(16.0 * fs))
	_set_btn_font(_flash_btn, int(16.0 * fs))
	_set_btn_font(_pause_btn, int(15.0 * fs))
	_set_btn_font(_menu_btn, int(22.0 * fs))


func _layout_delta(name: String) -> Vector2:
	if GameState.touch_layout.has(name):
		var dv: Variant = GameState.touch_layout[name]
		if dv is Array and dv.size() == 2:
			return Vector2(float(dv[0]), float(dv[1]))
	return Vector2.ZERO


func _set_btn_font(btn: Button, px: int) -> void:
	if btn != null and is_instance_valid(btn):
		btn.add_theme_font_size_override("font_size", px)


## Размер сенсорных кнопок из настроек (0.8..1.35): перераскладывает всё.
func apply_touch_button_scale(sc: float) -> void:
	_touch_btn_scale = clampf(sc, 0.8, 1.35)
	apply_touch_layout()


## Прозрачность сенсорного UI из настроек (0.4..1.0).
func apply_touch_opacity(o: float) -> void:
	if _touch_ui != null:
		_touch_ui.modulate = Color(1, 1, 1, clampf(o, 0.4, 1.0))


# ------------------------------------------------------------- сенсорный UI

func _build_touch_ui() -> void:
	_touch_ui = Control.new()
	_touch_ui.name = "TouchUI"
	_full_rect(_touch_ui)
	_touch_ui.set_meta("skip_safe", true)
	_touch_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_touch_ui)

	_joystick = Joystick.new()
	_joystick.name = "Joystick"
	_touch_ui.add_child(_joystick)

	_fire_btn = _button("Огонь", true)
	_fire_btn.button_down.connect(_on_fire_down)
	_fire_btn.button_up.connect(_on_fire_up)
	_touch_ui.add_child(_fire_btn)
	_touch_buttons.append(_fire_btn)

	_reload_btn = _button("Перезар.")
	_reload_btn.pressed.connect(_on_ui_click)
	_reload_btn.pressed.connect(func() -> void: reload_requested.emit())
	_touch_ui.add_child(_reload_btn)
	_touch_buttons.append(_reload_btn)
	_ring = RingOverlay.new()
	_ring.name = "ReloadRing"
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_ui.add_child(_ring)

	_aim_btn = _button("Цель")
	_aim_btn.button_down.connect(func() -> void: aim_changed.emit(true))
	_aim_btn.button_up.connect(func() -> void: aim_changed.emit(false))
	_touch_ui.add_child(_aim_btn)
	_touch_buttons.append(_aim_btn)

	_crouch_btn = _button("Присед")
	_crouch_btn.pressed.connect(_on_ui_click)
	_crouch_btn.pressed.connect(func() -> void: crouch_requested.emit())
	_touch_ui.add_child(_crouch_btn)
	_touch_buttons.append(_crouch_btn)

	_flash_btn = _button("Фонарь")
	_flash_btn.pressed.connect(_on_ui_click)
	_flash_btn.pressed.connect(func() -> void: flashlight_requested.emit())
	_touch_ui.add_child(_flash_btn)
	_touch_buttons.append(_flash_btn)

	_action_btn = _button("Действие", true)
	_action_btn.pressed.connect(_on_ui_click)
	_action_btn.pressed.connect(_on_action_pressed)
	_action_btn.visible = false
	_touch_ui.add_child(_action_btn)
	_touch_buttons.append(_action_btn)

	_harvest_btn = _button("Разделать")
	_harvest_btn.button_down.connect(func() -> void: Input.action_press("harvest"))
	_harvest_btn.button_up.connect(func() -> void: Input.action_release("harvest"))
	_harvest_btn.visible = false
	_touch_ui.add_child(_harvest_btn)
	_touch_buttons.append(_harvest_btn)

	_pause_btn = _button("Пауза")
	_pause_btn.pressed.connect(_on_ui_click)
	_pause_btn.pressed.connect(func() -> void: pause_requested.emit())
	_touch_ui.add_child(_pause_btn)
	_touch_buttons.append(_pause_btn)

	_menu_btn = _button("Ещё")
	_menu_btn.pressed.connect(_on_ui_click)
	_menu_btn.pressed.connect(_toggle_menu_panel)
	_touch_ui.add_child(_menu_btn)
	_touch_buttons.append(_menu_btn)

	# Выпадающее меню редких действий (этап 1: приманка/засидка/оружие не висят постоянно).
	_menu_panel = PanelContainer.new()
	_menu_panel.name = "MoreMenu"
	_menu_panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, 14, Color(1, 1, 1, 0.10), 1, 12.0))
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 8)
	_menu_panel.add_child(mv)
	var menu_defs: Array = [["Оружие", "weapon"], ["Приманка", "bait"], ["Засидка", "blind"], ["Дом", "village"]]
	for def in menu_defs:
		var mb := _button(def[0])
		mb.custom_minimum_size = Vector2(210, 56)
		mb.pressed.connect(_on_ui_click)
		match def[1]:
			"weapon":
				mb.pressed.connect(func() -> void: weapon_requested.emit())
			"bait":
				mb.pressed.connect(func() -> void: bait_requested.emit())
			"blind":
				mb.pressed.connect(func() -> void: blind_requested.emit())
			"village":
				mb.pressed.connect(func() -> void: village_requested.emit())
		mb.pressed.connect(func() -> void: _menu_panel.visible = false)
		mv.add_child(mb)
	_menu_panel.visible = false
	_touch_ui.add_child(_menu_panel)

	# Тап по миникарте открывает большую карту (прозрачная кнопка поверх).
	_map_tap_btn = Button.new()
	_map_tap_btn.name = "MapTap"
	_map_tap_btn.focus_mode = Control.FOCUS_NONE
	var empty := StyleBoxEmpty.new()
	_map_tap_btn.add_theme_stylebox_override("normal", empty)
	_map_tap_btn.add_theme_stylebox_override("hover", empty)
	_map_tap_btn.add_theme_stylebox_override("pressed", empty)
	_map_tap_btn.add_theme_stylebox_override("focus", empty)
	_map_tap_btn.pressed.connect(func() -> void: toggle_bigmap())
	_touch_ui.add_child(_map_tap_btn)
	_touch_buttons.append(_map_tap_btn)

	_touch_ui.visible = false


func _toggle_menu_panel() -> void:
	if _menu_panel == null:
		return
	_menu_panel.visible = not _menu_panel.visible
	if _menu_panel.visible:
		apply_touch_layout()


## Режим перетаскивания кнопок (настройка в паузе): кнопки не нажимаются,
## ведём их пальцем; TouchUI виден поверх паузы, пока режим включён.
func _set_drag_mode(on: bool) -> void:
	_drag_mode = on
	if on and _menu_panel != null:
		_menu_panel.visible = false
	var mf := Control.MOUSE_FILTER_IGNORE if on else Control.MOUSE_FILTER_STOP
	for b in _touch_buttons:
		if is_instance_valid(b):
			(b as Control).mouse_filter = mf
	if _joystick != null:
		_joystick.mouse_filter = mf
	_refresh_touch()
	_refresh_setting_buttons()


# --------------------------------------------------------------------- меню

func _make_menu() -> Dictionary:
	var root := Control.new()
	_full_rect(root)
	root.set_meta("skip_safe", true)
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


func _refresh_setting_buttons() -> void:
	if _lefty_btn != null and is_instance_valid(_lefty_btn):
		_lefty_btn.text = "Левша: вкл" if GameState.touch_lefty else "Левша: выкл"
	if _drag_btn != null and is_instance_valid(_drag_btn):
		_drag_btn.text = "Перетаскивание кнопок: вкл" if _drag_mode else "Перетаскивание кнопок: выкл"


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
	_size_slider = _add_slider_row(pv, "Размер сенсорных кнопок", 0.8, 1.35, GameState.touch_btn_scale, func(v: float, commit: bool) -> void:
		GameState.touch_btn_scale = v
		apply_touch_button_scale(v)
		if commit:
			GameState.save())
	_opacity_slider = _add_slider_row(pv, "Прозрачность кнопок", 0.4, 1.0, GameState.touch_opacity, func(v: float, commit: bool) -> void:
		GameState.touch_opacity = v
		apply_touch_opacity(v)
		if commit:
			GameState.save())
	_lefty_btn = _button("Левша: выкл")
	_lefty_btn.pressed.connect(_on_ui_click)
	_lefty_btn.pressed.connect(func() -> void:
		GameState.touch_lefty = not GameState.touch_lefty
		apply_touch_layout()
		GameState.save()
		_refresh_setting_buttons())
	pv.add_child(_lefty_btn)
	_drag_btn = _button("Перетаскивание кнопок: выкл")
	_drag_btn.pressed.connect(_on_ui_click)
	_drag_btn.pressed.connect(func() -> void: _set_drag_mode(not _drag_mode))
	pv.add_child(_drag_btn)
	var reset_btns := _button("Сбросить расположение кнопок")
	reset_btns.pressed.connect(_on_ui_click)
	reset_btns.pressed.connect(func() -> void:
		GameState.touch_layout.clear()
		GameState.touch_btn_scale = 1.0
		GameState.touch_opacity = 1.0
		GameState.touch_lefty = false
		apply_touch_button_scale(1.0)
		apply_touch_opacity(1.0)
		if _size_slider != null:
			_size_slider.set_value_no_signal(1.0)
		if _opacity_slider != null:
			_opacity_slider.set_value_no_signal(1.0)
		GameState.touch_layout.clear()
		apply_touch_layout()
		GameState.save()
		_refresh_setting_buttons()
		toast("Кнопки сброшены к схеме по умолчанию", 2.0))
	pv.add_child(reset_btns)
	var shots_btn := _button("Точки съёмки А/Б/В (эталон)")
	shots_btn.pressed.connect(_on_ui_click)
	shots_btn.pressed.connect(func() -> void: screenshot_points_requested.emit())
	pv.add_child(shots_btn)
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
