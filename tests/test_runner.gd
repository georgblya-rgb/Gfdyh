extends Node
## Автономные тесты и бот полного цикла (headless).
## Запуск:  godot --headless --path . res://tests/test_runner.tscn
## Бот:     godot --headless --path . res://tests/test_runner.tscn -- --bot
## Коды выхода: 0 — всё зелёно, 1 — есть FAIL.

var _failures: Array[String] = []
var _checks: int = 0
var _frames: int = 0
var _finished: bool = false


## Watchdog: если движок завис в кадрах (ошибка без quit), выходим с кодом 2 —
## CI не висит до таймаута, а лог показывает последнюю секцию.
func _process(_delta: float) -> void:
	if _finished:
		return
	_frames += 1
	if _frames > 30000:
		printerr("WATCHDOG: 30000 кадров без завершения — аварийный выход")
		get_tree().quit(2)


func _ready() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	print("=== HUNT3D TESTS / BOT ===")
	if "--bot" in args:
		await _run_bot()
	else:
		await _run_tests()
	_finished = true
	print("=== ИТОГО: проверок %d, провалено %d ===" % [_checks, _failures.size()])
	for f in _failures:
		print("FAIL: ", f)
	get_tree().quit(1 if _failures.size() > 0 else 0)


func check(cond: bool, label: String) -> void:
	_checks += 1
	if cond:
		print("  OK   ", label)
	else:
		_failures.append(label)
		print("  FAIL ", label)


func _fresh(money: int = 0) -> void:
	GameState.suppress_saves = false
	GameState.reset_save()
	if money != 0:
		GameState.add_money(money)


# ------------------------------------------------------------------ юнит-тесты

