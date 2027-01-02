extends Node3D
## Охота 3D на Godot 4.x. Этапы 1-6:
## 1-2: проект, игрок (ПК + сенсор), эталонный кусок у лагеря.
## 3: вся карта 400x400 (деревья/трава/камни чанками), все 4 животных и спавнер (<=26).
## 4: все три ствола, магазин и склад (продажа, патроны).
## 5: деревня (6 участков), склад 20/+10x3, завод с рецептами, рабочие,
##    зарплата раз в день (300 с), офлайн-прогресс до 2 часов с отчётом.
## 6: машина, процедурный звук, сохранения, настройки графики, миникарта.
## Цифры и механики — из старого Three.js кода, параметры зверей/стволов
## лежат в Resource (data/animals, data/weapons).

enum UiState { START, PLAYING, PAUSED, SHOP, VILLAGE }

const ANIMAL_MAX := 26
const QUALITY_ORDER: Array[String] = ["auto", "low", "medium", "high"]
const QUALITY_NAMES := {"low": "Низкое", "medium": "Среднее", "high": "Высокое"}
const SCALE_BY_LEVEL := {"low": 0.7, "medium": 0.85, "high": 1.0}
const FAR_BY_LEVEL := {"low": 340.0, "medium": 500.0, "high": 800.0}

var _state: int = UiState.START
var _player: Player
var _weapon: WeaponController
var _hud: GameHud
var _animals: Array[Animal] = []
var _in_herd_spawn: bool = false
var _hero_deer: Animal
var _car: Car
var _dog: Dog
var _forage: Forage
var _village_world: VillageWorld
var _shop_ui: ShopVillageUI
var _workforce: Workforce
var _sun: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial
var _cloud_sky: ShaderMaterial ## шейдерное небо (облака+луна), этап 2/3; null = ProceduralSky
var _env: Environment
var _fire_light: OmniLight3D
var _day_factor: float = 1.0
## --- блок 2: звёзды, дождь, утренний туман, вода
var _fog_depth_ok: bool = false
var _star_mat: StandardMaterial3D
var _stars: MeshInstance3D
var _shafts_root: Node3D
var _shaft_mat: StandardMaterial3D
var _shafts_on: bool = false
var _ambient: GPUParticles3D
var _ambient_mode: String = ""
var _ambient_mats: Dictionary = {}
var _rain: GPUParticles3D
var _raining: bool = false
var _rain_k: float = 0.0 ## 0 сухо .. 1 дождь (плавно)
var _rain_timer: float = 0.0
var _clear_timer: float = 75.0 ## первый дождь — через ~75 с игры
var _water_mat: BaseMaterial3D
var _time: float = 0.0
var _play_started_at: float = -100.0
## Обучение новичка (блок 5): этап -1 выключено/пройдено, иначе 0..2.
var _tut_stage: int = -1
var _tut_timer := 0.0
var _tut_got_meat: bool = false
var _autosave_t: float = 0.0
var _spawn_t: float = 0.0
var _quality_level: String = "high"
var _fps_frames: int = 0
var _fps_time: float = 0.0
var _fps_value: int = 0
var _auto_eval_t: float = 5.0
var _slow_windows: int = 0
var _prev_health_value: float = 100.0
var _dmg_cooldown: float = 0.0
var _force_touch: bool = false
var _time_override: float = -1.0
var _screenshot_path: String = ""
## --- этап 2 блок 0: пролёт-замер (стресс-сцена)
var _fly_seconds: float = 0.0
var _fly_t: float = 0.0
var _frame_ms: Array[float] = []
var _perf_t: float = 0.0
var _fly_path: Array[Vector2] = []
var _world_builder: WorldBuilder
## --- этап 2 блок 3: разделка туш
var _carcasses: Array = []
var _harvest_target = null
var _harvest_t: float = 0.0
var _harvest_from := Vector3.ZERO
## --- этап 2 блок 3: пулы следов и помёта
var _track_pool: Array = []     ## [{n: MeshInstance3D, life: float, max: float}]
var _drop_pool: Array = []
var _track_mesh: CylinderMesh
var _track_mat: StandardMaterial3D
var _drop_mesh: SphereMesh
var _drop_mat: StandardMaterial3D
var _wind_t: float = 0.0
var _quest_t: float = 0.0
## --- этап 2 блок 3: приманка и засидка
var _bait_node: MeshInstance3D = null
var _bait_pos := Vector3.INF
var _bait_until: float = -1.0
var _blind_node: Node3D = null
var _blind_pos := Vector3.ZERO
var _blind_fwd := Vector3.FORWARD
var _screenshot_preset: String = ""
var _shot_idx: int = -1 ## Точки съёмки эталона: по кругу refA/refB/refC.
var _animal_cache: Dictionary = {}
var _offline_report: String = ""
var _boot_layer: CanvasLayer = null
var _boot_label: Label = null
var _rung_early: bool = false ## T5: только меню, без мира


## Большой экран этапов загрузки (лесенка T5-T7, safe mode): этап виден
## на телефоне без доступа к файлам; прошлый краш-этап показывается при
## следующем запуске + кнопка копирования лога в буфер обмена.
func _boot_overlay_init() -> void:
	if not (FeatureFlags.rung > 0 or FeatureFlags.safe_mode):
		return
	_boot_layer = CanvasLayer.new()
	_boot_layer.layer = 128
	add_child(_boot_layer)
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.09, 0.94)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boot_layer.add_child(bg)
	_boot_label = Label.new()
	_boot_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boot_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_boot_label.add_theme_font_size_override("font_size", 40)
	_boot_label.text = "Охота 3D: старт…"
	_boot_layer.add_child(_boot_label)
	var prev := FeatureFlags.read_last_stage()
	if prev != "" and prev != "MENU_OK":
		_boot_label.text = "Прошлый запуск умер на этапе:\n%s" % prev
		var btn := Button.new()
		btn.text = "Скопировать boot.log"
		btn.add_theme_font_size_override("font_size", 28)
		btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		btn.offset_left = -200.0
		btn.offset_right = 200.0
		btn.offset_top = -150.0
		btn.offset_bottom = -80.0
		btn.pressed.connect(func() -> void: DisplayServer.clipboard_set(FeatureFlags.boot_tail(40)))
		_boot_layer.add_child(btn)


func _boot_stage(text: String) -> void:
	var stamp := Time.get_datetime_string_from_system()
	var line := "[%s] %s" % [stamp, text]
	FeatureFlags.write_last_stage(line)
	FeatureFlags.boot_log("stage: " + line)
	if _boot_label != null:
		_boot_label.text = "Этап загрузки:\n" + text + "\n" + stamp
	if _boot_layer != null:
		await get_tree().process_frame
		await get_tree().process_frame


func _boot_overlay_done() -> void:
	FeatureFlags.write_last_stage("MENU_OK")
	FeatureFlags.mark_boot_ok()
	if _boot_layer != null:
		_boot_layer.visible = false


