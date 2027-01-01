extends Node3D
## Охота 3D на Godot 4.x. Этапы 1–2: проект, игрок (ПК + сенсор), эталонный
## кусок 50x50 м у лагеря — земля, MultiMesh-трава/деревья, свет по циклу дня
## (300 с), туман, одно животное (олень-заглушка), одно оружие (винтовка).
## Полная карта, ИИ всех зверей, магазин/склад, деревня/завод/рабочие и
## машина — этапы 3–6 после одобрения графики эталона.

enum UiState { START, PLAYING, PAUSED }

const QUALITY_ORDER: Array[String] = ["auto", "low", "medium", "high"]
const QUALITY_NAMES := {"low": "Низкое", "medium": "Среднее", "high": "Высокое"}
const SCALE_BY_LEVEL := {"low": 0.7, "medium": 0.85, "high": 1.0}
const FAR_BY_LEVEL := {"low": 340.0, "medium": 500.0, "high": 800.0}

var _state: int = UiState.START
var _player: Player
var _weapon: WeaponController
var _hud: GameHud
var _deer: Animal
var _sun: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial
var _env: Environment
var _fire_light: OmniLight3D
var _day_factor: float = 1.0
var _time: float = 0.0
var _play_started_at: float = -100.0
var _autosave_t: float = 0.0
var _quality_level: String = "high"
var _fps_frames: int = 0
var _fps_time: float = 0.0
var _fps_value: int = 0
var _auto_eval_t: float = 5.0
var _slow_windows: int = 0
var _deer_respawn_t: float = -1.0
var _prev_health_value: float = 100.0
var _dmg_cooldown: float = 0.0
var _force_touch: bool = false
var _time_override: float = -1.0
var _screenshot_path: String = ""
var _screenshot_preset: String = ""


func _ready() -> void:
	_parse_args()
	_setup_input()
	_build_environment()

	var wb := WorldBuilder.new()
	wb.name = "WorldBuilder"
	add_child(wb)
	var built: Dictionary = wb.build()
	_fire_light = built.get("fire_light") as OmniLight3D

	_player = Player.new()
	_player.name = "Player"
	add_child(_player)
	_player.global_position = TerrainMath.ground_pos(0.0, 30.0, 0.3)
	_player.yaw = 0.12
	_player.pitch = -0.03
	_player.look(Vector2.ZERO)

	_weapon = WeaponController.new()
	_weapon.name = "Weapon"
	_player.camera.add_child(_weapon)
	_weapon.setup(_load_weapon("rifle"), _player.camera, self)
	_weapon.blocked = true
	_weapon.hit_confirmed.connect(func() -> void: _hud.flash_hitmarker())
	_weapon.no_ammo.connect(_on_no_ammo)
	_weapon.kicked.connect(_on_weapon_kicked)

	_spawn_deer(true)

	_hud = GameHud.new()
	_hud.force_touch_ui = _force_touch
	add_child(_hud)
	_hud.play_requested.connect(_start_game)
	_hud.resume_requested.connect(_resume_game)
	_hud.pause_requested.connect(_pause_game)
	_hud.quality_cycle_requested.connect(_cycle_quality)
	_hud.sound_toggle_requested.connect(_toggle_sound)
	_hud.reset_requested.connect(_reset_save)
	_hud.weapon_requested.connect(_cycle_weapon_from_button)
	_hud.shop_requested.connect(func() -> void: _hud.toast("Магазин — этап 4 (после одобрения эталона)"))
	_hud.village_requested.connect(func() -> void: _hud.toast("Деревня — этап 5 (после одобрения эталона)"))
	_hud.car_requested.connect(func() -> void: _hud.toast("Машина — этап 6 (после одобрения эталона)"))
	_hud.look_delta.connect(_on_look_delta)

	Sfx.set_enabled(GameState.sound_enabled)
	_hud.set_sound_label("Звук: вкл" if GameState.sound_enabled else "Звук: выкл")
	_apply_quality(true)
	_hud.set_quality_label(_quality_label())

	_player.health_changed.connect(_on_player_health)
	_player.died.connect(func() -> void: _hud.toast("Вы погибли — возрождение в лагере"))
	_on_player_health(_player.health, Player.MAX_HEALTH)

	# Начало дня: для новой игры — утро; --time=0..1 переопределяет фазу.
	if _time_override >= 0.0:
		GameState.day_clock = _time_override * GameState.DAY_LENGTH
	elif GameState.day_clock <= 0.0:
		GameState.day_clock = 0.12 * GameState.DAY_LENGTH
	_update_sun(0.0)

	if _screenshot_path != "":
		_start_screenshot_mode()
	else:
		_state = UiState.START
		_player.frozen = true
		_hud.show_start()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		GameState.save()