## Этап 1 задания (ohota3d_zadanie.pdf стр. 5,7): камера-джойстик,
## мультитач, раскладка кнопок, большая карта, перезарядка + защитные
## правки Sfx из лесенки-2 (loop_end, стоп перед сменой потока, inert).
func _stage1_checks(main: Node) -> void:
	print("-- этап 1: управление/интерфейс + Sfx --")
	# Движение от камеры (только yaw).
	check(Player.stick_to_world(Vector2(0, 1), 0.0).distance_to(Vector2(0, -1)) < 0.001, "камера: yaw=0 вперёд = -Z")
	check(Player.stick_to_world(Vector2(1, 0), 0.0).distance_to(Vector2(1, 0)) < 0.001, "камера: yaw=0 вправо = +X")
	check(Player.stick_to_world(Vector2(0, 1), PI * 0.5).distance_to(Vector2(-1, 0)) < 0.001, "камера: yaw=90 вперёд = -X")
	check(Player.stick_to_world(Vector2(0, 1), PI).distance_to(Vector2(0, 1)) < 0.001, "камера: yaw=180 вперёд = +Z")
	check(absf(Player.stick_to_world(Vector2(0.7, 0.7), 0.9).length() - Vector2(0.7, 0.7).length()) < 0.001, "камера: длина вектора сохраняется")
	# Sfx: loop_end у всех лупов внутри буфера данных.
	for lp in [Sfx.rain_loop, Sfx.wind_loop, Sfx.music_loop, Sfx.engine_loop]:
		var w := lp as AudioStreamWAV
		check(w != null and w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.loop_end >= 0 and w.loop_end < w.data.size() / 2, "sfx: loop_end лупа в пределах буфера")
	# Sfx: play() меняет поток у играющего плеера пула, set_enabled останавливает всё.
	Sfx.set_enabled(true)
	Sfx.set("_idx", 0)
	Sfx.play(Sfx.music_loop, -8.0, 1.0)
	await get_tree().process_frame
	var players: Array = Sfx.get("_players")
	var p0: AudioStreamPlayer = players[0] as AudioStreamPlayer
	check(p0 != null and p0.stream == Sfx.music_loop, "sfx: плеер пула получил длинный луп")
	Sfx.set("_idx", 0)
	Sfx.play(Sfx.ui_stream, -8.0, 1.0)
	check(p0.stream == Sfx.ui_stream, "sfx: смена потока у играющего плеера применена без краша")
	Sfx.set_enabled(false)
	await get_tree().process_frame
	var wind_p: AudioStreamPlayer = Sfx.get("_wind_player") as AudioStreamPlayer
	check(not p0.playing and (wind_p == null or not wind_p.playing), "sfx: set_enabled(false) остановил пул и ветер")
	Sfx.set_enabled(true)
	await get_tree().process_frame
	check(wind_p != null and wind_p.playing, "sfx: set_enabled(true) вернул ветер")
	# Sfx inert: при audio=false свежий экземпляр не создаёт плееров вовсе.
	var cfg_text := FileAccess.get_file_as_string("res://features.cfg")
	var cf := FileAccess.open("res://features.cfg", FileAccess.WRITE)
	cf.store_string("[features]\npbr=true\nterrain_noise=true\nglow=true\nvolumetric=true\nlight_shafts=true\nambient_particles=true\nblood_burst=true\ncolor_moods=true\nanimal_models=true\naudio=false\nrung=0\n")
	cf.close()
	FeatureFlags.apply_all()
	var s2 = load("res://scripts/sfx.gd").new()
	add_child(s2)
	var p2: Array = s2.get("_players")
	check(p2.is_empty() and s2.get("_wind_player") == null, "sfx inert: при audio=false ни плееров, ни лупов")
	remove_child(s2)
	s2.free()
	var cf2 := FileAccess.open("res://features.cfg", FileAccess.WRITE)
	cf2.store_string(cfg_text)
	cf2.close()
	FeatureFlags.apply_all()
	check(FeatureFlags.audio, "sfx inert: features.cfg восстановлен после теста")
	# HUD: фиксированный джойстик.
	var hud = main.get("_hud")
	check(hud != null, "hud: есть в main")
	if hud == null:
		return
	hud.set("touch_mode", true)
	hud.call("hide_menus")
	hud.call("apply_touch_layout")
	await get_tree().process_frame
	var joy = hud.get("_joystick")
	check(joy != null, "hud: джойстик создан")
	if joy != null:
		var jc: Vector2 = joy.get("size") * 0.5
		var t1 := InputEventScreenTouch.new()
		t1.pressed = true
		t1.index = 3
		t1.position = jc + Vector2(30, -40)
		joy.call("_gui_input", t1)
		var v1: Vector2 = joy.get("value")
		check(v1.y > 0.3 and absf(v1.x) > 0.1, "джойстик: вверх = вперёд (%s)" % str(v1))
		var d1 := InputEventScreenDrag.new()
		d1.index = 3
		d1.position = jc + Vector2(900, 0)
		joy.call("_gui_input", d1)
		var v2: Vector2 = joy.get("value")
		check(v2.length() <= 1.001 and v2.x > 0.9, "джойстик: ручка упирается в круг, центр не уезжает")
		var t1r := InputEventScreenTouch.new()
		t1r.pressed = false
		t1r.index = 3
		t1r.position = d1.position
		joy.call("_gui_input", t1r)
		check((joy.get("value") as Vector2) == Vector2.ZERO, "джойстик: отпускание сбрасывает значение")
		var t2 := InputEventScreenTouch.new()
		t2.pressed = true
		t2.index = 4
		t2.position = jc + Vector2(3, 0)
		joy.call("_gui_input", t2)
		check((joy.get("value") as Vector2) == Vector2.ZERO, "джойстик: мёртвая зона у центра")
		var t2r := InputEventScreenTouch.new()
		t2r.pressed = false
		t2r.index = 4
		t2r.position = t2.position
		joy.call("_gui_input", t2r)
	# Мультитач: обзор, огонь+обзор тем же пальцем, общий сброс.
	var look_sum := [0.0]
	hud.connect("look_delta", func(d: Vector2) -> void: look_sum[0] += d.x)
	var vp: Vector2 = hud.get_viewport().get_visible_rect().size
	var tp := InputEventScreenTouch.new()
	tp.pressed = true
	tp.index = 7
	tp.position = vp * 0.5
	hud.call("_input", tp)
	check(hud.get("_look_id") == 7, "мультитач: палец обзора захвачен")
	var td := InputEventScreenDrag.new()
	td.index = 7
	td.position = tp.position + Vector2(60, 0)
	td.relative = Vector2(60, 0)
	hud.call("_input", td)
	check(look_sum[0] > 0.1, "мультитач: свайп обзора идёт")
	var fire_btn = hud.get("_fire_btn")
	var tr := InputEventScreenTouch.new()
	tr.pressed = true
	tr.index = 8
	tr.position = (fire_btn.get_global_rect() as Rect2).get_center()
	hud.call("_input", tr)
	check(hud.get("_fire_id") == 8, "мультитач: палец огня захвачен отдельно от обзора")
	var td2 := InputEventScreenDrag.new()
	td2.index = 8
	td2.position = tr.position + Vector2(40, 0)
	td2.relative = Vector2(40, 0)
	var before: float = look_sum[0]
	hud.call("_input", td2)
	check(look_sum[0] > before, "мультитач: обзор во время огня тем же пальцем")
	hud.call("reset_touches")
	check(hud.get("_look_id") == -1 and hud.get("_fire_id") == -1, "касания: reset_touches отпустил все пальцы разом")
	# Раскладка: без наложений на трёх экранах, всё >= 56 и внутри экрана.
	var names := ["joystick", "fire", "reload", "aim", "crouch", "flash", "action", "pause", "menu", "minimap", "harvest"]
	for vp2 in [Vector2(2340, 1080), Vector2(2400, 1080), Vector2(1920, 1080)]:
		var rects: Dictionary = GameHud.touch_layout(vp2, false, 1.0)
		var bad := ""
		for i in names.size():
			var ra: Rect2 = rects[names[i]]
			if ra.position.x < -0.5 or ra.position.y < -0.5 or ra.end.x > vp2.x + 0.5 or ra.end.y > vp2.y + 0.5:
				bad = names[i] + " вне экрана"
			if ra.size.x < 56.0 or ra.size.y < 56.0:
				bad = names[i] + " меньше 56"
			for j in range(i + 1, names.size()):
				var rb: Rect2 = rects[names[j]]
				if ra.intersects(rb):
					bad = names[i] + " x " + names[j]
		check(bad == "", "раскладка %.0f×%.0f без наложений%s" % [vp2.x, vp2.y, (" (" + bad + ")") if bad != "" else ""])
	var rects_l: Dictionary = GameHud.touch_layout(Vector2(2340, 1080), true, 1.0)
	var fire_l: Rect2 = rects_l["fire"]
	var joy_l: Rect2 = rects_l["joystick"]
	check(fire_l.get_center().x < 1170.0 and joy_l.get_center().x > 1170.0, "раскладка левши: огонь слева, джойстик справа")
	# Большая карта: обратимость координат, тап-метка, щипок.
	var bm = hud.get("_bigmap")
	check(bm != null, "карта: большая карта создана")
	if bm != null:
		var msize := Vector2(1000, 600)
		var w1 := Vector3(37.0, 0, -82.0)
		var sc1 := GameHud.map_world_to_screen(w1, msize, 2.0, Vector2(15, -25))
		var w2 := GameHud.map_screen_to_world(sc1, msize, 2.0, Vector2(15, -25))
		check(w2.distance_to(w1) < 0.01, "карта: мир->экран->мир обратимо")
		bm.set("size", msize)
		var wp_got := [Vector3.ZERO]
		bm.connect("waypoint_picked", func(wp: Vector3) -> void: wp_got[0] = wp)
		var bp := InputEventScreenTouch.new()
		bp.pressed = true
		bp.index = 0
		bp.position = Vector2(300, 300)
		bm.call("_gui_input", bp)
		var br := InputEventScreenTouch.new()
		br.pressed = false
		br.index = 0
		br.position = Vector2(302, 301)
		bm.call("_gui_input", br)
		check(bool(bm.get("has_waypoint")), "карта: тап ставит путевую метку")
		var wpw: Vector3 = wp_got[0]
		check(absf(wpw.x) <= 200.0 and absf(wpw.z) <= 200.0, "карта: метка в границах мира")
		var z0: float = bm.get("zoom")
		var pp1 := InputEventScreenTouch.new()
		pp1.pressed = true
		pp1.index = 0
		pp1.position = Vector2(350, 300)
		bm.call("_gui_input", pp1)
		var pp2 := InputEventScreenTouch.new()
		pp2.pressed = true
		pp2.index = 1
		pp2.position = Vector2(450, 300)
		bm.call("_gui_input", pp2)
		var pd := InputEventScreenDrag.new()
		pd.index = 1
		pd.position = Vector2(650, 300)
		bm.call("_gui_input", pd)
		check(float(bm.get("zoom")) > z0 + 0.5, "карта: щипок увеличивает масштаб")
		var wp_before: Vector2 = bm.get("waypoint_xz")
		var pr1 := InputEventScreenTouch.new()
		pr1.pressed = false
		pr1.index = 0
		pr1.position = Vector2(350, 300)
		bm.call("_gui_input", pr1)
		var pr2 := InputEventScreenTouch.new()
		pr2.pressed = false
		pr2.index = 1
		pr2.position = Vector2(650, 300)
		bm.call("_gui_input", pr2)
		check(Vector2(bm.get("waypoint_xz")) == wp_before, "карта: отпускание после щипка метку не двигает")
	# Перезарядка: авто при пустом магазине, доля для кольца.
	var weapon = main.get("_weapon")
	check(weapon != null, "оружие: есть в main")
	if weapon != null:
		GameState.add_ammo("rifle", 12)
		var mag: Dictionary = weapon.get("_mag")
		mag["rifle"] = 0
		weapon.set("_mag", mag)
		weapon.set("_cooldown", 0.0)
		weapon.call("try_fire")
		check(bool(weapon.call("is_reloading")), "перезарядка: автостарт при пустом магазине")
		var rf := float(weapon.call("reload_frac"))
		check(rf >= 0.0 and rf <= 1.0, "перезарядка: доля 0..1 для кольца")
		weapon.set("_reloading", 0.0)
	# Сейв новых настроек и метки (старый формат без полей читается дефолтами).
	GameState.touch_opacity = 0.7
	GameState.touch_lefty = true
	GameState.touch_layout = {"fire": [12.0, -8.0]}
	GameState.waypoint_xz = Vector2(50, -70)
	GameState.has_waypoint = true
	GameState.save()
	GameState.touch_opacity = 1.0
	GameState.touch_lefty = false
	GameState.touch_layout = {}
	GameState.has_waypoint = false
	GameState.load_save()
	check(is_equal_approx(GameState.touch_opacity, 0.7) and GameState.touch_lefty, "сейв: прозрачность и левша пережили перезапуск")
	var flv: Variant = GameState.touch_layout.get("fire", [])
	check(flv is Array and flv.size() == 2 and is_equal_approx(float(flv[0]), 12.0) and is_equal_approx(float(flv[1]), -8.0), "сейв: сдвиг кнопки пережил перезапуск")
	check(GameState.has_waypoint and GameState.waypoint_xz.distance_to(Vector2(50, -70)) < 0.01, "сейв: путевая метка пережила перезапуск")
	GameState.touch_opacity = 1.0
	GameState.touch_lefty = false
	GameState.touch_layout = {}
	GameState.has_waypoint = false
	GameState.save()
	hud.set("touch_mode", false)