func _ready() -> void:
	add_to_group("main")
	await _boot_stage("старт _ready")
	_parse_args()
	FeatureFlags.apply_all()
	FeatureFlags.mark_boot_start()
	_boot_overlay_init()
	await _boot_stage("перед _setup_input")
	_setup_input()
	await _boot_stage("перед _build_environment (среда)")
	_build_environment()
	FeatureFlags.boot_log("env_done")
	await _boot_stage("1/6 Среда готова")
	if FeatureFlags.rung % 10 == 5:
		_rung_early = true
		await _boot_stage("перед созданием HUD (меню без мира)")
		_hud = GameHud.new()
		_hud.force_touch_ui = _force_touch
		add_child(_hud)
		await _boot_stage("HUD создан, перед show_start()")
		_hud.show_start()
		await _boot_stage("МЕНЮ БЕЗ МИРА (T5)")
		_boot_overlay_done()
		return

	var wb := WorldBuilder.new()
	_world_builder = wb
	wb.name = "WorldBuilder"
	add_child(wb)
	var built: Dictionary = wb.build()
	_fire_light = built.get("fire_light") as OmniLight3D
	_water_mat = built.get("water_mat") as BaseMaterial3D
	FeatureFlags.boot_log("world_done")
	await _boot_stage("2/6 Мир построен")

	_player = Player.new()
	_player.name = "Player"
	add_child(_player)
	_player.global_position = TerrainMath.ground_pos(0.0, 30.0, 0.3)
	_player.yaw = 0.12
	_player.pitch = -0.03
	_player.look(Vector2.ZERO)
	_player.footstep.connect(_on_player_footstep)
	_player.died.connect(_on_player_died)

	_weapon = WeaponController.new()
	_weapon.name = "Weapon"
	_player.camera.add_child(_weapon)
	_weapon.setup(_load_weapon(GameState.current_weapon), _player.camera, self)
	_weapon.blocked = true
	_weapon.hit_confirmed.connect(func() -> void: _hud.flash_hitmarker())
	_weapon.no_ammo.connect(_on_no_ammo)
	_weapon.kicked.connect(_on_weapon_kicked)

	_village_world = VillageWorld.new()
	_village_world.name = "VillageWorld"
	add_child(_village_world)
	if FeatureFlags.rung % 10 == 6:
		await _boot_stage("3/6 Деревня пропущена (T6)")
	else:
		_village_world.build_all()
		FeatureFlags.boot_log("village_done")
		await _boot_stage("3/6 Деревня готова")

	_workforce = Workforce.new()
	_workforce.name = "Workforce"
	add_child(_workforce)
	GameState.ensure_orders()

	_forage = Forage.new()
	_forage.name = "Forage"
	add_child(_forage)
	_forage.setup(_player)
	_forage.got_item.connect(_on_forage_got)
	_forage.warehouse_full.connect(func() -> void: _hud.toast("Склад полон"))

	_car = Car.new()
	_car.name = "Car"
	add_child(_car)
	_car.setup(_player, _player.camera)
	if GameState.has_car:
		_car.park_at_camp()
	_spawn_dog_if_owned()
	await _boot_stage("4/6 Игрок, оружие, машина готовы")

	_load_all_animal_data()
	_spawn_initial_animals()
	await _boot_stage("5/6 Звери пропущены (T6)" if FeatureFlags.rung % 10 == 6 else "5/6 Звери готовы")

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
	_hud.shop_requested.connect(_open_shop)
	_hud.village_requested.connect(_open_village)
	_hud.car_requested.connect(_toggle_car)
	_hud.crouch_requested.connect(func() -> void:
		if _state == UiState.PLAYING:
			Input.action_press("crouch"))
	_hud.flashlight_requested.connect(func() -> void:
		if _state == UiState.PLAYING:
			Input.action_press("flashlight"))
	_hud.bait_requested.connect(func() -> void:
		if _state == UiState.PLAYING:
			Input.action_press("place_bait"))
	_hud.blind_requested.connect(func() -> void:
		if _state == UiState.PLAYING:
			Input.action_press("place_blind"))
	_hud.aim_changed.connect(func(on: bool) -> void:
		if _weapon != null:
			_weapon.set_aiming(on))
	_hud.bigmap_toggled.connect(func(open: bool) -> void:
		if _hud._joystick != null:
			_hud._joystick.enabled = not open)
	_hud.look_delta.connect(_on_look_delta)
	_hud.reload_requested.connect(func() -> void:
		if _state == UiState.PLAYING and _weapon != null:
			_weapon.start_reload())
	_hud.screenshot_points_requested.connect(_shot_point_requested)

	_shop_ui = ShopVillageUI.new()
	_shop_ui.name = "ShopVillageUI"
	add_child(_shop_ui)
	_shop_ui.workforce = _workforce
	_shop_ui.action_performed.connect(_on_econ_action)
	_shop_ui.weapon_equip_requested.connect(func(key: String) -> void: _select_weapon(key, false))
	_shop_ui.car_purchase_requested.connect(_on_car_purchased)
	_shop_ui.dog_purchase_requested.connect(_spawn_dog_if_owned)
	_shop_ui.reset_requested.connect(_reset_save)
	_shop_ui.closed.connect(_on_panels_closed)

	_workforce.event.connect(func(text: String) -> void: _hud.toast(text, 4.0))
	_workforce.job_finished.connect(_on_job_finished)
	_workforce.job_blocked_changed.connect(func(b: bool) -> void:
		_shop_ui.external_blocked = b
		if _state == UiState.VILLAGE:
			_shop_ui.render_village()
	)

	Sfx.set_enabled(GameState.sound_enabled and FeatureFlags.audio)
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
	_workforce.reset_runtime()
	_update_sun(0.0)
	await _boot_stage("6/6 Меню")
	_boot_overlay_done()
	FeatureFlags.boot_log("MENU_OK safe=%s" % FeatureFlags.safe_mode)

	if _hud != null:
		_hud.set_perf_visible(GameState.perf_overlay_on)
	if _fly_seconds > 0.0:
		_start_flythrough()
	elif _screenshot_path == "":
		_run_offline_if_needed()
		_state = UiState.START
		_player.frozen = true
		_set_animals_hold(true)
		_hud.show_start()
		if FeatureFlags.safe_mode:
			_hud.toast("Безопасный режим после сбоя: упрощённая графика", 6.0)
		if FeatureFlags.safe_mode or FeatureFlags.any_off():
			_hud.set_start_note(FeatureFlags.boot_tail(6))
		Sfx.set_music(true)
	else:
		_start_screenshot_mode()
	_spawn_rest_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED:
		# Сворачивание: все сенсорные касания сбрасываем, чтобы после
		# возврата не висели залипшие джойстик/огонь (этап 1 задания).
		if _hud != null:
			_hud.reset_touches()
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
		elif a.begins_with("--fly="):
			_fly_seconds = clampf(float(a.trim_prefix("--fly=")), 3.0, 120.0)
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
	_add_key("shop", KEY_TAB)
	_add_key("village", KEY_V)
	_add_key("car_action", KEY_F)
	_add_key("help", KEY_H)
	_add_key("sound_toggle", KEY_M)
	_add_key("screenshot", KEY_F9)
	_add_key("crouch", KEY_C)
	_add_key("flashlight", KEY_T)
	_add_key("reload", KEY_R)
	_add_key("bigmap", KEY_N)
	_add_key("headlights", KEY_L)
	_add_key("perf_overlay", KEY_F6)
	_add_key("harvest", KEY_E)
	_add_key("place_bait", KEY_X)
	_add_key("place_blind", KEY_Z)


func _input(event: InputEvent) -> void:
	if _rung_early:
		return
	if _screenshot_path != "":
		return # в скриншот-режиме управление не нужно
	# Открытые панели магазина/деревни закрываются раньше паузы.
	if _state == UiState.SHOP or _state == UiState.VILLAGE:
		if event.is_action_pressed("pause_game") \
				or (_state == UiState.SHOP and event.is_action_pressed("shop")) \
				or (_state == UiState.VILLAGE and event.is_action_pressed("village")):
			_shop_ui.close_all()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause_game"):
		if _state == UiState.PLAYING:
			_pause_game()
		elif _state == UiState.PAUSED:
			_resume_game()
		get_viewport().set_input_as_handled()
		return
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
		_open_shop()
	elif event.is_action_pressed("village"):
		_open_village()
	elif event.is_action_pressed("car_action"):
		_toggle_car()
	elif event.is_action_pressed("help"):
		_hud.toggle_help()
	elif event.is_action_pressed("sound_toggle"):
		_toggle_sound()
	elif event.is_action_pressed("crouch"):
		_player.toggle_crouch()
	elif event.is_action_pressed("flashlight"):
		_hud.set_flash_on(_weapon.toggle_flashlight())
	elif event.is_action_pressed("reload"):
		_weapon.start_reload()
	elif event.is_action_pressed("place_bait"):
		_place_bait()
	elif event.is_action_pressed("place_blind"):
		_place_blind()
	elif event.is_action_pressed("perf_overlay"):
		GameState.perf_overlay_on = not GameState.perf_overlay_on
		GameState.save()
		if _hud != null:
			_hud.set_perf_visible(GameState.perf_overlay_on)
	elif event.is_action_pressed("bigmap"):
		if _hud.has_method("toggle_bigmap"):
			_hud.call("toggle_bigmap")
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
	if FeatureFlags.clouds:
		_cloud_sky = _make_cloud_sky()
		if _cloud_sky != null:
			sky.sky_material = _cloud_sky
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.85, 0.90, 0.95)
	_env.ambient_light_energy = 0.55
	# Этап 3: ACES + цветокоррекция по настроениям (_update_sun) и слабый
	# bloom только от яркого (солнце/огонь/вспышка). Включает _apply_quality.
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.adjustment_enabled = true
	_env.adjustment_brightness = 1.0
	_env.adjustment_contrast = 1.0
	_env.adjustment_saturation = 1.0
	_env.glow_hdr_threshold = 1.15
	_env.glow_intensity = 0.35
	_env.glow_strength = 0.8
	_env.glow_enabled = false
	if _env_has("volumetric_fog_enabled"):
		_env.set("volumetric_fog_enabled", false)
	if _env_has("volumetric_fog_density"):
		_env.set("volumetric_fog_density", 0.012)
	if _env_has("volumetric_fog_length"):
		_env.set("volumetric_fog_length", 220.0)
	if _env_has("volumetric_fog_detail_spread"):
		_env.set("volumetric_fog_detail_spread", 1.5)
	# Обычный туман: первые 70 м чистые, дальше мягкая дымка до 300 м.
	_env.fog_enabled = true
	if _env_has("fog_depth_begin"):
		_env.set("fog_mode", Environment.FOG_MODE_DEPTH)
		_env.fog_depth_begin = 70.0
		_env.fog_depth_end = 300.0
		_fog_depth_ok = true
	else:
		# Старые 4.0/4.1 без глубинного тумана: близкий аналог экспонентой.
		_env.fog_density = 0.0045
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
	_build_stars()
	_build_rain()
	_build_light_shafts()
	_build_ambient_particles()


func _env_has(prop: StringName) -> bool:
	for p in _env.get_property_list():
		if p["name"] == prop:
			return true
	return false


## Этап 3 (2.5): ambient-частицы вокруг игрока — пыльца днём, листья
## в сухой ветреный день, светлячки ночью. Один эмиттер, режимы
## переключаются по времени/погоде в _update_sun; лимиты — по качеству
## в _apply_env_quality (на Низком выключены вообще).
func _build_ambient_particles() -> void:
	if not FeatureFlags.ambient_particles:
		return
	_ambient = GPUParticles3D.new()
	_ambient.name = "AmbientBits"
	_ambient.amount = 0
	_ambient.lifetime = 6.0
	_ambient.emitting = false
	_ambient.visibility_aabb = AABB(Vector3(-40, -15, -40), Vector3(80, 40, 80))
	_ambient_mats["pollen"] = _ambient_material("pollen")
	_ambient_mats["leaves"] = _ambient_material("leaves")
	_ambient_mats["fireflies"] = _ambient_material("fireflies")
	add_child(_ambient)


func _ambient_material(mode: String) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	match mode:
		"leaves":
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			pm.emission_box_extents = Vector3(16.0, 5.0, 16.0)
			pm.direction = Vector3(TerrainMath.WIND_DIR.x * 0.6, -0.25, TerrainMath.WIND_DIR.y * 0.6)
			pm.spread = 25.0
			pm.gravity = Vector3(0.0, -0.55, 0.0)
			pm.initial_velocity_min = 0.6
			pm.initial_velocity_max = 1.4
			pm.angular_velocity_min = -120.0
			pm.angular_velocity_max = 120.0
			pm.scale_min = 0.7
			pm.scale_max = 1.3
		"fireflies":
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			pm.emission_box_extents = Vector3(13.0, 1.6, 13.0)
			pm.direction = Vector3(0.0, 1.0, 0.0)
			pm.spread = 180.0
			pm.gravity = Vector3.ZERO
			pm.initial_velocity_min = 0.15
			pm.initial_velocity_max = 0.5
			pm.angular_velocity_min = -90.0
			pm.angular_velocity_max = 90.0
			pm.scale_min = 0.8
			pm.scale_max = 1.6
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 0.8
			pm.turbulence_noise_scale = 1.5
		_: # pollen
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			pm.emission_box_extents = Vector3(15.0, 3.0, 15.0)
			pm.direction = Vector3(TerrainMath.WIND_DIR.x, 0.05, TerrainMath.WIND_DIR.y)
			pm.spread = 40.0
			pm.gravity = Vector3(0.0, -0.03, 0.0)
			pm.initial_velocity_min = 0.3
			pm.initial_velocity_max = 0.9
			pm.angular_velocity_min = -60.0
			pm.angular_velocity_max = 60.0
			pm.scale_min = 0.5
			pm.scale_max = 1.1
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 0.35
			pm.turbulence_noise_scale = 2.0
	return pm


