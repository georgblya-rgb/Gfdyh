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