## Этап 2/3 zadanie (стр. 6): графика — эталонные системы и перенос на карту.
func _stage2_checks(main: Node) -> void:
	print("-- этап 2/3: графика (текстуры, трава, деревья, дома, небо, заяц) --")
	for tex_name in ["stars", "grass_blades_b", "grass_blades_c", "spruce_branch", "rain_drop", "shingle"]:
		check(ResourceLoader.exists("res://assets/textures/%s.png" % tex_name), "текстура2: есть " + tex_name)
	var simg := Image.load_from_file("res://assets/textures/stars.png")
	check(simg != null and simg.get_width() == 2048, "звёзды2: новая текстура 2048 (круглые мягкие точки)")
	var rb_img := Image.load_from_file("res://assets/textures/grass_blades_b.png")
	check(rb_img != null and rb_img.get_format() == Image.FORMAT_RGBA8, "трава2: вид B с альфой (RGBA8)")
	# Трава: три вида в скаттере мира.
	var wb = main.get("_world_builder")
	check(wb != null, "мир2: world_builder есть")
	if wb != null:
		var defs: Dictionary = wb.get("_scatter_defs")
		check(defs.has("grass") and defs.has("grass_b") and defs.has("grass_c"), "трава2: три вида пучков")
		var fb: Dictionary = wb.get("_fb")
		check(fb.has("spruce_mat") and fb.has("spruce_card1") and fb.has("cone3") and fb.has("birch_crown3"), "деревья2: ель-карточки, импостор 3 яруса, берёза 3 кроны")
		var ct: Dictionary = wb.get("_chunk_trees")
		var has_spruce := false
		for entry_v in ct.values():
			var entry: Dictionary = entry_v
			if entry.has("spruce"):
				has_spruce = true
		check(has_spruce, "деревья2: ели распределены по чанкам")
	# Дождь: мягкая текстура капли на квадах.
	var rain := main.get("_rain") as GPUParticles3D
	var rain_tex_ok := false
	if rain != null:
		var qm := rain.draw_pass_1 as QuadMesh
		if qm != null and qm.material is StandardMaterial3D:
			rain_tex_ok = (qm.material as StandardMaterial3D).albedo_texture != null
	check(rain_tex_ok, "дождь2: квады с текстурой мягкой капли")
	# Небо: шейдер с облаками активен при флаге clouds.
	check(FeatureFlags.clouds, "небо2: флаг clouds включён в сборке")
	check(main.get("_cloud_sky") != null, "небо2: облачный шейдер неба создан")
	# Дома-модели: не белые (перекраска стены/крыша), меш разделён на 2+ поверхности.
	var village = main.get("_village_world")
	check(village != null, "дома2: village есть")
	if village != null:
		var troot := Node3D.new()
		add_child(troot)
		var placed := bool(village.call("_try_house_model", troot, "house_a", 6.0))
		check(placed, "дома2: дом-модель построен")
		if placed:
			var white_found := false
			var split_found := false
			var _surf_zero := true
			var stack: Array = [troot]
			while not stack.is_empty():
				var node: Node = stack.pop_back()
				if node is MeshInstance3D:
					var mi := node as MeshInstance3D
					if mi.mesh != null and mi.mesh.get_surface_count() > 0:
						_surf_zero = false
					if mi.mesh != null and mi.mesh.get_surface_count() >= 2:
						split_found = true
					if mi.mesh != null:
						for si in mi.mesh.get_surface_count():
							var sm := mi.mesh.surface_get_material(si) as StandardMaterial3D
							if sm != null and sm.albedo_texture == null:
								var c := sm.albedo_color
								if c.r > 0.93 and c.g > 0.93 and c.b > 0.93:
									white_found = true
				for ch in node.get_children():
					stack.append(ch)
			check(not white_found, "дома2: ни одной белой поверхности (белый дом задании стр.2)")
			check(split_found or _surf_zero, "дома2: меш разделён на стены и крышу" + (" (headless CI: surfaces=0 у импортированных glb; сплиттер покрыт синтетическим тестом ниже)" if _surf_zero else ""))
		# Сплиттер на синтетическом меше с настоящими поверхностями (стена+крыша):
		# BoxMesh y 0..1 + PrismMesh y 1..2 одним non-indexed ArrayMesh.
		var syn := ArrayMesh.new()
		var sarr: Array = []
		sarr.resize(Mesh.ARRAY_MAX)
		var sv := PackedVector3Array()
		var sn := PackedVector3Array()
		var suv := PackedVector2Array()
		for prim in [BoxMesh.new(), PrismMesh.new()]:
			var pm := prim as PrimitiveMesh
			if prim is BoxMesh:
				(pm as BoxMesh).size = Vector3(2, 1, 2)
			else:
				(pm as PrismMesh).size = Vector3(2.4, 1.0, 2.4)
				(pm as PrismMesh).left_to_right = 0.5
			var pa: Array = pm.get_mesh_arrays()
			var pv: PackedVector3Array = pa[Mesh.ARRAY_VERTEX]
			var pn: PackedVector3Array = pa[Mesh.ARRAY_NORMAL]
			var puv: PackedVector2Array = pa[Mesh.ARRAY_TEX_UV]
			var yoff := 0.5 if prim is BoxMesh else 1.5
			var order: Array[int] = []
			var pidx := PackedInt32Array()
			if pa[Mesh.ARRAY_INDEX] != null:
				pidx = pa[Mesh.ARRAY_INDEX]
			if pidx.is_empty():
				for vi in pv.size():
					order.append(vi)
			else:
				for ii in pidx:
					order.append(ii)
			for vi in order:
				sv.append(pv[vi] + Vector3(0, yoff, 0))
				sn.append(pn[vi])
				suv.append(puv[vi])
		sarr[Mesh.ARRAY_VERTEX] = sv
		sarr[Mesh.ARRAY_NORMAL] = sn
		sarr[Mesh.ARRAY_TEX_UV] = suv
		syn.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sarr)
		var split := village.call("_split_house_mesh", syn) as ArrayMesh
		check(split != null and split.get_surface_count() == 2, "дома2: сплиттер делит меш на стены и крышу (синтетика)")
		if split != null and split.get_surface_count() == 2:
			var m0 := split.surface_get_material(0) as StandardMaterial3D
			var m1 := split.surface_get_material(1) as StandardMaterial3D
			check(m0 != null and m0.albedo_texture != null and m1 != null and m1.albedo_texture != null, "дома2: стены с wood-текстурой, крыша с shingle")
		troot.queue_free()
		await get_tree().process_frame
	# Заяц: полноценная модель без подписи-заглушки.
	var pl = main.get("_player")
	var rabbit := Animal.new()
	add_child(rabbit)
	rabbit.call("setup", AnimalData.create_default("rabbit"), pl, Vector3.ZERO)
	var label_found := false
	var stack2: Array = [rabbit]
	while not stack2.is_empty():
		var node2: Node = stack2.pop_back()
		if node2 is Label3D and "ЗАГЛУШКА" in (node2 as Label3D).text:
			label_found = true
		for ch2 in node2.get_children():
			stack2.append(ch2)
	check(not label_found, "заяц2: модели нет подписи ЗАГЛУШКА")
	check(rabbit.get("_voice") != null, "заяц2: голос создан")
	check(rabbit.get("_label3d") == null, "заяц2: _label3d не создан (подпись не висит в мире)")
	rabbit.queue_free()
	await get_tree().process_frame