func _ambient_draw(mode: String) -> Mesh:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	match mode:
		"leaves":
			var q := QuadMesh.new()
			q.size = Vector2(0.14, 0.11)
			mat.albedo_color = Color(0.85, 0.55, 0.18, 0.9)
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			q.material = mat
			return q
		"fireflies":
			var sph := SphereMesh.new()
			sph.radius = 0.045
			sph.height = 0.09
			sph.radial_segments = 6
			sph.rings = 4
			mat.albedo_color = Color(1.7, 1.5, 0.55, 0.95)
			sph.material = mat
			return sph
		_:
			var sph2 := SphereMesh.new()
			sph2.radius = 0.03
			sph2.height = 0.06
			sph2.radial_segments = 6
			sph2.rings = 4
			mat.albedo_color = Color(1.25, 1.18, 0.9, 0.55)
			sph2.material = mat
			return sph2


func _update_ambient_mode(day_f: float) -> void:
	if _ambient == null or _player == null:
		return
	_ambient.global_position = _player.global_position + Vector3(0.0, 3.5, 0.0)
	var want := "pollen"
	if day_f < 0.22 and _rain_k < 0.4:
		want = "fireflies"
	elif _rain_k < 0.05 and TerrainMath.zone_at(_player.global_position.x, _player.global_position.z) == 2:
		want = "leaves"
	if want != _ambient_mode:
		_ambient_mode = want
		_ambient.process_material = _ambient_mats[want]
		_ambient.draw_pass_1 = _ambient_draw(want)
		_ambient.restart()


## Этап 3 (2.3): имитация лучей плоскостями (Android Mobile, где нет
## объёмного тумана Forward+). Шесть мягких аддитивных плоскостей вокруг
## игрока, наклон по азимуту солнца; видны только на touch-пресетах.
func _build_light_shafts() -> void:
	if not FeatureFlags.light_shafts:
		return
	if not ResourceLoader.exists("res://assets/textures/light_shaft.png"):
		return
	_shaft_mat = StandardMaterial3D.new()
	_shaft_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shaft_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shaft_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_shaft_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_shaft_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shaft_mat.albedo_texture = ResourceLoader.load("res://assets/textures/light_shaft.png") as Texture2D
	_shaft_mat.albedo_color = Color(1.0, 0.96, 0.85, 0.0)
	_shaft_mat.no_depth_test = false
	_shafts_root = Node3D.new()
	_shafts_root.name = "LightShafts"
	var quad := QuadMesh.new()
	quad.size = Vector2(6.0, 26.0)
	quad.material = _shaft_mat
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i in 6:
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := TAU * float(i) / 6.0 + rng.randf_range(-0.3, 0.3)
		var rad := rng.randf_range(15.0, 34.0)
		mi.position = Vector3(cos(ang) * rad, 7.0, sin(ang) * rad)
		mi.rotation = Vector3(0.42, ang + PI * 0.5, 0.0)
		var sc := rng.randf_range(0.8, 1.5)
		mi.scale = Vector3(sc, rng.randf_range(0.9, 1.3), 1.0)
		_shafts_root.add_child(mi)
	_shafts_root.visible = false
	add_child(_shafts_root)


## Звёздная сфера (блок 2): вид изнутри, следует за игроком по XZ,
## прозрачность по ночи и дождю — в _update_sun.
## Шейдерное небо (этап 2/3): градиент + процедурные облака (fbm) с дрейфом
## по TIME, диск солнца, диск луны ночью. Параметры выставляет _update_sun
## из тех же цветов, что раньше шли в ProceduralSkyMaterial. При выключенном
## флаге clouds остаётся процедурное небо движка (fallback).
func _make_cloud_sky() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type sky;
uniform vec4 top_color : source_color = vec4(0.24, 0.48, 0.72, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.72, 0.83, 0.92, 1.0);
uniform vec4 ground_horizon_color : source_color = vec4(0.54, 0.62, 0.69, 1.0);
uniform vec4 ground_bottom_color : source_color = vec4(0.30, 0.33, 0.22, 1.0);
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color : source_color = vec3(1.0, 0.93, 0.82);
uniform float sun_intensity = 1.0;
uniform vec3 moon_direction = vec3(0.0, -1.0, 0.0);
uniform float moon_intensity = 0.0;
uniform float cloud_cover = 0.42;
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return v;
}
void fragment() {
	vec3 dir = EYEDIR;
	float h = clamp(dir.y, -1.0, 1.0);
	vec3 col = mix(horizon_color.rgb, top_color.rgb, pow(clamp(h, 0.0, 1.0), 0.55));
	float ground_mix = smoothstep(0.0, 0.3, clamp(-h, 0.0, 1.0));
	col = mix(col, ground_bottom_color.rgb, ground_mix);
	float sd = clamp(dot(dir, sun_direction), -1.0, 1.0);
	float sun_amt = max(sd, 0.0);
	col += sun_color * (pow(sun_amt, 900.0) * 4.0 + pow(sun_amt, 24.0) * 0.35 + pow(sun_amt, 4.0) * 0.12) * sun_intensity;
	float md = clamp(dot(dir, moon_direction), -1.0, 1.0);
	float moon_amt = max(md, 0.0);
	col += vec3(0.82, 0.88, 1.0) * (smoothstep(0.99935, 0.99975, md) * 1.35 + pow(moon_amt, 90.0) * 0.10) * moon_intensity;
	if (dir.y > 0.015) {
		vec2 cuv = dir.xz / (dir.y + 0.22);
		float c = fbm(cuv * 1.35 + vec2(TIME * 0.006, TIME * 0.0022));
		float cover = smoothstep(1.05 - cloud_cover, 1.45 - cloud_cover, c + 0.35);
		float fade = smoothstep(0.015, 0.14, dir.y);
		vec3 cloud_col = mix(horizon_color.rgb * 1.02, vec3(0.98), 0.55) * (0.30 + 0.75 * sun_intensity);
		cloud_col += sun_color * pow(sun_amt, 3.0) * 0.38 * sun_intensity;
		col = mix(col, cloud_col, clamp(cover, 0.0, 1.0) * fade);
	}
	COLOR = vec4(col, 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


func _build_stars() -> void:
	if not ResourceLoader.exists("res://assets/textures/stars.png"):
		return
	_star_mat = StandardMaterial3D.new()
	_star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_star_mat.albedo_texture = ResourceLoader.load("res://assets/textures/stars.png") as Texture2D
	_star_mat.albedo_color = Color(1, 1, 1, 0)
	_star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_star_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	_star_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_star_mat.render_priority = -10
	var sph := SphereMesh.new()
	sph.radius = 280.0
	sph.height = 560.0
	sph.radial_segments = 24
	sph.rings = 12
	sph.material = _star_mat
	_stars = MeshInstance3D.new()
	_stars.name = "Stars"
	_stars.mesh = sph
	_stars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_stars)


## Дождь (блок 2): эмиттер висит над игроком и следует за ним.
func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 700
	_rain.lifetime = 0.85
	_rain.emitting = false
	_rain.visibility_aabb = AABB(Vector3(-35, -25, -35), Vector3(70, 50, 70))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(TerrainMath.WIND_DIR.x * 0.25, -1.0, TerrainMath.WIND_DIR.y * 0.25)
	pm.spread = 4.0
	pm.gravity = Vector3.ZERO
	pm.initial_velocity_min = 26.0
	pm.initial_velocity_max = 30.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(28.0, 1.0, 28.0)
	_rain.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.016, 0.36)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.82, 0.89, 0.97, 0.5)
	var rain_tex := ResourceLoader.load("res://assets/textures/rain_drop.png") as Texture2D
	if rain_tex != null:
		mat.albedo_texture = rain_tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = mat
	_rain.draw_pass_1 = quad
	add_child(_rain)


## Погода: сухие отрезки сменяются дождём на 50-90 с; первый — через ~75 с.
func _update_weather(delta: float) -> void:
	if _raining:
		_rain_timer -= delta
		if _rain_timer <= 0.0:
			_raining = false
			_clear_timer = randf_range(130.0, 260.0)
	else:
		_clear_timer -= delta
		if _clear_timer <= 0.0 and _state == UiState.PLAYING:
			_raining = true
			_rain_timer = randf_range(50.0, 90.0)
	_rain_k = move_toward(_rain_k, 1.0 if _raining else 0.0, delta * 0.35)
	if _rain != null:
		_rain.emitting = _rain_k > 0.4
		if _player != null:
			_rain.global_position = _player.global_position + Vector3(0, 16.0, 0)
	if Sfx.has_method("set_rain"):
		Sfx.call("set_rain", _raining)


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
	# Шейдерное небо: те же цвета + направления солнца/луны и облачность
	# (плотнее в дождь, реже ночью). Направление — basis.z узла света:
	# у DirectionalLight3D свет идёт по -Z, к светилу смотрит +Z.
	if _cloud_sky != null:
		var to_light := _sun.transform.basis.z.normalized()
		_cloud_sky.set_shader_parameter("top_color", top)
		_cloud_sky.set_shader_parameter("horizon_color", hor)
		_cloud_sky.set_shader_parameter("ground_horizon_color", hor.darkened(0.25))
		_cloud_sky.set_shader_parameter("ground_bottom_color", Color(0.16, 0.18, 0.12).lerp(Color(0.30, 0.33, 0.22), day_f))
		_cloud_sky.set_shader_parameter("sun_color", _sun.light_color)
		if s >= 0.0:
			_cloud_sky.set_shader_parameter("sun_direction", to_light)
			_cloud_sky.set_shader_parameter("sun_intensity", day_f)
			_cloud_sky.set_shader_parameter("moon_intensity", 0.0)
		else:
			_cloud_sky.set_shader_parameter("moon_direction", to_light)
			_cloud_sky.set_shader_parameter("moon_intensity", (1.0 - day_f) * (1.0 - _rain_k))
			_cloud_sky.set_shader_parameter("sun_intensity", 0.0)
		_cloud_sky.set_shader_parameter("cloud_cover", lerpf(0.42, 0.88, _rain_k) * lerpf(0.55, 1.0, day_f))
	_env.fog_light_color = hor.lerp(top, 0.35)
	_env.ambient_light_energy = lerpf(0.32, 0.62, day_f)
	_env.ambient_light_color = Color(0.55, 0.63, 0.78).lerp(Color(0.85, 0.90, 0.95), day_f)
	# Утренний туман: у рассвета (phase ~0) дымка гуще и начинается ближе.
	var dawn_dist := minf(phase, 1.0 - phase)
	var morning_f := clampf(1.0 - dawn_dist / 0.07, 0.0, 1.0)
	if _fog_depth_ok:
		var fb := lerpf(70.0, 24.0, morning_f) * (1.0 - 0.45 * _rain_k)
		var fe := lerpf(lerpf(300.0, 130.0, morning_f), 170.0, _rain_k)
		_env.fog_depth_begin = fb
		_env.fog_depth_end = fe
	# Дождь глушит солнце и сереет амбиент.
	if _rain_k > 0.01:
		_sun.light_energy *= 1.0 - 0.45 * _rain_k
		_env.ambient_light_color = _env.ambient_light_color.lerp(Color(0.62, 0.66, 0.68), _rain_k * 0.5)
	# Этап 3 (2.6): настроения цветокоррекции. Все величины непрерывны от
	# day_f/dusk/_rain_k — переходы плавные, ночь поднята по яркости
	# (играбельна), дождь серее и тише по насыщенности.
	var mood_sat := lerpf(0.85, 1.08, day_f) + dusk * 0.10
	var mood_bri := lerpf(1.07, 1.0, day_f)
	var mood_con := lerpf(1.02, 1.05, day_f) + dusk * 0.03
	if _rain_k > 0.01:
		mood_sat *= 1.0 - 0.35 * _rain_k
		mood_bri *= 1.0 - 0.07 * _rain_k
		mood_con *= 1.0 - 0.10 * _rain_k
	if FeatureFlags.color_moods:
		_env.adjustment_saturation = clampf(mood_sat, 0.3, 1.4)
		_env.adjustment_brightness = clampf(mood_bri, 0.7, 1.25)
		_env.adjustment_contrast = clampf(mood_con, 0.85, 1.2)
	# Лучи на телефоне: следуют за игроком, наклон по азимуту, яркость от дня.
	if _shafts_root != null and _shaft_mat != null:
		_shafts_root.visible = _shafts_on and day_f > 0.15
		_shaft_mat.albedo_color.a = 0.16 * day_f * (1.0 - _rain_k) * (1.0 - dusk * 0.4)
		if _player != null:
			_shafts_root.global_position = Vector3(_player.global_position.x, 0.0, _player.global_position.z)
			_shafts_root.rotation.y = azimuth
	# Звёзды: видны ночью без дождя; сфера следует за игроком.
	if _star_mat != null:
		_star_mat.albedo_color.a = (1.0 - day_f) * (1.0 - _rain_k)
	if _stars != null and _player != null:
		_stars.global_position = Vector3(_player.global_position.x, 0.0, _player.global_position.z)
	_update_ambient_mode(day_f)