# ------------------------------------------------------------ аргументы запуска

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--screenshot="):
			_screenshot_path = a.trim_prefix("--screenshot=")
		elif a.begins_with("--cam="):
			_screenshot_preset = a.trim_prefix("--cam=")
		elif a.begins_with("--time="):
			_time_override = clampf(float(a.trim_prefix("--time=")), 0.0, 1.0)
		elif a == "--touch-ui":
			_force_touch = true


# ------------------------------------------------------------------ ввод

func _add_key(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _setup_input() -> void:
	_add_key("move_forward", KEY_W)
	_add_key("move_forward", KEY_UP)
	_add_key("move_back", KEY_S)
	_add_key("move_back", KEY_DOWN)
	_add_key("move_left", KEY_A)
	_add_key("move_left", KEY_LEFT)
	_add_key("move_right", KEY_D)
	_add_key("move_right", KEY_RIGHT)
	_add_key("run", KEY_SHIFT)
	_add_key("pause_game", KEY_ESCAPE)
	_add_key("weapon_1", KEY_1)
	_add_key("weapon_2", KEY_2)
	_add_key("weapon_3", KEY_3)
	_add_key("shop", KEY_B)
	_add_key("village", KEY_V)
	_add_key("car_action", KEY_F)
	_add_key("help", KEY_H)
	_add_key("screenshot", KEY_F9)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		if _screenshot_path == "":
			if _state == UiState.PLAYING:
				_pause_game()
			elif _state == UiState.PAUSED:
				_resume_game()
			get_viewport().set_input_as_handled()
		return
	if _screenshot_path != "":
		return # в скриншот-режиме управление не нужно
	if event.is_action_pressed("screenshot") and _state != UiState.START:
		_save_screenshot_default()
		return
	if _state != UiState.PLAYING:
		return
	if event.is_action_pressed("weapon_1"):
		_select_weapon("rifle")
	elif event.is_action_pressed("weapon_2"):
		_select_weapon("shotgun")
	elif event.is_action_pressed("weapon_3"):
		_select_weapon("sniper")
	elif event.is_action_pressed("shop"):
		_hud.toast("Магазин — этап 4 (после одобрения эталона)")
	elif event.is_action_pressed("village"):
		_hud.toast("Деревня — этап 5 (после одобрения эталона)")
	elif event.is_action_pressed("car_action"):
		_hud.toast("Машина — этап 6 (после одобрения эталона)")
	elif event.is_action_pressed("help"):
		_hud.toggle_help()
	# Перезахват мыши после потери фокуса (клик по экрану).
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not _hud.touch_mode:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				_capture_mouse()


# ------------------------------------------------------------------ среда

func _build_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.85, 0.90, 0.95)
	_env.ambient_light_energy = 0.55
	# Тёплая картинка без мылящих постэффектов: ACES, bloom пока выключен.
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.glow_enabled = false
	# Обычный туман: первые 70 м чистые, дальше мягкая дымка до 300 м.
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_depth_begin = 70.0
	_env.fog_depth_end = 300.0
	_env.fog_light_color = Color(0.72, 0.83, 0.92)
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.light_energy = 1.25
	_sun.light_color = Color(1.0, 0.93, 0.82)
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_max_distance = 160.0
	add_child(_sun)


func _update_sun(_delta: float) -> void:
	if _sun == null or _sky_mat == null or _env == null:
		return
	var phase := clampf(GameState.day_clock / GameState.DAY_LENGTH, 0.0, 1.0)
	# phase: 0 — рассвет, 0.25 — полдень, 0.5 — закат, 0.75 — полночь.
	var s := sin(phase * TAU)
	var day_f := smoothstep(-0.06, 0.28, s)
	var dusk := clampf(1.0 - absf(s) / 0.38, 0.0, 1.0)
	var azimuth := (phase - 0.25) * PI * 1.15
	if s >= 0.0:
		var elev := s * 1.05
		_sun.rotation = Vector3(-elev, azimuth, 0.0)
		_sun.light_energy = lerpf(0.30, 1.35, day_f)
		_sun.light_color = Color(1.0, 0.93, 0.82).lerp(Color(1.0, 0.62, 0.34), dusk * 0.8)
	else:
		# Ночь остаётся играбельной: тусклая «луна» + амбиент + костёр.
		_sun.rotation = Vector3(-0.95, azimuth + PI, 0.0)
		_sun.light_energy = 0.14
		_sun.light_color = Color(0.55, 0.66, 0.92)
	_day_factor = day_f
	var top := Color(0.03, 0.05, 0.10).lerp(Color(0.24, 0.48, 0.72), day_f)
	var hor := Color(0.10, 0.14, 0.19).lerp(Color(0.72, 0.83, 0.92), day_f)
	hor = hor.lerp(Color(0.98, 0.62, 0.32), dusk * 0.55 * (1.0 - day_f * 0.4))
	_sky_mat.sky_top_color = top
	_sky_mat.sky_horizon_color = hor
	_sky_mat.ground_horizon_color = hor.darkened(0.25)
	_sky_mat.ground_bottom_color = Color(0.16, 0.18, 0.12).lerp(Color(0.30, 0.33, 0.22), day_f)
	_env.fog_light_color = hor.lerp(top, 0.35)
	_env.ambient_light_energy = lerpf(0.32, 0.62, day_f)
	_env.ambient_light_color = Color(0.55, 0.63, 0.78).lerp(Color(0.85, 0.90, 0.95), day_f)