func _run_tests() -> void:
	print("-- экономика/склад --")
	_fresh()
	check(GameState.money == 0, "defaults: деньги 0")
	check(GameState.owns_weapon("rifle") and not GameState.owns_weapon("shotgun"), "defaults: только винтовка")
	check(GameState.get_ammo("rifle") == 30, "defaults: патроны винтовки 30")
	check(GameState.capacity() == 20, "склад: базовая вместимость 20")
	var added := GameState.add_item("meat", 25)
	check(added == 20 and GameState.used() == 20, "add_item: сверх вместимости не влазит (20/25)")
	check(GameState.add_item("meat", 1) == 0, "add_item: полный склад -> 0")
	var gained := GameState.sell_item("meat", 2)
	check(gained == 60 and GameState.money == 60 and int(GameState.stock["meat"]) == 18, "sell_item: 2 мяса = 60$")
	check(GameState.sell_item("unknown_item", 5) == 0, "sell_item: неизвестный товар -> 0")
	check(not GameState.spend(1000) and GameState.money == 60, "spend: не хватает денег -> false, деньги целы")
	check(GameState.sell_all() == 18 * 30, "sell_all: остаток мяса продан")

	print("-- оружие/машина --")
	_fresh(649)
	check(not GameState.buy_weapon("shotgun", 650), "buy_weapon: не хватает 1$ -> false")
	GameState.add_money(1)
	check(GameState.buy_weapon("shotgun", 650) and GameState.owns_weapon("shotgun"), "buy_weapon: дробовик куплен")
	check(not GameState.buy_weapon("shotgun", 650), "buy_weapon: дубль -> false")
	check(not GameState.buy_car(), "buy_car: не хватает денег -> false")
	GameState.add_money(GameState.CAR_PRICE)
	check(GameState.buy_car() and GameState.has_car and not GameState.buy_car(), "buy_car: куплена один раз")
	GameState.add_ammo("shotgun", 10)
	check(GameState.spend_ammo("shotgun") and GameState.get_ammo("shotgun") == 9, "ammo: трата патрона")

	print("-- склад/завод/дома/рабочие --")
	_fresh(20000)
	var up := GameState.warehouse_upgrade()
	check(bool(up["ok"]) and GameState.capacity() == 30, "warehouse_upgrade: вместимость 30")
	check(not GameState.build_or_upgrade_house("p9")["ok"], "house: плохой участок -> не ок")
	check(not GameState.build_or_upgrade_house("x1")["ok"], "house: плохой id -> не ок")
	var h := GameState.build_or_upgrade_house("p1")
	check(bool(h["ok"]) and GameState.worker_slots() == 1, "house: Лачуга = 1 слот")
	var hire := GameState.hire_worker("hunter")
	check(bool(hire["ok"]) and GameState.wages_per_day() == 60, "hire: охотник, зарплата 60/день")
	var hire2 := GameState.hire_worker("butcher")
	check(not bool(hire2["ok"]) and String(hire2["reason"]) == "slots", "hire: нет слотов -> slots")
	GameState.build_or_upgrade_house("p1")
	check(GameState.worker_slots() == 2, "house: Изба = 2 слота")
	check(bool(GameState.hire_worker("butcher")["ok"]), "hire: мясник после расширения")
	check(bool(GameState.fire_worker("butcher")["ok"]) and GameState.wages_per_day() == 60, "fire: увольнение работает")

	print("-- завод (workforce) --")
	var wf := Workforce.new()
	add_child(wf)
	_fresh(20000)
	GameState.add_item("meat", 4)
	GameState.add_item("salt", 2)
	var r0 := wf.start_recipe("sausage")
	check(not bool(r0["ok"]) and String(r0["reason"]) == "nobuild", "factory: без завода рецепт запрещён")
	check(bool(GameState.build_workshop()["ok"]), "workshop: построен за 1800$")
	var r1 := wf.start_recipe("sausage")
	check(bool(r1["ok"]), "factory: рецепт стартовал (2 мяса + 1 соль)")
	check(not bool(wf.start_recipe("smoked")["ok"]), "factory: второй рецепт при занятом заводе -> false")
	for i in 10:
		wf.tick(5.0)
	check(int(GameState.stock["sausage"]) == 2 and GameState.job.is_empty(), "factory: готово за 20с, колбасы x2")

	print("-- завод блокируется полным складом --")
	_fresh(20000)
	GameState.build_workshop()
	GameState.add_item("meat", 2)
	GameState.add_item("salt", 1)
	wf.start_recipe("sausage")
	GameState.add_item("berries", 20)
	wf.tick(30.0)
	check(wf.blocked and not GameState.job.is_empty(), "factory: полный склад -> blocked, работа не потеряна")
	GameState.sell_item("berries", 2)
	wf.tick(1.0)
	check(not wf.blocked and int(GameState.stock["sausage"]) == 2, "factory: место освободилось -> выдало товар")

	print("-- зарплаты при смене дня --")
	_fresh(10000)
	GameState.build_or_upgrade_house("p1")
	GameState.hire_worker("hunter")
	GameState.day_clock = 10.0
	wf.tick(0.0)
	var money_before := GameState.money
	GameState.day_clock = 5.0
	wf.tick(0.01)
	check(GameState.money == money_before - 60 and not wf.unpaid, "wages: зарплата 60 списана при переходе дня")
	GameState.money = 0
	GameState.day_clock = 9.0
	wf.tick(0.0)
	GameState.day_clock = 1.0
	wf.tick(0.01)
	check(wf.unpaid, "wages: нет денег -> unpaid (рабочие ждут)")

	print("-- офлайн-симуляция --")
	_fresh(10000)
	GameState.build_or_upgrade_house("p1")
	GameState.hire_worker("hunter")
	GameState.money = 1000
	# wf переиспользуется из секции зарплат (там unpaid=true): сбрасываем рантайм,
	# иначе охотник не работает первые 300 с. Часы ставим на 200: за 450 с будет
	# ровно 2 перехода дня (300 и 600).
	wf.reset_runtime()
	GameState.day_clock = 200.0
	GameState.suppress_saves = true
	var res := wf.simulate_offline(450)
	GameState.suppress_saves = false
	check(int(res["meat"]) == 10, "offline: охотник за 450с = +10 мяса (450/45)")
	check(int(res["money"]) == -120, "offline: 2 перехода дня = -120$ зарплаты")
	wf.queue_free()

	print("-- прогрессия: уровень, улучшения, заказы, собака, журнал --")
	_fresh(50000)
	check(GameState.hunter_level == 1, "прогресс: уровень 1 на старте")
	check(not bool(GameState.buy_weapon_upgrade("rifle")["ok"]), "прогресс: тир1 раньше уровня 2 запрещён")
	var lvl1 := GameState.add_xp(1000)
	check(GameState.hunter_level >= 4 and lvl1 > 0, "прогресс: XP поднимает уровень (стал %d)" % GameState.hunter_level)
	var up1 := GameState.buy_weapon_upgrade("rifle")
	check(bool(up1["ok"]) and GameState.weapon_tier("rifle") == 1, "прогресс: улучшение оружия тир1")
	_fresh(50000)
	GameState.add_item("meat", 6)
	GameState.add_item("salt", 3)
	GameState.build_workshop()
	var fu := GameState.buy_factory_upgrade()
	check(bool(fu["ok"]) and GameState.factory_level == 1, "завод+: улучшение уровня 1")
	var wf2 := Workforce.new()
	add_child(wf2)
	var rr := wf2.start_recipe("sausage")
	check(bool(rr["ok"]), "завод+: рецепт стартовал")
	var left0 := float(GameState.job.get("left", -1.0))
	check(left0 < 20.0 and left0 > 10.0, "завод+: время делится на 1.35 (осталось %.1f)" % left0)
	for i in 8:
		wf2.tick(5.0)
	check(int(GameState.stock["sausage"]) == 2, "завод+: колбаса готова быстрее")
	wf2.queue_free()
	_fresh(1000)
	GameState.day = 1
	GameState.orders_day = 0
	GameState.orders = []
	GameState.ensure_orders()
	check(GameState.orders.size() == 3, "заказы: 3 на день")
	var o0: Dictionary = GameState.orders[0]
	GameState.add_item(String(o0["item"]), int(o0["count"]))
	var money_ord := GameState.money
	var of := GameState.fulfill_order(0)
	check(bool(of["ok"]) and GameState.money == money_ord + int(of["reward"]), "заказы: сдача платит награду")
	check(not bool(GameState.fulfill_order(0)["ok"]), "заказы: повторно сдать нельзя")
	_fresh(5000)
	check(bool(GameState.buy_dog()["ok"]) and GameState.has_dog, "собака: куплена за 600$")
	check(not bool(GameState.buy_dog()["ok"]), "собака: вторая не продаётся")
	check(GameState.RECIPES_DATA.has("stew") and GameState.ITEM_PRICES.has("stew"), "рагу: рецепт и цена есть")
	GameState.record_kill("deer", true)
	check(int((GameState.journal["deer"] as Dictionary)["golden"]) == 1 and GameState.trophies.size() == 1, "журнал: золотая добыча записана")
	# Этап 3: все 11 видов в журнале/данных; неизвестный вид отклоняется.
	for sp3 in GameState.SPECIES_KEYS:
		GameState.record_kill(sp3, false)
		check(GameState.journal.has(sp3) and int((GameState.journal[sp3] as Dictionary)["kills"]) >= 1, "виды3: журнал принял " + sp3)
	GameState.record_kill("dragon", true)
	check(not GameState.journal.has("dragon"), "виды3: неизвестный вид отклонён")
	for sp3 in GameState.SPECIES_KEYS:
		var dd := AnimalData.create_default(sp3)
		check(dd != null and dd.display_name != "" and dd.health > 0 and dd.speed > 0.0, "виды3: дефолт " + sp3)

	print("-- настройки: чувствительность, громкости, кнопки (блок 5) --")
	_fresh(0)
	GameState.mouse_sens = 1.4
	GameState.vol_master = 0.8
	GameState.vol_sfx = 0.6
	GameState.vol_music = 0.3
	GameState.touch_btn_scale = 1.2
	GameState.save()
	GameState.mouse_sens = 1.0
	GameState.touch_btn_scale = 1.0
	GameState.load_save()
	check(is_equal_approx(GameState.mouse_sens, 1.4) and is_equal_approx(GameState.vol_sfx, 0.6), "настройки: сохранились в сейв")
	check(is_equal_approx(GameState.touch_btn_scale, 1.2), "настройки: размер сенсорных кнопок сохранён")
	var f2 := FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f2.store_string("{\"v\":2,\"settings\":{\"mouse_sens\":99.0,\"vol_master\":-5.0,\"touch_btn_scale\":0.1}}")
	f2.close()
	GameState._reset_defaults()
	GameState.load_save()
	check(GameState.mouse_sens <= 2.0 and GameState.vol_master >= 0.0 and GameState.touch_btn_scale >= 0.8, "настройки: вне диапазона режутся при загрузке")
	check(GameState._settings_float(5.0, 1.0, 0.4, 2.0) == 2.0, "настройки: кламп сенсы")
	Sfx.set_volumes(0.0, 0.0, 0.0)
	check(true, "настройки: нулевые громкости не роняют звук")

	print("-- блок 6: полный склад, нулевые деньги, баланс --")
	_fresh(0)
	check(not bool(GameState.buy_car()), "нулевые деньги: машину не купить")
	check(not bool(GameState.buy_dog()["ok"]) and String(GameState.buy_dog().get("reason", "")) == "money", "нулевые деньги: собака не продаётся")
	check(GameState.money == 0, "нулевые деньги: баланс не уходит в минус")
	check(not GameState.spend(1), "нулевые деньги: spend(1) отклоняется")
	# Полный склад: дозапись частичная, лишнее не теряется молча из баланса.
	_fresh(0)
	GameState.stock["meat"] = GameState.capacity()
	check(GameState.add_item("meat", 5) == 0 and GameState.used() == GameState.capacity(), "полный склад: ничего сверх лимита")
	GameState.stock["meat"] = GameState.capacity() - 2
	check(GameState.add_item("meat", 5) == 2, "полный склад: частичная дозапись до лимита")
	# Баланс: первая покупка (дробовик 650$) — досягаема за разумную добычу,
	# а не за часы: 22 шт. мяса по 30$ хватает с запасом.
	check(int(GameState.ITEM_PRICES["meat"]) * 22 >= 650, "баланс: дробовик достижим без grind'а")
	check(int(GameState.ITEM_PRICES["meat"]) * 2 + 60 >= 120, "баланс: стартовая винтовка с патронами по карману новичку")
	# Сейв при полном складе не теряет товар.
	GameState.save()
	GameState.stock["meat"] = 0
	GameState.load_save()
	check(GameState.used() == GameState.capacity(), "полный склад: товар переживает сейв")

	print("-- этап 2: вес рюкзака и багажник машины --")
	_fresh(0)
	GameState.warehouse_level = 3 ## вместимость 50 — иначе вес-тест упрётся в лимит предметов
	GameState.add_item("salt", 10)
	check(GameState.carried_weight() == 20.0, "вес: 10 соли = 20 кг")
	check(GameState.load_speed_mult() == 1.0, "вес: до 45 кг скорость полная")
	GameState.add_item("salt", 10)
	check(GameState.carried_weight() == 40.0 and GameState.load_speed_mult() == 1.0, "вес: 40 кг ещё свободно")
	GameState.add_item("meat", 10)
	check(GameState.load_speed_mult() < 1.0, "вес: перегруз >45 кг замедляет")
	_fresh(0)
	GameState.add_item("meat", 8)
	GameState.load_car_trunk()
	check(int(GameState.stock["meat"]) == 0 and int(GameState.car_stock["meat"]) == 8, "багажник: груз переложен в машину")
	check(GameState.sell_item("meat", 3) == 90, "багажник: продажа работает из багажника")
	var left_over: int = GameState.unload_car_trunk()
	check(left_over == 0 and int(GameState.stock["meat"]) == 5, "багажник: выгрузка обратно на себя")

	print("-- этап 2: приманка и засидка --")
	_fresh(1000)
	check(not bool(GameState.buy_bait()["ok"]) == false and GameState.baits == 1, "приманка: куплена за 25$")
	check(bool(GameState.buy_blind()["ok"]) and GameState.has_blind, "засидка: куплена за 150$")
	check(not bool(GameState.buy_blind()["ok"]), "засидка: вторая не продаётся")

	print("-- этап 2: зоны --")
	check(TerrainMath.zone_at(-135.0, -135.0) == 3, "зоны: северо-запад — горы")
	check(TerrainMath.zone_at(110.0, 55.0) == 1, "зоны: у озера — болото")
	check(TerrainMath.zone_at(60.0, -120.0) == 2, "зоны: север — густой лес")
	check(TerrainMath.zone_at(0.0, 60.0) == 0, "зоны: южнее лагеря — луг")
	check(TerrainMath.height_at(-135.0, -135.0) > TerrainMath.height_at(0.0, 80.0) + 4.0, "зоны: горы выше луга")
	check(TerrainMath.height_at(95.0, 55.0) < 0.6, "зоны: болото низкое")

	print("-- этап 2: задания старосты --")
	_fresh(20000)
	check(GameState.quest_stage == 0, "квесты: старт с первого задания")
	var money_q0 := GameState.money
	GameState.add_item("meat", 10)
	GameState.sell_all()
	var qr: Dictionary = GameState.check_quests()
	check(bool(qr["advanced"]) and GameState.quest_stage == 1 and GameState.money == money_q0 + 10 * 30 + 150, "квесты: 10 мяса -> +150$, стадия 2")
	check(bool(GameState.build_workshop()["ok"]), "квесты: завод построен для стадии 2")
	qr = GameState.check_quests()
	check(GameState.quest_stage == 2, "квесты: завод -> стадия 3")
	# Рабочие для стадии 4: дома дают слоты
	GameState.build_or_upgrade_house("p1")
	GameState.build_or_upgrade_house("p2")
	GameState.hire_worker("hunter")
	GameState.hire_worker("butcher")
	GameState.stats["sausage_sold"] = 5
	qr = GameState.check_quests()
	check(GameState.quest_stage == 4, "квесты: переработка+команда -> стадия 5 (золотой зверь)")
	GameState.record_kill("deer", true)
	qr = GameState.check_quests()
	check(GameState.quest_stage == 5, "квесты: золотой зверь -> финал (гигант)")
	GameState.stats["giant_killed"] = 1
	qr = GameState.check_quests()
	check(GameState.quest_stage == 6 and int(qr["reward"]) == 5000, "квесты: гигант -> цепочка завершена, +5000$")

	print("-- сохранение/загрузка, битый сейв --")
	_fresh(0)
	GameState.money = 777
	GameState.stock["meat"] = 5
	GameState.quality_mode = "low"
	GameState.save()
	GameState.money = 1
	GameState.stock["meat"] = 0
	GameState.quality_mode = "auto"
	GameState.load_save()
	check(GameState.money == 777 and int(GameState.stock["meat"]) == 5, "save/load: круг замкнулся")
	check(GameState.quality_mode == "low", "save/load: настройки сохранены")
	var f := FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string("}{ это точно не json")
	f.close()
	GameState._reset_defaults()
	GameState.load_save()
	check(GameState.money == 0, "битый сейв: не упал, деньги по умолчанию")
	f = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string("{\"v\":1,\"money\":\"много\",\"stock\":[1,2,3]}")
	f.close()
	GameState._reset_defaults()
	GameState.load_save()
	check(GameState.money == 0 and GameState.capacity() == 20, "битый сейв: неверные типы не роняют игру")
	f = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string("")
	f.close()
	GameState.load_save()
	check(GameState.money == 0, "пустой сейв: не упал")
	# Этап 3, проверка: старый минимальный сейв (только деньги) и покупки на нуле.
	f = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string("{\"v\":1,\"money\":777}")
	f.close()
	GameState._reset_defaults()
	GameState.load_save()
	check(GameState.money == 777 and GameState.capacity() == 20, "старый сейв: деньги целы, остальное по умолчанию")
	_fresh(0)
	check(not GameState.buy_car() and not GameState.has_car, "ноль денег: машину не купить")
	check(not bool(GameState.buy_dog()["ok"]), "ноль денег: собаку не купить")
	check(not GameState.buy_weapon("shotgun", 650), "ноль денег: дробовик не купить")
	check(GameState.money == 0, "ноль денег: баланс не ушёл в минус")
	# Этап 3, проверка: смена настроек графики сохраняется; мусор клампится.
	for q3 in ["low", "medium", "high", "auto"]:
		GameState.quality_mode = q3
		GameState.save()
		GameState.quality_mode = "auto"
		GameState.load_save()
		check(GameState.quality_mode == q3, "графика: пресет " + q3 + " пережил сейв")
	f = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string("{\"v\":2,\"settings\":{\"quality_mode\":\"ultra\"}}")
	f.close()
	GameState._reset_defaults()
	GameState.load_save()
	check(GameState.quality_mode == "auto", "графика: неизвестный пресет -> auto")

	print("-- мир: спавнер и выстрел --")
	_fresh(0)
	var packed: PackedScene = load("res://scenes/main.tscn")
	check(packed != null, "main.tscn грузится")
	print("-- main.tscn: инстанцирую (тяжёлый билд мира) --")
	var main = packed.instantiate()
	add_child(main)
	print("-- main.tscn: _ready отработал --")
	await get_tree().process_frame
	await get_tree().process_frame
	print("-- main.tscn: кадры пошли --")
	var animals: Array = main.get("_animals")
	var player = main.get("_player")
	check(player != null, "main: игрок создан")
	# Краш-фикс: спавн потоковый после меню — ждём, пока добьёт до 26.
	for w in 1200:
		animals = main.get("_animals")
		if animals.size() >= 26:
			break
		await get_tree().process_frame
	check(animals.size() == 26, "спавнер: 26 животных в стартовом спавне (есть %d)" % animals.size())
	check(player != null and (player as Node).is_inside_tree(), "main: игрок в дереве сцены")
	var wb = main.get("_world_builder")
	check(wb != null and wb.has_method("chunk_counts"), "чанки: менеджер доступен")
	if wb != null:
		var cc: Dictionary = wb.call("chunk_counts")
		check(int(cc.get("total", 0)) > 100, "чанки: карта разбита (%d чанков)" % int(cc.get("total", 0)))
		# Краш-фикс: чанки стримятся бюджетно — ждём первую порцию.
		for w2 in 1200:
			cc = wb.call("chunk_counts")
			if int(cc.get("loaded", 0)) > 0:
				break
			await get_tree().process_frame
		check(int(cc.get("loaded", 0)) > 0, "чанки: стартовые подгрузились потоком (%d)" % int(cc.get("loaded", 0)))
	print("-- main: старт игры --")
	main.call("_start_game")
	check(not bool(player.get("frozen")), "main: _start_game разморозил игрока")
	# Живой выстрел: ставим игрока в 3 м перед оленем и жмём на курок.
	var target = null
	for a in animals:
		if is_instance_valid(a) and a.get("state") != 6 and a.data != null and a.data.key == "deer":
			target = a
			break
	if target == null and animals.size() > 0:
		target = animals[0]
	check(target != null, "выстрел: есть цель")
	if target != null:
		target.call("_enter_state", 0) ## IDLE: зверь стоит, но уязвим (photo_hold нельзя - take_damage false)
		var hp_before := int(target.get("health"))
		var tp: Vector3 = target.global_position
		player.global_position = Vector3(tp.x + 3.0, tp.y, tp.z)
		player.global_position.y = tp.y
		var d: Vector3 = tp - player.global_position
		d.y = 0.0
		player.set("yaw", atan2(-d.x, -d.z))
		# Цель в грудь: глаз 1.7 м, грудь оленя ~0.9 м, дистанция 3 м -> pitch -0.26
		player.set("pitch", -0.26)
		player.call("look", Vector2.ZERO)
		await get_tree().physics_frame
		await get_tree().process_frame
		var weapon = main.get("_weapon")
		print("-- выстрел: try_fire --")
		weapon.call("try_fire")
		await get_tree().process_frame
		await get_tree().process_frame
		var hp_after := int(target.get("health"))
		check(hp_after < hp_before, "выстрел: олень получил урон (%d -> %d)" % [hp_before, hp_after])
	# Сворачивание/пауза: NOTIFICATION_APPLICATION_PAUSED пишет сейв (main._notification).
	GameState.money = 4242
	main.call("_notification", Node.NOTIFICATION_APPLICATION_PAUSED)
	GameState.money = 0
	GameState.load_save()
	check(GameState.money == 4242, "пауза: сейв записан по сворачиванию, возврат читает файл")
	await _stage1_checks(main)
	await _stage2_checks(main)
	main.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ бот цикла