# ------------------------------------------------------------------ логика

func _process(delta: float) -> void:
	if _rung_early:
		return
	if _fly_seconds > 0.0 and _fly_t >= 0.0:
		_update_flythrough(delta)
	_time += delta
	_dmg_cooldown = maxf(0.0, _dmg_cooldown - delta)

	# Игровой день 300 с: часы идут всегда в обычном режиме.
	_advance_clock(delta)
	_update_sun(delta)

	if _fire_light != null:
		var night := 1.0 - _day_factor
		var flicker := 1.0 + 0.13 * sin(_time * 11.0) + 0.07 * sin(_time * 23.7)
		_fire_light.light_energy = (0.7 + 2.0 * night) * flicker
	_update_weather(delta)
	if _water_mat != null:
		_water_mat.uv1_offset = Vector3(_time * 0.008, _time * 0.005, 0.0)

	_autosave_t += delta
	if _autosave_t >= 10.0:
		_autosave_t = 0.0
		GameState.save()

	var econ_active := _state == UiState.PLAYING or _state == UiState.SHOP or _state == UiState.VILLAGE
	if econ_active and _screenshot_path == "" and _workforce != null:
		_workforce.tick(delta)
		_shop_ui.external_unpaid = _workforce.unpaid

	# Спавнер держит популяцию: не больше 26 одновременно (старый bt.animalMax).
	_spawn_t += delta
	if _spawn_t >= 2.0:
		_spawn_t = 0.0
		if _animals.size() < ANIMAL_MAX and _state != UiState.PAUSED and FeatureFlags.rung % 10 != 6:
			_spawn_animal()
			if _state == UiState.START or _state == UiState.SHOP or _state == UiState.VILLAGE:
				var a := _animals[_animals.size() - 1]
				if is_instance_valid(a):
					a.set_photo_hold(true)

	_tick_fps(delta)

	# Чанки (этап 2): фокус/направление взгляда — менеджер сам решит, что грузить.
	if _world_builder != null and _player != null and _player.camera != null:
		var vd := -_player.camera.global_transform.basis.z
		var aiming_now: bool = _weapon != null and _weapon.get("aiming") == true
		_world_builder.set_focus(_player.global_position, vd, aiming_now)

	var driving := _car != null and _car.driving
	var want_fire := false
	if _state == UiState.PLAYING and _screenshot_path == "":
		if _hud != null and _hud.touch_mode:
			if driving:
				_car.set_touch_drive(_hud.get_touch_move())
				_player.set_touch_move(Vector2.ZERO)
			else:
				want_fire = _hud.fire_pressed
				_player.set_touch_move(_hud.get_touch_move(), _hud.is_touch_sprinting())
				_car.set_touch_drive(Vector2.ZERO)
		else:
			want_fire = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
				and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if _weapon != null:
		_weapon.fire_requested = want_fire
		_weapon.blocked = _state != UiState.PLAYING or _player.frozen or driving

	if _forage != null:
		_forage.active = _state == UiState.PLAYING and _screenshot_path == "" and not driving

	if _hud != null:
		_hud.set_money(GameState.money)
		_hud.set_stock(GameState.used(), GameState.capacity())
		var wname := GameState.current_weapon
		if _weapon != null and _weapon.data != null:
			wname = _weapon.data.display_name
		var mag_now := _weapon.get_magazine() if _weapon != null else 0
		var ammo_text := "%d / %d" % [mag_now, GameState.get_ammo(GameState.current_weapon)]
		if _weapon != null and _weapon.is_reloading():
			ammo_text += " · перезарядка"
		_hud.set_weapon(wname, ammo_text)
		_hud.set_lock_hint(_state == UiState.PLAYING and not _hud.touch_mode \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and _screenshot_path == "")
		if _tut_stage >= 0:
			_update_tutorial(delta)
		else:
			_hud.set_hint(_current_hint())
	_update_harvest(delta)
	_update_touch_hud()
	_update_trace_pools(delta)
	_quest_t -= delta
	if _quest_t <= 0.0:
		_quest_t = 1.0
		_check_quests()
	_wind_t -= delta
	if _wind_t <= 0.0:
		_wind_t = 0.25
		_update_wind_indicator()
	# Вес рюкзака влияет на скорость пешком (этап 2).
	if _player != null:
		_player.load_mult = GameState.load_speed_mult()
		_player.allow_sprint = GameState.carried_weight() <= GameState.CARRY_MAX_KG
		_update_minimap()


func _advance_clock(delta: float) -> void:
	GameState.day_clock += delta
	if GameState.day_clock >= GameState.DAY_LENGTH:
		GameState.day_clock -= GameState.DAY_LENGTH
		GameState.day += 1
		GameState.ensure_orders()
		GameState.save()
		if _hud != null:
			_hud.toast("День %d. Свежие заказы ждут в деревне (V)" % GameState.day, 4.0)


func _update_minimap() -> void:
	var points: Array = [{"kind": "shop", "pos": Vector3(0.0, 0.0, -55.0)}]
	for a in _animals:
		if is_instance_valid(a) and a.data != null:
			points.append({"kind": "animal", "pos": a.global_position, "aggressive": a.data.aggressive})
	if GameState.has_car and _car != null:
		points.append({"kind": "car", "pos": _car.global_position})
	if _dog != null:
		var dp := _dog.get_found_pos()
		if is_finite(dp.x):
			points.append({"kind": "dog_target", "pos": dp})
	_hud.set_minimap(_player.global_position, points, _screenshot_path == "", _player.yaw)


## Снимок метрик кадра для оверлея/пролёта (этап 2).
func _perf_stats() -> Dictionary:
	var n := _frame_ms.size()
	if n == 0:
		return {}
	var sorted_ms := _frame_ms.duplicate()
	sorted_ms.sort()
	var sum := 0.0
	for v in _frame_ms:
		sum += v
	var worst: float = sorted_ms[n - 1]
	var p95: float = sorted_ms[mini(n - 1, int(0.95 * float(n)))]
	var chunks_loaded := 0
	var chunks_total := 0
	if _world_builder != null and _world_builder.has_method("chunk_counts"):
		var cc: Dictionary = _world_builder.call("chunk_counts")
		chunks_loaded = int(cc.get("loaded", 0))
		chunks_total = int(cc.get("total", 0))
	return {
		"fps": _fps_value,
		"frame_ms": sum / float(n),
		"worst_ms": worst,
		"p95_ms": p95,
		"draw_calls": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
		"triangles": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)),
		"tex_mem_mb": float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)) / 1048576.0,
		"mem_mb": float(OS.get_static_memory_usage()) / 1048576.0,
		"chunks_loaded": chunks_loaded,
		"chunks_total": chunks_total,
		"animals": _animals.size(),
		"quality": _quality_level,
	}


func _tick_fps(delta: float) -> void:
	_frame_ms.append(delta * 1000.0)
	if _frame_ms.size() > 240:
		_frame_ms.pop_front()
	_perf_t -= delta
	if _perf_t <= 0.0:
		_perf_t = 0.25
		if _hud != null and GameState.perf_overlay_on:
			_hud.set_perf_stats(_perf_stats())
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


func _dist_xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _current_hint() -> String:
	if _state != UiState.PLAYING or _screenshot_path != "":
		return ""
	var touch := _hud != null and _hud.touch_mode
	if _car != null and _car.driving:
		return "Джойстик — ехать · кнопка «Выйти из машины»" if touch else "F — выйти • WASD — ехать"
	if GameState.has_car and _car != null and _dist_xz(_player.global_position, _car.global_position) < 5.0:
		return "Нажмите «Действие: машина»" if touch else "F — сесть в машину"
	if _dist_xz(_player.global_position, Vector3(0.0, 0.0, -55.0)) < 7.0:
		return "Нажмите «Действие: магазин»" if touch else "B — открыть магазин"
	if _time - _play_started_at < 15.0:
		if touch:
			return "Джойстик — движение · свайп справа — обзор · «Огонь» — выстрел"
		return "WASD — движение · Shift — бег · ЛКМ — выстрел · Esc — пауза"
	return ""