# ------------------------------------------------------------------ логика

func _process(delta: float) -> void:
	_time += delta
	_dmg_cooldown = maxf(0.0, _dmg_cooldown - delta)

	# Игровой день 300 с: часы идут всегда (зарплаты и офлайн — этап 5).
	GameState.day_clock += delta
	if GameState.day_clock >= GameState.DAY_LENGTH:
		GameState.day_clock -= GameState.DAY_LENGTH
		GameState.day += 1
		GameState.save()
	_update_sun(delta)

	if _fire_light != null:
		var night := 1.0 - _day_factor
		var flicker := 1.0 + 0.13 * sin(_time * 11.0) + 0.07 * sin(_time * 23.7)
		_fire_light.light_energy = (0.7 + 2.0 * night) * flicker

	_autosave_t += delta
	if _autosave_t >= 10.0:
		_autosave_t = 0.0
		GameState.save()

	if _deer_respawn_t > 0.0:
		_deer_respawn_t -= delta
		if _deer_respawn_t <= 0.0:
			_spawn_deer(false)

	_tick_fps(delta)

	var want_fire := false
	if _state == UiState.PLAYING and _screenshot_path == "":
		if _hud != null and _hud.touch_mode:
			want_fire = _hud.fire_pressed
			_player.set_touch_move(_hud.get_touch_move(), _hud.is_touch_sprinting())
		else:
			want_fire = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
				and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if _weapon != null:
		_weapon.fire_requested = want_fire
		_weapon.blocked = _state != UiState.PLAYING or _player.frozen

	if _hud != null:
		_hud.set_money(GameState.money)
		_hud.set_stock(GameState.used(), GameState.capacity())
		var wname := GameState.current_weapon
		if _weapon != null and _weapon.data != null:
			wname = _weapon.data.display_name
		_hud.set_weapon(wname, GameState.get_ammo(GameState.current_weapon))
		_hud.set_lock_hint(_state == UiState.PLAYING and not _hud.touch_mode \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and _screenshot_path == "")
		_hud.set_hint(_current_hint())


func _tick_fps(delta: float) -> void:
	_fps_frames += 1
	_fps_time += delta
	if _fps_time >= 1.0:
		_fps_value = int(round(float(_fps_frames) / _fps_time))
		_fps_frames = 0
		_fps_time = 0.0
		if _hud != null and _state == UiState.PLAYING:
			_hud.set_fps(_fps_value)
	# Авто-качество: как в старом коде, снижаем уровень при устойчиво низком FPS.
	if GameState.quality_mode == "auto" and _state == UiState.PLAYING and _screenshot_path == "":
		_auto_eval_t -= delta
		if _auto_eval_t <= 0.0:
			_auto_eval_t = 1.0
			if _fps_value > 0 and _fps_value < 48:
				_slow_windows += 1
			else:
				_slow_windows = 0
			if _slow_windows >= 2:
				_slow_windows = 0
				var order: Array[String] = ["low", "medium", "high"]
				var idx := order.find(_quality_level)
				if idx > 0:
					_quality_level = order[idx - 1]
					_apply_quality(false)
					if _hud != null:
						_hud.set_quality_label(_quality_label())


func _current_hint() -> String:
	if _state != UiState.PLAYING or _screenshot_path != "":
		return ""
	if _time - _play_started_at > 15.0:
		return ""
	if _hud != null and _hud.touch_mode:
		return "Джойстик — движение · свайп справа — обзор · «Огонь» — выстрел"
	return "WASD — движение · Shift — бег · ЛКМ — выстрел · Esc — пауза"


# --------------------------------------------------------- состояния игры