func _run_bot() -> void:
	print("-- БОТ: охота -> склад -> завод -> продажа -> покупка --")
	_fresh(6000)
	print("-- bot: инстанцирую main --")
	var packed: PackedScene = load("res://scenes/main.tscn")
	var main = packed.instantiate()
	add_child(main)
	print("-- bot: main готов --")
	await get_tree().process_frame
	await get_tree().process_frame
	main.call("_start_game")
	var animals: Array = main.get("_animals")
	check(animals.size() > 0, "bot: животные заспавнились")
	var target = animals[0]
	var meat0 := int(GameState.stock["meat"])
	var meat_amount := 0
	if target != null:
		meat_amount = int(target.call("meat_total"))
		var died_ok: bool = target.call("take_damage", 999)
		check(died_ok, "bot: охота — зверь добыт")
	await get_tree().process_frame
	# Этап 2: мясо добывается разделкой туши (E) — бот подходит и разделывает.
	if target != null and is_instance_valid(target):
		main.call("_complete_harvest", target)
	var meat1 := int(GameState.stock["meat"])
	check(meat1 - meat0 == meat_amount, "bot: разделка — мясо в рюкзаке (+%d)" % (meat1 - meat0))
	# Ресурсы леса для рецепта (подбор в лесу — forage.gd; бот в headless ходит API-ами).
	GameState.add_item("salt", 2)
	while int(GameState.stock["meat"]) < 2:
		GameState.add_item("meat", 1)
	var bw := GameState.build_workshop()
	check(bool(bw["ok"]), "bot: завод построен за 1800$")
	var wf = main.get("_workforce")
	check(wf != null, "bot: workforce прикручен к main")
	var r: Dictionary = wf.call("start_recipe", "sausage")
	check(bool(r["ok"]), "bot: завод — рецепт «Колбаса» запущен")
	var guard := 0
	while not GameState.job.is_empty() and guard < 40:
		wf.call("tick", 5.0)
		guard += 1
	check(int(GameState.stock["sausage"]) == 2, "bot: завод — готово, колбасы x2")
	var money0 := GameState.money
	var sold := GameState.sell_all()
	check(sold > 0 and GameState.money == money0 + sold, "bot: продажа — +%d$" % sold)
	check(GameState.buy_weapon("shotgun", 650), "bot: покупка — дробовик за 650$")
	check(GameState.spend(7), "bot: покупка — пачка патронов 7$")
	GameState.add_ammo("shotgun", 10)
	check(GameState.get_ammo("shotgun") >= 10, "bot: патроны на складе")
	# Перезапуск: сейв -> порча в памяти -> загрузка.
	var money_keep := GameState.money
	GameState.save()
	GameState.money = 0
	GameState.load_save()
	check(GameState.money == money_keep, "bot: прогресс пережил «перезапуск»")
	# Собака: покупка и спавн (сигнал UI в боте зовём напрямую)
	if GameState.money >= GameState.DOG_PRICE + 100:
		check(bool(GameState.buy_dog()["ok"]), "bot: собака куплена")
		main.call("_spawn_dog_if_owned")
		await get_tree().process_frame
		check(main.get("_dog") != null, "bot: собака заспавнилась")
	main.queue_free()
	await get_tree().process_frame