# --------------------------------------------------------- состояния игры

## Обучение новичка (блок 5): этапы движение->добыча->продажа->завод.
func _maybe_begin_tutorial() -> void:
	if GameState.tutorial_done:
		return
	_tut_stage = 0
	_tut_timer = 20.0
	_hud.toast("Добро пожаловать! Короткое обучение — по низу экрана", 4.0)


func _update_tutorial(delta: float) -> void:
	_tut_timer -= delta
	match _tut_stage:
		0:
			_hud.set_hint("Идите в лес (WASD/джойстик), добудьте первое мясо: ЛКМ — выстрел")
			if _tut_got_meat or _tut_timer <= 0.0:
				_tut_stage = 1
				_tut_timer = 120.0
				_hud.toast("Мясо в рюкзаке! Несите в магазин — жёлтая точка на карте, клавиша B", 4.0)
		1:
			_hud.set_hint("Магазин у дороги: подойдите и нажмите B / «Действие: магазин», продайте мясо за деньги")
			if _tut_timer <= 0.0 or GameState.money >= 80.0:
				_tut_stage = 2
				_tut_timer = 120.0
				_hud.toast("Ещё выгоднее: мясо на заводе перерабатывают в колбасу (дороже)", 4.0)
		2:
			_hud.set_hint("Завод — у деревни (северо-запад от магазина). Откройте V / «Дом» и задайте рецепт")
			if _tut_timer <= 0.0:
				_tut_stage = -1
				GameState.tutorial_done = true
				GameState.save()
				_hud.toast("Обучение пройдено. Охота, продажа, завод — дальше сами!", 4.0)


func _start_game() -> void:
	_maybe_begin_tutorial()
	if _state != UiState.START:
		return
	_state = UiState.PLAYING
	_play_started_at = _time
	Sfx.set_music(false)
	_hud.hide_menus()
	_player.frozen = false
	_set_animals_hold(false)
	_capture_mouse()
	if _offline_report != "":
		_hud.toast(_offline_report, 6.0)
		_offline_report = ""
	else:
		_hud.toast("Охота началась. Лес полон зверей, магазин и деревня ждут к югу по тропинке")


func _pause_game() -> void:
	if _state != UiState.PLAYING:
		return
	_state = UiState.PAUSED
	Sfx.set_music(true)
	_player.frozen = true
	_set_animals_hold(true)
	GameState.save()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud.show_pause()
	_hud.set_fps(_fps_value)


func _resume_game() -> void:
	if _state != UiState.PAUSED:
		return
	_state = UiState.PLAYING
	_hud.hide_menus()
	Sfx.set_music(false)
	_set_animals_hold(false)
	_player.frozen = _car != null and _car.driving
	_capture_mouse()