func _start_game() -> void:
	if _state != UiState.START:
		return
	_state = UiState.PLAYING
	_play_started_at = _time
	_hud.hide_menus()
	_player.frozen = false
	_capture_mouse()
	_hud.toast("Охота началась. Олень уже где-то рядом…")


func _pause_game() -> void:
	if _state != UiState.PLAYING:
		return
	_state = UiState.PAUSED
	_player.frozen = true
	GameState.save()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud.show_pause()
	_hud.set_fps(_fps_value)


func _resume_game() -> void:
	if _state != UiState.PAUSED:
		return
	_state = UiState.PLAYING
	_hud.hide_menus()
	_player.frozen = false
	_capture_mouse()


func _capture_mouse() -> void:
	if _hud == null or not _hud.touch_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _toggle_sound() -> void:
	GameState.sound_enabled = not GameState.sound_enabled
	GameState.save()
	Sfx.set_enabled(GameState.sound_enabled)
	_hud.set_sound_label("Звук: вкл" if GameState.sound_enabled else "Звук: выкл")
	_hud.toast("Звук включён" if GameState.sound_enabled else "Звук выключен")


func _reset_save() -> void:
	GameState.reset_save()
	Sfx.set_enabled(GameState.sound_enabled)
	_weapon.set_weapon(_load_weapon("rifle"))
	_apply_quality(true)
	_hud.set_sound_label("Звук: вкл" if GameState.sound_enabled else "Звук: выкл")
	_hud.set_quality_label(_quality_label())
	_player.respawn()
	_hud.toast("Прогресс сброшен")


# -------------------------------------------------------------- графика

func _apply_quality(initial: bool) -> void:
	var mode := GameState.quality_mode
	if mode != "auto":
		_quality_level = mode
	elif initial:
		_quality_level = "medium" if (_hud != null and _hud.touch_mode) else "high"
	var scale := float(SCALE_BY_LEVEL.get(_quality_level, 1.0))
	var vp := get_viewport()
	var vp_rid := vp.get_viewport_rid()
	# Чёткость прежде всего: на High масштаб 1.0 (родное разрешение), без TAA/FXAA.
	RenderingServer.viewport_set_scaling_3d_mode(vp_rid, Viewport.SCALING_3D_MODE_BILINEAR)
	RenderingServer.viewport_set_scaling_3d_scale(vp_rid, scale)
	var msaa := Viewport.MSAA_DISABLED
	match _quality_level:
		"medium":
			msaa = Viewport.MSAA_2X
		"high":
			# ПК (Forward+): 4x. Телефон (Mobile): 2x — дешевле и всё ещё гладко.
			msaa = Viewport.MSAA_2X if (_hud != null and _hud.touch_mode) else Viewport.MSAA_4X
	RenderingServer.viewport_set_msaa_3d(vp_rid, msaa)
	if _player != null and _player.camera != null:
		_player.camera.far = float(FAR_BY_LEVEL.get(_quality_level, 800.0))
	if _sun != null:
		_sun.shadow_enabled = _quality_level != "low"


func _quality_label() -> String:
	var lvl_name: String = QUALITY_NAMES.get(_quality_level, "Высокое")
	if GameState.quality_mode == "auto":
		return "Качество: Авто (%s)" % lvl_name
	return "Качество: %s" % lvl_name


func _cycle_quality() -> void:
	var i := QUALITY_ORDER.find(GameState.quality_mode)
	if i < 0:
		i = 0
	GameState.quality_mode = QUALITY_ORDER[(i + 1) % QUALITY_ORDER.size()]
	GameState.save()
	_apply_quality(false)
	_hud.set_quality_label(_quality_label())
	_hud.toast(_quality_label())


# ------------------------------------------------------------------ оружие

func _load_weapon(key: String) -> WeaponData:
	var path := "res://data/weapons/%s.tres" % key
	if ResourceLoader.exists(path):
		var r := ResourceLoader.load(path) as WeaponData
		if r != null:
			return r
	return WeaponData.create_default(key)


func _load_animal_data(key: String) -> AnimalData:
	var path := "res://data/animals/%s.tres" % key
	if ResourceLoader.exists(path):
		var r := ResourceLoader.load(path) as AnimalData
		if r != null:
			return r
	return AnimalData.create_default(key)


func _select_weapon(key: String) -> void:
	if key == "rifle":
		if GameState.set_current_weapon("rifle"):
			_weapon.set_weapon(_load_weapon("rifle"))
			_hud.toast("Оружие: Винтовка")
	else:
		_hud.toast("Этот ствол появится на этапе 4")


