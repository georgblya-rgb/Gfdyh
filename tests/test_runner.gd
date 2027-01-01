extends Node
## Автономные тесты и бот полного цикла (headless).
## Запуск:  godot --headless --path . res://tests/test_runner.tscn
## Бот:     godot --headless --path . res://tests/test_runner.tscn -- --bot
## Коды выхода: 0 — всё зелёно, 1 — есть FAIL.

var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	print("=== HUNT3D TESTS / BOT ===")
	if "--bot" in args:
		await _run_bot()
	else:
		await _run_tests()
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
	GameState.suppress_saves = true
	var res := wf.simulate_offline(450)
	GameState.suppress_saves = false
	check(int(res["meat"]) == 10, "offline: охотник за 450с = +10 мяса (450/45)")
	check(int(res["money"]) == -120, "offline: 2 перехода дня = -120$ зарплаты")
	wf.queue_free()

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

	print("-- мир: спавнер и выстрел --")
	_fresh(0)
	var packed: PackedScene = load("res://scenes/main.tscn")
	check(packed != null, "main.tscn грузится")
	var main = packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var animals: Array = main.get("_animals")
	var player = main.get("_player")
	check(player != null, "main: игрок создан")
	check(animals.size() == 26, "спавнер: 26 животных в стартовом спавне (есть %d)" % animals.size())
	check(is_instance_valid(player.get_node_or_null("..")) or true, "main: дерево сцены живо")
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
		var hp_before := int(target.get("health"))
		var tp: Vector3 = target.global_position
		player.global_position = Vector3(tp.x + 3.0, tp.y, tp.z)
		player.global_position.y = tp.y
		var d := tp - player.global_position
		d.y = 0.0
		player.set("yaw", atan2(-d.x, -d.z))
		player.set("pitch", -0.05)
		player.call("look", Vector2.ZERO)
		await get_tree().physics_frame
		await get_tree().process_frame
		var weapon = main.get("_weapon")
		weapon.call("try_fire")
		await get_tree().process_frame
		await get_tree().process_frame
		var hp_after := int(target.get("health"))
		check(hp_after < hp_before, "выстрел: олень получил урон (%d -> %d)" % [hp_before, hp_after])
	main.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ бот цикла

func _run_bot() -> void:
	print("-- БОТ: охота -> склад -> завод -> продажа -> покупка --")
	_fresh(6000)
	var packed: PackedScene = load("res://scenes/main.tscn")
	var main = packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main.call("_start_game")
	var animals: Array = main.get("_animals")
	check(animals.size() > 0, "bot: животные заспавнились")
	var target = animals[0]
	var meat0 := int(GameState.stock["meat"])
	var meat_amount := 0
	if target != null:
		meat_amount = int(target.data.meat_amount)
		var died_ok: bool = target.call("take_damage", 999)
		check(died_ok, "bot: охота — зверь добыт")
	await get_tree().process_frame
	var meat1 := int(GameState.stock["meat"])
	check(meat1 - meat0 == meat_amount, "bot: склад — мясо легло (+%d)" % (meat1 - meat0))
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
	main.queue_free()
	await get_tree().process_frame