func _open_shop() -> void:
	if _state != UiState.PLAYING or (_car != null and _car.driving):
		return
	_state = UiState.SHOP
	Sfx.set_music(true)
	_player.frozen = true
	_set_animals_hold(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud.set_touch_ui_blocked(true)
	_shop_ui.open_shop()
	Sfx.play_ui()


func _open_village() -> void:
	if _state != UiState.PLAYING or (_car != null and _car.driving):
		return
	_state = UiState.VILLAGE
	Sfx.set_music(true)
	_player.frozen = true
	_set_animals_hold(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud.set_touch_ui_blocked(true)
	_shop_ui.open_village()
	Sfx.play_ui()


func _on_panels_closed() -> void:
	if _state != UiState.SHOP and _state != UiState.VILLAGE:
		return
	_state = UiState.PLAYING
	Sfx.set_music(false)
	_set_animals_hold(false)
	_player.frozen = _car != null and _car.driving
	_hud.set_touch_ui_blocked(false)
	_capture_mouse()


func _capture_mouse() -> void:
	if _hud == null or not _hud.touch_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _toggle_sound() -> void:
	GameState.sound_enabled = not GameState.sound_enabled
	GameState.save()
	Sfx.set_enabled(GameState.sound_enabled and FeatureFlags.audio)
	_hud.set_sound_label("Звук: вкл" if GameState.sound_enabled else "Звук: выкл")
	_hud.toast("Звук включён" if GameState.sound_enabled else "Звук выключен")


func _reset_save() -> void:
	GameState.reset_save()
	_shop_ui.external_unpaid = false
	_shop_ui.external_blocked = false
	if _workforce != null:
		_workforce.reset_runtime()
	if _dog != null:
		_dog.queue_free()
		_dog = null
	_carcasses.clear()
	_bait_pos = Vector3.INF
	_bait_until = -1.0
	if _bait_node != null:
		_bait_node.visible = false
	if _blind_node != null:
		_blind_node.visible = false
	_harvest_target = null
	_harvest_t = 0.0
	if _car != null:
		_car.driving = false
		_car.speed = 0.0
		_car.visible = false
		_car.heading = 0.0
		_car.rotation.y = 0.0
		_car.global_position = TerrainMath.ground_pos(2.5, 34.0, 0.2)
		_weapon.visible = true
	_weapon.set_weapon(_load_weapon("rifle"))
	if _village_world != null:
		_village_world.refresh()
	Sfx.set_enabled(GameState.sound_enabled and FeatureFlags.audio)
	_apply_quality(true)
	_hud.set_sound_label("Звук: вкл" if GameState.sound_enabled else "Звук: выкл")
	_hud.set_quality_label(_quality_label())
	# Сброс ведёт на стартовое меню, как перезагрузка страницы в старой версии.
	_shop_ui.close_all()
	_state = UiState.START
	_player.respawn()
	_player.frozen = true
	_set_animals_hold(true)
	_hud.show_start()
	Sfx.set_music(true)
	if not _hud.touch_mode:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# -------------------------------------------------------------- графика

func _apply_quality(initial: bool) -> void:
	var mode := GameState.quality_mode
	if mode != "auto":
		_quality_level = mode
	elif initial:
		_quality_level = "medium" if (_hud != null and _hud.touch_mode) else "high"
	if FeatureFlags.safe_mode:
		_quality_level = "low"
	var scale := float(SCALE_BY_LEVEL.get(_quality_level, 1.0))
	var vp := get_viewport()
	# Чёткость прежде всего: на High масштаб 1.0 (родное разрешение), без TAA/FXAA.
	var vp_rid: RID = vp.call("get_viewport_rid") if vp.has_method("get_viewport_rid") else RID()
	if vp_rid.is_valid() and RenderingServer.has_method("viewport_set_scaling_3d_mode"):
		RenderingServer.viewport_set_scaling_3d_mode(vp_rid, RenderingServer.VIEWPORT_SCALING_3D_MODE_BILINEAR)
		RenderingServer.viewport_set_scaling_3d_scale(vp_rid, scale)
	var msaa := RenderingServer.VIEWPORT_MSAA_DISABLED
	match _quality_level:
		"medium":
			msaa = RenderingServer.VIEWPORT_MSAA_2X
		"high":
			# ПК (Forward+): 4x. Телефон (Mobile): 2x — дешевле и всё ещё гладко.
			msaa = RenderingServer.VIEWPORT_MSAA_2X if (_hud != null and _hud.touch_mode) else RenderingServer.VIEWPORT_MSAA_4X
	if vp_rid.is_valid() and RenderingServer.has_method("viewport_set_msaa_3d"):
		RenderingServer.viewport_set_msaa_3d(vp_rid, msaa)
	if _player != null and _player.camera != null:
		_player.camera.far = float(FAR_BY_LEVEL.get(_quality_level, 800.0))
	if _sun != null:
		_sun.shadow_enabled = _quality_level != "low"
	if _world_builder != null:
		_world_builder.set_quality_ranges(_quality_level)
	_apply_env_quality()


## Этап 3 (2.3/2.4): bloom и объём — по пресету; Низкое без лучей и частиц.
func _apply_env_quality() -> void:
	if _env == null:
		return
	var is_touch := _hud != null and _hud.touch_mode
	match _quality_level:
		"low":
			_env.glow_enabled = false
			_shafts_on = false
		"medium":
			_env.glow_enabled = FeatureFlags.glow
			_shafts_on = is_touch and FeatureFlags.light_shafts
		"high":
			_env.glow_enabled = FeatureFlags.glow
			_shafts_on = is_touch and FeatureFlags.light_shafts
	# Этап 3 (2.5): лимиты частиц по качеству; на Низком — без лишнего.
	if _rain != null:
		_rain.amount = 380 if _quality_level == "low" else 700
	if _ambient != null:
		match _quality_level:
			"low":
				_ambient.amount = 0
				_ambient.emitting = false
			"medium":
				_ambient.amount = 70
				_ambient.emitting = true
			"high":
				_ambient.amount = 130
				_ambient.emitting = true
		if not FeatureFlags.ambient_particles and _ambient != null:
			_ambient.amount = 0
			_ambient.emitting = false
	if _env_has("volumetric_fog_enabled"):
		# Настоящий объёмный туман — только Forward+ (десктоп), High.
		_env.set("volumetric_fog_enabled", _quality_level == "high" and not is_touch and FeatureFlags.volumetric)
	if _shafts_root != null:
		_shafts_root.visible = _shafts_on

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


func _load_all_animal_data() -> void:
	for key in GameState.SPECIES_KEYS:
		var path := "res://data/animals/%s.tres" % key
		var r: AnimalData = null
		if ResourceLoader.exists(path):
			r = ResourceLoader.load(path) as AnimalData
		_animal_cache[key] = r if r != null else AnimalData.create_default(key)


func _select_weapon(key: String, show_toast: bool = true) -> void:
	if GameState.owns_weapon(key):
		if GameState.set_current_weapon(key):
			_weapon.set_weapon(_load_weapon(key))
			if show_toast:
				_hud.toast("Оружие: " + _load_weapon(key).display_name)
	else:
		_hud.toast("Этот ствол ещё не куплен — магазин (B)")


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
	_hud.toast("Нет патронов: %s — магазин (B)" % weapon_name)
	Sfx.play_ui()


func _on_look_delta(delta_rad: Vector2) -> void:
	if _state == UiState.PLAYING and _player != null:
		var sens := 1.0
		var sv = GameState.get("mouse_sens")
		if sv is float or sv is int:
			sens = float(sv)
		var aim_k := 0.0
		if _weapon != null:
			aim_k = _weapon.get_aim_factor()
		_player.look(delta_rad * sens * lerpf(1.0, 0.45, aim_k))


## Звук шага (Sfx.play_step добавит блок 5; здесь — безопасный вызов).
func _on_player_footstep(sprint: bool) -> void:
	if _state != UiState.PLAYING:
		return
	if Sfx.has_method("play_step"):
		Sfx.call("play_step", sprint)


## Смерть в машине: сначала выходим из машины (respawn внутри Player
## телепортирует в лагерь уже после сигнала died), иначе машина
## продолжит держать игрока у себя каждый physics-кадр.
## Вышел из машины (в т.ч. смертью): груз возвращается на себя, остаток — в багажнике.
func _after_car_exit() -> void:
	var left := GameState.unload_car_trunk()
	if left > 0:
		_hud.toast("Рюкзак полон: %d предм. осталось в багажнике" % left, 2.5)


func _ensure_trace_assets() -> void:
	if _track_mesh != null:
		return
	_track_mesh = CylinderMesh.new()
	_track_mesh.top_radius = 0.16
	_track_mesh.bottom_radius = 0.19
	_track_mesh.height = 0.02
	_track_mesh.radial_segments = 8
	_track_mat = StandardMaterial3D.new()
	_track_mat.albedo_color = Color(0.20, 0.15, 0.09)
	_track_mat.roughness = 1.0
	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 0.10
	_drop_mesh.height = 0.20
	_drop_mesh.radial_segments = 7
	_drop_mesh.rings = 4
	_drop_mat = StandardMaterial3D.new()
	_drop_mat.albedo_color = Color(0.28, 0.20, 0.10)
	_drop_mat.roughness = 1.0


func _pool_spawn(pool: Array, mesh: Mesh, mat: Material, cap: int, life: float, pos: Vector3, scl: float) -> void:
	_ensure_trace_assets()
	var entry: Dictionary = {}
	for e in pool:
		if float(e["life"]) <= 0.0:
			entry = e
			break
	if entry.is_empty():
		if pool.size() >= cap:
			# переиспользуем самый старый
			var oldest: Dictionary = pool[0]
			for e in pool:
				if float(e["life"]) < float(oldest["life"]):
					oldest = e
			entry = oldest
		else:
			var node := MeshInstance3D.new()
			node.mesh = mesh
			node.material_override = mat
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(node)
			entry = {"n": node, "life": 0.0, "max": life}
			pool.append(entry)
	var node2: MeshInstance3D = entry["n"]
	node2.global_position = TerrainMath.ground_pos(pos.x, pos.z, 0.015)
	node2.rotation.y = randf() * TAU
	node2.scale = Vector3(scl, 1.0, scl)
	node2.visible = true
	entry["life"] = life
	entry["max"] = life
	entry["scl"] = scl


## Следы копыт (животные зовут из _blood_moved).
func spawn_track(pos: Vector3) -> void:
	_pool_spawn(_track_pool, _track_mesh, _track_mat, 70, 90.0, pos, randf_range(0.8, 1.3))


## Помёт зверя — ещё один знак для выслеживания.
func spawn_dropping(pos: Vector3) -> void:
	_pool_spawn(_drop_pool, _drop_mesh, _drop_mat, 24, 150.0, pos, randf_range(0.8, 1.2))


func _update_trace_pools(delta: float) -> void:
	for pool in [_track_pool, _drop_pool]:
		for e in pool:
			var life := float(e["life"]) - delta
			e["life"] = life
			var node: MeshInstance3D = e["n"]
			if life <= 0.0:
				node.visible = false
				continue
			var fade_from := float(e["max"]) * 0.18
			if life < fade_from and life > 0.0:
				var k := clampf(life / fade_from, 0.0, 1.0)
				var scl := float(e.get("scl", 1.0)) * k
				node.scale = Vector3(scl, 1.0, scl)


## Ближайшая туша в радиусе разделки (3.5 м) или null.
func _nearest_carcass() -> Animal:
	var best: Animal = null
	var best_d := 3.5
	for c in _carcasses:
		var a := c as Animal
		if not is_instance_valid(a) or a.harvested:
			continue
		var d := _dist_xz(_player.global_position, a.global_position)
		if d < best_d:
			best_d = d
			best = a
	return best


var _cur_zone: int = -1
var _seen_zones: Dictionary = {}
const ZONE_HINTS := {
	0: "Вы на лугу. Олени и зайцы держатся ближе к опушкам",
	1: "Болото у озера: топко, кабаны подходят ближе",
	2: "Густой лес: тихо и темно. Кабаны и медведи",
	3: "Горы: медведи и кабаны. Держите дистанцию",
}


## Смена зоны: подпись в HUD + подсказка при первом входе.
func _update_zone_label() -> void:
	if _player == null or _hud == null:
		return
	var z := TerrainMath.zone_at(_player.global_position.x, _player.global_position.z)
	_hud.set_zone_text(TerrainMath.ZONES[z])
	if z != _cur_zone:
		_cur_zone = z
		if not bool(_seen_zones.get(z, false)):
			_seen_zones[z] = true
			_hud.toast(String(ZONE_HINTS.get(z, "")), 3.5)


## Ветер/шум/тревога для HUD-виджета (этап 2, каждые 0.25 с).
func _update_wind_indicator() -> void:
	if _hud == null or _player == null or _player.camera == null:
		return
	var basis := _player.camera.global_transform.basis
	var fwd := Vector2(-basis.z.x, -basis.z.z).normalized()
	var right := Vector2(basis.x.x, basis.x.z).normalized()
	var wind := TerrainMath.WIND_DIR.normalized()
	var local := Vector2(wind.dot(right), wind.dot(fwd))
	var ang := atan2(local.x, local.y)
	var alert := 0.0
	for a in _animals:
		var an := a as Animal
		if is_instance_valid(an):
			alert = maxf(alert, float(an.get("_suspicion")))
	_hud.set_wind_indicator(ang, float(_player.noise_level) / 1.2, alert)
	_update_zone_label()


## Завершить разделку: мясо в рюкзак по вместимости, туша убирается.
func _complete_harvest(animal: Animal) -> void:
	if animal == null or not is_instance_valid(animal) or animal.harvested:
		return
	var total := animal.meat_total()
	var added := GameState.add_item("meat", total)
	animal.harvested = true
	_carcasses.erase(animal)
	_tut_got_meat = true
	if added > 0:
		_hud.toast("Разделано: мяса +%d (рюкзак %.0f кг)" % [added, GameState.carried_weight()], 2.5)
	else:
		_hud.toast("Рюкзак полон — мясо потеряно. Продайте что-нибудь или сходите к машине", 3.0)
	if animal.giant:
		GameState.stats["giant_killed"] = 1
		GameState.save()
		_check_quests()


## Каждый кадр: контекстная кнопка «Действие», кольцо перезарядки,
## подсветка приседа (этап 1 задания: вместо постоянных Магазин/Дом/Машина).
func _update_touch_hud() -> void:
	if _hud == null:
		return
	if _weapon != null:
		_hud.set_reload_frac(_weapon.reload_frac())
	if _player == null:
		return
	_hud.set_crouch_on(_player.crouching)
	var kind := ""
	var text := ""
	if _state == UiState.PLAYING:
		if _car != null and _car.driving:
			kind = "car"
			text = "Выйти из машины"
		elif _car != null and GameState.has_car and _dist_xz(_player.global_position, _car.global_position) < 5.0:
			kind = "car"
			text = "Действие: машина"
		elif _player.global_position.distance_to(Vector3(0.0, 0.0, -55.0)) < 9.0:
			kind = "shop"
			text = "Действие: магазин"
	_hud.set_action_context(kind, text)


func _update_harvest(delta: float) -> void:
	if _state != UiState.PLAYING or (_car != null and _car.driving):
		_harvest_t = 0.0
		_harvest_target = null
		_hud.set_harvest_visible(false)
		return
	var target := _nearest_carcass()
	_hud.set_harvest_visible(target != null)
	if target == null:
		_harvest_t = 0.0
		_harvest_target = null
		return
	if _harvest_target != target:
		_harvest_target = target
		_harvest_t = 0.0
		_harvest_from = _player.global_position
	if Input.is_action_pressed("harvest"):
		if _player.global_position.distance_to(_harvest_from) > 0.8:
			_harvest_t = 0.0
			_harvest_from = _player.global_position
		_harvest_t += delta
		_hud.set_hint("Разделка туши… %d%% (не двигайтесь)" % int(100.0 * _harvest_t / 2.5))
		if _harvest_t >= 2.5:
			_complete_harvest(target)
			_harvest_t = 0.0
			_harvest_target = null
	elif _harvest_t > 0.0:
		_harvest_t = 0.0
	else:
		_hud.set_hint("Удерживайте E — разделать тушу (%s)" % target.data.display_name)


## --- этап 2: среда для животных и игрока
func env_day_factor() -> float:
	return _day_factor


func env_rain() -> float:
	return _rain_k


func bait_position() -> Vector3:
	if _time > _bait_until:
		return Vector3.INF
	return _bait_pos


## Игрок за засидкой в приседе — почти невидим (чувства зверей ×0.35).
func player_concealed() -> bool:
	if _blind_node == null or _player == null:
		return false
	if not bool(_player.get("crouching")):
		return false
	var to_p := _player.global_position - _blind_pos
	to_p.y = 0.0
	if to_p.length() > 1.8:
		return false
	# игрок позади ширмы относительно её «лица»
	return to_p.normalized().dot(_blind_fwd) < -0.15


func _place_bait() -> void:
	if _state != UiState.PLAYING or (_car != null and _car.driving):
		return
	if GameState.baits <= 0:
		_hud.toast("Нет приманок — купите в магазине (B, 25$)")
		return
	GameState.baits -= 1
	GameState.save()
	var fwd := -_player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	_bait_pos = TerrainMath.ground_pos(_player.global_position.x + fwd.x * 2.0, _player.global_position.z + fwd.z * 2.0, 0.1)
	_bait_until = _time + 120.0
	if _bait_node == null:
		_bait_node = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.35
		sm.height = 0.35
		sm.radial_segments = 8
		sm.rings = 4
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.42, 0.30, 0.14)
		bm.roughness = 1.0
		_bait_node.mesh = sm
		_bait_node.material_override = bm
		_bait_node.name = "Bait"
		add_child(_bait_node)
	_bait_node.global_position = _bait_pos
	_bait_node.visible = true
	_hud.toast("Приманка поставлена: звери подойдут на запах", 2.5)


func _place_blind() -> void:
	if _state != UiState.PLAYING or (_car != null and _car.driving):
		return
	if not GameState.has_blind:
		_hud.toast("Засидки нет — купите в магазине (B, 150$)")
		return
	var fwd := -_player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	_blind_fwd = fwd
	_blind_pos = TerrainMath.ground_pos(_player.global_position.x + fwd.x * 1.3, _player.global_position.z + fwd.z * 1.3, 0.0)
	if _blind_node == null:
		_blind_node = Node3D.new()
		_blind_node.name = "Blind"
		var screen := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(2.4, 1.5)
		pm.orientation = PlaneMesh.FACE_Z
		screen.mesh = pm
		var sm := StandardMaterial3D.new()
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		sm.alpha_scissor_threshold = 0.45
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		if ResourceLoader.exists("res://assets/textures/foliage.png"):
			sm.albedo_texture = ResourceLoader.load("res://assets/textures/foliage.png")
		sm.albedo_color = Color(0.75, 0.85, 0.65)
		screen.material_override = sm
		screen.position = Vector3(0, 1.05, 0)
		screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_blind_node.add_child(screen)
		for sx in [-1.05, 1.05]:
			var post := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.035
			cm.bottom_radius = 0.045
			cm.height = 1.8
			post.mesh = cm
			post.position = Vector3(sx, 0.9, 0)
			_blind_node.add_child(post)
		add_child(_blind_node)
	_blind_node.global_position = _blind_pos
	_blind_node.rotation.y = atan2(-fwd.x, -fwd.z)
	_blind_node.visible = true
	_hud.toast("Засидка поставлена. Присядьте (C) за ширмой", 2.5)


## Проверка цепочки заданий старосты (этап 2): награда, рост деревни,
## при финальной стадии — спавн особо крупного медведя в горах.
func _check_quests() -> void:
	var r: Dictionary = GameState.check_quests()
	if bool(r.get("advanced", false)):
		var st := int(r.get("stage", GameState.quest_stage))
		if st < GameState.QUEST_DEFS.size():
			var qd: Dictionary = GameState.QUEST_DEFS[st]
			_hud.toast("Задание старосты выполнено! +%d$\nСледующее: %s" % [int(r.get("reward", 0)), String(qd["desc"])], 5.0)
		else:
			_hud.toast("Цепочка старосты завершена! +%d$\nОсобо крупный зверь добыт" % int(r.get("reward", 0)), 6.0)
		if _village_world != null:
			_village_world.refresh()
	_maybe_spawn_giant()


var _giant_spawned_flag_key := "giant_spawned"


## Гигант появляется один раз, когда цепочка дошла до него (стадия 5):
## огромный медведь в горах северо-запада.
func _maybe_spawn_giant() -> void:
	if GameState.quest_stage != 5:
		return
	if int(GameState.stats.get(_giant_spawned_flag_key, 0)) > 0:
		return
	GameState.stats[_giant_spawned_flag_key] = 1
	GameState.save()
	var gx := randf_range(-150.0, -110.0)
	var gz := randf_range(-150.0, -110.0)
	var pos := TerrainMath.ground_pos(gx, gz, 0.3)
	var a := _spawn_animal("bear", pos, true)
	if a != null:
		a.golden = false
		a.apply_giant()
		_hud.toast("ВЕСТЬ ИЗ ГОР: там бродит ОГРОМНЫЙ медведь. Северо-запад карты!", 6.0)


func _on_player_died() -> void:
	if _car != null and _car.driving:
		_car.exit_to_player()
		_after_car_exit()
		_weapon.visible = true


func _on_player_health(h: float, max_h: float) -> void:
	if max_h > 0.0:
		_hud.set_health(h / max_h)
	if h < _prev_health_value - 0.01 and _dmg_cooldown <= 0.0:
		Sfx.play_hurt()
		_dmg_cooldown = 0.6
	_prev_health_value = h


# ------------------------------------------------------------------ животные

func _set_animals_hold(value: bool) -> void:
	for a in _animals:
		if is_instance_valid(a):
			a.set_photo_hold(value)


func _pick_animal_data() -> AnimalData:
	var total := 0
	for k in _animal_cache.keys():
		total += int((_animal_cache[k] as AnimalData).spawn_weight)
	var roll := randi_range(1, total)
	for k in _animal_cache.keys():
		roll -= int((_animal_cache[k] as AnimalData).spawn_weight)
		if roll <= 0:
			return _animal_cache[k]
	return _animal_cache["deer"]


func _spawn_initial_animals() -> void:
	if FeatureFlags.rung % 10 == 6:
		return ## T6: мир без животных
	# КРАШ-ФИКС: в _ready спавним только героя у лагеря (фон меню).
	# Остальные — потоково после меню (_spawn_rest_deferred), без
	# блокировки главного потока загрузкой моделей всех видов сразу.
	_spawn_animal("deer", TerrainMath.ground_pos(3.5, 15.0, 0.2), true)


## Доспавн до ANIMAL_MAX по 2 зверя в кадр (загрузка моделей не висит
## на стартовом экране; ошибки одной модели не должны ронять старт).
func _spawn_rest_deferred() -> void:
	if FeatureFlags.rung % 10 == 6:
		return ## T6: мир без животных
	var guard := 0
	while _animals.size() < ANIMAL_MAX and guard < 400:
		_spawn_animal()
		guard += 1
		if guard % 2 == 0:
			await get_tree().process_frame
	FeatureFlags.boot_log("animals_rest_done n=%d" % _animals.size())


## Видовой состав по зонам (этап 2): болото — кабаны, горы — медведи и кабаны.
## Этап 3: барс — горы, выдра — у озера, волки — стаями (см. _spawn_animal).
const ZONE_SPAWN := {
	0: {"rabbit": 25, "deer": 30, "stag": 10, "fox": 10, "horse": 8, "bull": 5, "boar": 8, "bear": 4},
	1: {"rabbit": 20, "boar": 25, "deer": 15, "otter": 15, "fox": 5, "bear": 10, "wolf": 10},
	2: {"rabbit": 10, "deer": 20, "stag": 10, "fox": 12, "boar": 18, "bear": 15, "wolf": 15},
	3: {"bear": 25, "boar": 15, "snow_leopard": 15, "wolf": 25, "deer": 5, "fox": 5, "rabbit": 5, "stag": 5},
}


func _pick_animal_data_zone(zone: int) -> AnimalData:
	var table: Dictionary = ZONE_SPAWN.get(zone, ZONE_SPAWN[0])
	var total := 0
	for k in table.keys():
		total += int(table[k])
	var roll := randi_range(1, total)
	for k in table.keys():
		roll -= int(table[k])
		if roll <= 0:
			return _animal_cache[String(k)]
	return _pick_animal_data()


func _spawn_animal(forced_key: String = "", forced_pos: Vector3 = Vector3.ZERO, has_pos: bool = false) -> Animal:
	var spawn_pos := forced_pos
	if not has_pos:
		spawn_pos = _find_spawn_pos()
	var data: AnimalData
	if forced_key != "" and _animal_cache.has(forced_key):
		data = _animal_cache[forced_key]
	else:
		data = _pick_animal_data_zone(TerrainMath.zone_at(spawn_pos.x, spawn_pos.z))
	var a := Animal.new()
	a.name = "Animal_" + data.key
	var gold_chance := 0.06 if _day_factor < 0.35 else 0.02
	if randf() < gold_chance:
		a.golden = true ## редкий золотой зверь: x2 мяса; ночью шанс x3 (этап 2)
	a.setup(data, _player, spawn_pos)
	add_child(a)
	a.global_position = spawn_pos + Vector3(0, 0.3, 0)
	a.died.connect(_on_animal_died)
	_animals.append(a)
	if data.key == "deer" and (not is_instance_valid(_hero_deer)):
		_hero_deer = a
		a.rotation.y = 0.6
	# Стада оленей: иногда рядом пасётся ещё 2-3 особи (блок 1).
	if data.key == "deer" and not _in_herd_spawn and randf() < 0.4:
		_in_herd_spawn = true
		var n := randi_range(2, 3)
		for i in n:
			if _animals.size() >= ANIMAL_MAX:
				break
			var off := Vector3(randf_range(-6.0, 6.0), 0, randf_range(-6.0, 6.0))
			_spawn_animal("deer", spawn_pos + off, true)
		_in_herd_spawn = false
	# Волчьи стаи (этап 3): ещё 2-3 волка рядом.
	if data.key == "wolf" and not _in_herd_spawn and randf() < 0.55:
		_in_herd_spawn = true
		var nw := randi_range(2, 3)
		for i in nw:
			if _animals.size() >= ANIMAL_MAX:
				break
			var offw := Vector3(randf_range(-7.0, 7.0), 0, randf_range(-7.0, 7.0))
			_spawn_animal("wolf", spawn_pos + offw, true)
		_in_herd_spawn = false
	# Выдры держатся у озера (этап 3): у воды шанс стать выдрой повышен.
	return a


func _find_spawn_pos() -> Vector3:
	var fallback := TerrainMath.ground_pos(randf_range(-120.0, 120.0), randf_range(-140.0, 120.0))
	for attempt in 12:
		var x := randf_range(-185.0, 185.0)
		var z := randf_range(-185.0, 185.0)
		var xz := Vector2(x, z)
		if xz.distance_to(Vector2(_player.global_position.x, _player.global_position.z)) < 25.0:
			continue
		if xz.distance_to(TerrainMath.VILLAGE_CENTER) < 26.0:
			continue
		if xz.distance_to(TerrainMath.FACTORY_POS) < 12.0:
			continue
		if xz.distance_to(TerrainMath.WAREHOUSE_POS) < 9.0:
			continue
		return TerrainMath.ground_pos(x, z)
	return fallback


func _on_animal_died(animal: Animal, meat_added: int) -> void:
	# Этап 2: мясо — разделкой. Туша остаётся на месте до E/кнопки.
	_carcasses.append(animal)
	if animal.giant:
		_hud.toast("ОСОБО КРУПНЫЙ ЗВЕРЬ!
Подойдите и разделайте тушу (E)", 5.0)
	else:
		_hud.toast("%s добыт! Подойдите к туше и удерживайте E — разделать" % animal.data.display_name, 3.5)
	# Блок 4: журнал охоты, опыт охотника, трофеи золотых зверей.
	GameState.record_kill(animal.data.key, animal.golden)
	var xp_gain := animal.data.meat_amount * 2 + 4
	if animal.golden:
		xp_gain += animal.data.meat_amount * 2 + 25
		_hud.toast("ЗОЛОТОЙ ЗВЕРЬ! Двойное мясо, запись в журнале деревни", 4.5)
	var new_lvl := GameState.add_xp(xp_gain)
	if new_lvl > 0:
		_hud.toast("Уровень охотника повышен: %d! Улучшения оружия — в магазине (B)" % new_lvl, 5.0)
	_animals.erase(animal)
	if _hero_deer == animal:
		_hero_deer = null



func _hero_animal() -> Animal:
	if is_instance_valid(_hero_deer):
		return _hero_deer
	var best: Animal = null
	var best_d := 1e18
	var camp := Vector2(0.0, 30.0)
	for a in _animals:
		if not is_instance_valid(a):
			continue
		var d := Vector2(a.global_position.x, a.global_position.z).distance_to(camp)
		if d < best_d:
			best_d = d
			best = a
	return best


# ------------------------------------------------------------------ экономика

func _on_econ_action(text: String) -> void:
	if _hud != null:
		_hud.toast(text)
	if _village_world != null:
		_village_world.refresh()


## Собака-ищейка (блок 4): после покупки (сигнал UI) и при старте с сейвом.
func _spawn_dog_if_owned() -> void:
	if not GameState.has_dog or _dog != null:
		return
	_dog = Dog.new()
	_dog.name = "Dog"
	add_child(_dog)
	_dog.setup(_player, self)
	_dog.found_wounded.connect(_on_dog_found)
	if _hud != null:
		_hud.toast("Собака с вами: находит раненую добычу и лает на неё", 4.0)


func _on_dog_found(_pos: Vector3) -> void:
	if _state != UiState.PLAYING:
		return
	_hud.toast("Собака нашла раненого зверя! Жёлтая метка — на миникарте")
	_hud.set_hint("Собака нашла раненого зверя — следуйте на лай")


func _on_car_purchased() -> void:
	if _car != null:
		_car.park_near(_player.global_position)


func _on_job_finished(key: String, count: int) -> void:
	var recipe: Dictionary = GameState.RECIPES_DATA.get(key, {})
	var rname := String(recipe.get("name", key))
	_hud.toast("Готово: %s ×%d" % [rname, count])
	Sfx.play_buy()


func _on_forage_got(item_name: String, amount: int) -> void:
	_hud.toast("+%d %s" % [amount, item_name.to_lower()])
	Sfx.play_ui()


func _signed(v: int) -> String:
	return ("+" if v >= 0 else "") + str(v)


func _run_offline_if_needed() -> void:
	var elapsed := int(Time.get_unix_time_from_system()) - GameState.saved_at_unix
	if elapsed <= 5:
		return
	if GameState.hired_count() == 0 and GameState.job.is_empty():
		return
	GameState.suppress_saves = true
	var res := _workforce.simulate_offline(elapsed)
	GameState.suppress_saves = false
	GameState.save()
	var mins := int(round(float(int(res["seconds"])) / 60.0))
	var suffix := ", зарплату не заплатили" if bool(res["unpaid"]) else ""
	_offline_report = "Пока вас не было (%d мин): мяса %s, денег %s$%s" % [
		mins, _signed(int(res["meat"])), _signed(int(res["money"])), suffix]


# ------------------------------------------------------------------ машина

func _toggle_car() -> void:
	if _car == null or _state != UiState.PLAYING:
		return
	if _car.driving:
		_car.exit_to_player()
		_after_car_exit()
		_player.global_position = _car.find_exit_position(_player.global_position)
		_player.velocity = Vector3.ZERO
		_weapon.visible = true
	elif GameState.has_car and _car.is_player_near(5.0):
		GameState.load_car_trunk()
		_car.enter()
		_hud.toast("Груз в багажнике машины", 1.8)
		_weapon.visible = false
	elif not GameState.has_car:
		_hud.toast("Внедорожник — в магазине (B), 2400$")


# --------------------------------------------------------------- скриншоты

## Стресс-пролёт (этап 2 блок 0): камера летит по точкам карты, метрики
## пишутся в user://perf_report.txt и в stdout строками PERF|. Цифры из
## headless-CI — НЕ FPS телефона (нет GPU-рендера), честно так и помечено.
func _start_flythrough() -> void:
	_state = UiState.PLAYING
	_player.frozen = true
	_hud.hide_menus()
	_set_animals_hold(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fly_path = [Vector2(0, 30), Vector2(0, -55), Vector2(-120, -120), Vector2(120, 120), Vector2(75, 55), Vector2(0, 30)]
	_fly_t = 0.0
	_frame_ms.clear()


func _update_flythrough(delta: float) -> void:
	_fly_t += delta
	# Длина контура и скорость, чтобы уложиться в _fly_seconds.
	var total := 0.0
	for i in _fly_path.size():
		var a := _fly_path[i]
		var b := _fly_path[(i + 1) % _fly_path.size()]
		total += a.distance_to(b)
	var dist := _fly_t / _fly_seconds * total
	var pos := _fly_path[0]
	var ahead := _fly_path[1]
	var acc := 0.0
	for i in _fly_path.size():
		var a := _fly_path[i]
		var b := _fly_path[(i + 1) % _fly_path.size()]
		var seg := a.distance_to(b)
		if acc + seg >= dist:
			var f := clampf((dist - acc) / maxf(seg, 0.001), 0.0, 1.0)
			pos = a.lerp(b, f)
			ahead = b
			break
		acc += seg
	var ground := TerrainMath.height_at(pos.x, pos.y)
	_player.global_position = Vector3(pos.x, ground + 5.0, pos.y)
	var d := Vector2(ahead.x - pos.x, ahead.y - pos.y)
	if d.length() > 0.01:
		_player.set("yaw", atan2(-d.x, -d.y))
	_player.set("pitch", -0.22)
	_player.call("look", Vector2.ZERO)
	if _fly_t >= _fly_seconds:
		_finish_flythrough()


func _finish_flythrough() -> void:
	var st := _perf_stats()
	var txt := "PERF flythrough %.0fs quality=%s fps=%d frame_ms=%.2f worst_ms=%.2f p95_ms=%.2f draw_calls=%d triangles=%d tex_mb=%.1f mem_mb=%.1f chunks=%d/%d animals=%d (headless CI: НЕ FPS телефона)" % [
		_fly_seconds, String(st.get("quality", "?")), int(st.get("fps", 0)), float(st.get("frame_ms", 0.0)),
		float(st.get("worst_ms", 0.0)), float(st.get("p95_ms", 0.0)), int(st.get("draw_calls", 0)), int(st.get("triangles", 0)),
		float(st.get("tex_mem_mb", 0.0)), float(st.get("mem_mb", 0.0)), int(st.get("chunks_loaded", 0)), int(st.get("chunks_total", 0)), int(st.get("animals", 0))]
	print(txt)
	var f := FileAccess.open("user://perf_report.txt", FileAccess.WRITE)
	if f != null:
		f.store_line(txt)
		f.close()
	get_tree().quit(0)


func _start_screenshot_mode() -> void:
	_state = UiState.PLAYING
	_player.frozen = true
	_hud.hide_menus()
	_apply_cam_preset(_screenshot_preset if _screenshot_preset != "" else "spawn")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_sun(0.0)
	_run_screenshot()


## Кнопка «Точки съёмки А/Б/В» (этап 1): телепорт в точку эталона,
## PNG в user://shots/, превью на весь экран для снимка телефоном.
func _shot_point_requested() -> void:
	if _state == UiState.PAUSED:
		_resume_game()
	if _state != UiState.PLAYING or _player == null:
		return
	var names := ["refA", "refB", "refC"]
	_shot_idx = (_shot_idx + 1) % names.size()
	var pname: String = names[_shot_idx]
	_apply_cam_preset(pname)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		_hud.toast("Скриншот не удался")
		return
	DirAccess.make_dir_recursive_absolute("user://shots")
	var path := "user://shots/ref_%s.png" % pname
	img.save_png(path)
	_hud.show_shot_preview(ImageTexture.create_from_image(img),
		"Точка %s · %s\nСделайте снимок экрана телефона кнопками — это кадр для сравнения" % [pname.to_upper(), path])


func _apply_cam_preset(preset: String) -> void:
	var hero := _hero_animal()
	match preset:
		"deer":
			if hero != null:
				hero.set_photo_hold(true)
				var deer_pos := hero.global_position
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
			if hero != null:
				hero.set_photo_hold(true)
		"night":
			GameState.day_clock = 0.80 * GameState.DAY_LENGTH
			_player.global_position = TerrainMath.ground_pos(0.0, 28.0, 0.3)
			_player.yaw = 0.5
			_player.pitch = -0.05
			if hero != null:
				hero.set_photo_hold(true)
		"lake":
			_player.global_position = TerrainMath.ground_pos(58.0, 40.0, 0.6)
			_player.yaw = -2.2
			_player.pitch = -0.04
			if hero != null:
				hero.set_photo_hold(true)
		"village":
			_player.global_position = TerrainMath.ground_pos(0.0, -38.0, 0.6)
			_player.yaw = 0.15
			_player.pitch = -0.02
			if hero != null:
				hero.set_photo_hold(true)
		"refA": # точка A эталона: лагерь, взгляд через участок на север
			_player.global_position = TerrainMath.ground_pos(0.0, 30.0, 0.3)
			_player.yaw = 0.12
			_player.pitch = -0.03
			if hero != null:
				hero.set_photo_hold(true)
		"refB": # точка B: восток участка, взгляд на запад (дом/олень)
			_player.global_position = TerrainMath.ground_pos(20.0, 2.0, 0.3)
			_player.yaw = PI * 0.5
			_player.pitch = -0.04
			if hero != null:
				hero.set_photo_hold(true)
		"refC": # точка C: южнее дома эталона, взгляд на север
			_player.global_position = TerrainMath.ground_pos(-8.0, 12.0, 0.3)
			_player.yaw = 0.05
			_player.pitch = -0.02
			if hero != null:
				hero.set_photo_hold(true)
		_: # spawn
			_player.global_position = TerrainMath.ground_pos(0.0, 30.0, 0.3)
			_player.yaw = 0.12
			_player.pitch = -0.03
			if hero != null:
				hero.set_photo_hold(true)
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
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty() and img.save_png(path) == OK:
		_hud.toast("Скриншот сохранён")
	else:
		_hud.toast("Не удалось сохранить скриншот")