func _cycle_weapon_from_button() -> void:
	var owned := GameState.owned_weapons
	if owned.is_empty():
		return
	var idx := owned.find(GameState.current_weapon)
	_select_weapon(owned[(idx + 1) % owned.size()])


func _on_weapon_kicked(pitch_rad: float) -> void:
	if _state == UiState.PLAYING and _player != null:
		_player.look(Vector2(0.0, -pitch_rad))


func _on_no_ammo(weapon_name: String) -> void:
	_hud.toast("Нет патронов: %s (магазин — этап 4)" % weapon_name)
	Sfx.play_ui()


func _on_look_delta(delta_rad: Vector2) -> void:
	if _state == UiState.PLAYING and _player != null:
		_player.look(delta_rad)


func _on_player_health(h: float, max_h: float) -> void:
	if max_h > 0.0:
		_hud.set_health(h / max_h)
	if h < _prev_health_value - 0.01 and _dmg_cooldown <= 0.0:
		Sfx.play_hurt()
		_dmg_cooldown = 0.6
	_prev_health_value = h


# ------------------------------------------------------------------ животные

func _spawn_deer(first: bool) -> void:
	if _deer != null and is_instance_valid(_deer):
		return
	var d := Animal.new()
	d.name = "Deer"
	d.setup(_load_animal_data("deer"), _player, TerrainMath.ground_pos(0.0, 12.0))
	add_child(d)
	d.add_to_group("animals")
	if first:
		d.global_position = TerrainMath.ground_pos(3.5, 15.0, 0.2)
		d.rotation.y = 0.6
	else:
		d.global_position = TerrainMath.ground_pos(randf_range(-30.0, 30.0), randf_range(2.0, 44.0), 0.2)
	d.died.connect(_on_deer_died)
	_deer = d


func _on_deer_died(animal: Animal, meat_added: int) -> void:
	if meat_added > 0:
		_hud.toast("Добыто: %s, мяса +%d" % [animal.data.display_name, meat_added])
	else:
		_hud.toast("Склад полон — мясо не сохранено")
	if _deer == animal:
		_deer = null
	_deer_respawn_t = 6.0


# --------------------------------------------------------------- скриншоты

func _start_screenshot_mode() -> void:
	_state = UiState.PLAYING
	_player.frozen = true
	_hud.hide_menus()
	_apply_cam_preset(_screenshot_preset if _screenshot_preset != "" else "spawn")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_sun(0.0)
	_run_screenshot()


func _apply_cam_preset(preset: String) -> void:
	match preset:
		"deer":
			if _deer != null and is_instance_valid(_deer):
				_deer.set_photo_hold(true)
				var deer_pos := _deer.global_position
				_player.global_position = TerrainMath.ground_pos(deer_pos.x + 3.4, deer_pos.z + 4.4, 0.3)
				var d := deer_pos - _player.global_position
				d.y = 0.0
				_player.yaw = atan2(-d.x, -d.z)
				_player.pitch = -0.12
		"sunset":
			GameState.day_clock = 0.485 * GameState.DAY_LENGTH
			_player.global_position = TerrainMath.ground_pos(0.0, 30.0, 0.3)
			_player.yaw = 2.1
			_player.pitch = 0.02
			if _deer != null and is_instance_valid(_deer):
				_deer.set_photo_hold(true)
		"night":
			GameState.day_clock = 0.80 * GameState.DAY_LENGTH
			_player.global_position = TerrainMath.ground_pos(0.0, 28.0, 0.3)
			_player.yaw = 0.5
			_player.pitch = -0.05
			if _deer != null and is_instance_valid(_deer):
				_deer.set_photo_hold(true)
		_: # spawn
			_player.global_position = TerrainMath.ground_pos(0.0, 30.0, 0.3)
			_player.yaw = 0.12
			_player.pitch = -0.03
			if _deer != null and is_instance_valid(_deer):
				_deer.set_photo_hold(true)
	_player.velocity = Vector3.ZERO
	_player.look(Vector2.ZERO)


func _run_screenshot() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.9).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		var path := _screenshot_path
		if not path.begins_with("/") and not path.contains("://"):
			path = "user://" + path
		var err := img.save_png(path)
		print("Screenshot saved: ", path, " err=", err)
	else:
		push_error("Не удалось получить изображение экрана")
	get_tree().quit()


func _save_screenshot_default() -> void:
	DirAccess.make_dir_recursive_absolute("user://screenshots")
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := "user://screenshots/hunt_%s.png" % stamp
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty() and img.save_png(path) == OK:
		_hud.toast("Скриншот сохранён")
	else:
		_hud.toast("Не удалось сохранить скриншот")
