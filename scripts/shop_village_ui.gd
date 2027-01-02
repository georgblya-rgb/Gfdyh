class_name ShopVillageUI
extends CanvasLayer
## Панели «Магазин» (B) и «Деревня» (V): продажа со склада, оружие и
## патроны (цены — за пачку), внедорожник; склад, завод с тремя рецептами,
## дома на 6 участках и найм рабочих. Вся экономика — в GameState,
## запуск рецептов — в Workforce (ставит main в поле workforce).

signal closed
signal action_performed(text: String)
signal weapon_equip_requested(key: String)
signal car_purchase_requested
signal dog_purchase_requested
signal reset_requested

const RES_FONT := "res://assets/fonts/Montserrat-Regular.ttf"
const RES_FONT_BOLD := "res://assets/fonts/Montserrat-Bold.ttf"
const COL_PANEL := Color(0.070, 0.102, 0.086, 0.96)
const COL_ACCENT := Color(0.545, 0.831, 0.314)
const COL_ACCENT2 := Color(0.878, 0.643, 0.294)
const COL_DANGER := Color(0.878, 0.337, 0.247)
const COL_TEXT := Color(0.914, 0.945, 0.902)
const COL_MUTED := Color(0.624, 0.690, 0.639)

## Выставляет main: нужен для запуска рецептов завода.
var workforce: Workforce
## Состояния из workforce для подписей в UI (ставит main по сигналам).
var external_unpaid: bool = false
var external_blocked: bool = false

var _font: Font
var _font_bold: Font
var _shop_root: Control
var _village_root: Control
var _shop_money: Label
var _village_money: Label
var _shop_body: VBoxContainer
var _village_body: VBoxContainer
var _job_bar: ProgressBar
var _job_label: Label
var _blocked_label: Label
var _tick_t: float = 0.0


func _ready() -> void:
	_load_fonts()
	_shop_root = _make_panel("Магазин", "Закрыть (B)", true)
	_village_root = _make_panel("Деревня", "Закрыть (V)", false)
	_shop_root.visible = false
	_village_root.visible = false


func _process(delta: float) -> void:
	if not _village_root.visible:
		return
	_tick_t += delta
	if _tick_t < 0.25:
		return
	_tick_t = 0.0
	_village_money.text = "%d $" % GameState.money
	_update_job_widgets()


# ------------------------------------------------------------------ публичное

func is_open() -> bool:
	return _shop_root.visible or _village_root.visible


func open_shop() -> void:
	_village_root.visible = false
	_shop_root.visible = true
	render_shop()


func open_village() -> void:
	_shop_root.visible = false
	_village_root.visible = true
	render_village()


func close_all() -> void:
	var was_open := is_open()
	_shop_root.visible = false
	_village_root.visible = false
	if was_open:
		closed.emit()


func _close_pressed() -> void:
	Sfx.play_ui()
	close_all()


# ------------------------------------------------------------------ магазин

func render_shop() -> void:
	_clear(_shop_body)
	_shop_money.text = "%d $" % GameState.money
	_shop_body.add_child(_section("Продажа со склада"))
	var sellable: Array[String] = []
	for k in GameState.ITEM_KEYS:
		if int(GameState.stock.get(k, 0)) > 0:
			sellable.append(k)
	if sellable.is_empty():
		_shop_body.add_child(_muted_label("На складе пусто. Охотьтесь, собирайте лес и готовьте на заводе."))
	else:
		for k in sellable:
			var count := int(GameState.stock[k])
			var price := int(GameState.ITEM_PRICES[k])
			var card := _card_row(
				String(GameState.ITEM_NAMES[k]),
				"%d шт. × %d$ = %d$" % [count, price, count * price]
			)
			var b := _button("Продать (+%d$)" % (count * price), true)
			b.custom_minimum_size = Vector2(210, 52)
			b.pressed.connect(_sell_one.bind(k))
			card["hbox"].add_child(b)
			_shop_body.add_child(card["card"])
		var all_btn := _button("Продать всё", true)
		all_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		all_btn.pressed.connect(_sell_all)
		_shop_body.add_child(all_btn)

	_shop_body.add_child(_section("Оружие"))
	for key in GameState.WEAPON_KEYS:
		var data := _load_weapon_data(key)
		var desc := "Урон %d" % data.damage
		if data.pellets > 1:
			desc += " ×%d" % data.pellets
		desc += " • дальность %d м" % int(data.range_m)
		var card := _card_row(data.display_name, desc)
		var b := _button("")
		b.custom_minimum_size = Vector2(200, 52)
		if GameState.owns_weapon(key):
			if GameState.current_weapon == key:
				b.text = "В руках"
				b.disabled = true
			else:
				b.text = "Взять"
				b.pressed.connect(_equip.bind(key))
		else:
			b.text = "Купить %d$" % data.price
			b.disabled = GameState.money < data.price
			b.pressed.connect(_buy_weapon.bind(key, data.price, data.display_name))
		card["hbox"].add_child(b)
		_shop_body.add_child(card["card"])

	_shop_body.add_child(_section("Патроны"))
	for key in GameState.WEAPON_KEYS:
		if not GameState.owns_weapon(key):
			continue
		var data := _load_weapon_data(key)
		var card := _card_row(data.display_name, "Патроны: %d шт." % GameState.get_ammo(key))
		var b := _button("+%d патронов (%d$)" % [data.ammo_pack, data.ammo_price])
		b.custom_minimum_size = Vector2(230, 52)
		b.disabled = GameState.money < data.ammo_price
		b.pressed.connect(_buy_ammo.bind(key, data.ammo_price, data.ammo_pack))
		card["hbox"].add_child(b)
		_shop_body.add_child(card["card"])

	_shop_body.add_child(_section("Транспорт"))
	var car_card := _card_row("Внедорожник", "2400$ • быстрое перемещение по лесу (F рядом с машиной)")
	var car_btn := _button("")
	car_btn.custom_minimum_size = Vector2(200, 52)
	if GameState.has_car:
		car_btn.text = "Куплено"
		car_btn.disabled = true
	else:
		car_btn.text = "Купить %d$" % GameState.CAR_PRICE
		car_btn.disabled = GameState.money < GameState.CAR_PRICE
		car_btn.pressed.connect(_buy_car)
	car_card["hbox"].add_child(car_btn)
	_shop_body.add_child(car_card["card"])

	_shop_body.add_child(_section("Помощник"))
	var dog_card := _card_row("Собака-ищейка", "Находит раненую добычу в лесу и бежит к ней")
	var dog_btn := _button("")
	dog_btn.custom_minimum_size = Vector2(200, 52)
	if GameState.has_dog:
		dog_btn.text = "Ваш помощник"
		dog_btn.disabled = true
	else:
		dog_btn.text = "Купить %d$" % GameState.DOG_PRICE
		dog_btn.disabled = GameState.money < GameState.DOG_PRICE
		dog_btn.pressed.connect(_buy_dog)
	dog_card["hbox"].add_child(dog_btn)
	_shop_body.add_child(dog_card["card"])

	_shop_body.add_child(_section("На запах и тихо"))
	var bait_card := _card_row("Приманка", "Ставится в лесу (X): звери подходят на запах. У вас: %d шт." % GameState.baits)
	var bait_btn := _button("")
	bait_btn.custom_minimum_size = Vector2(200, 52)
	bait_btn.text = "Купить %d$" % GameState.BAIT_PRICE
	bait_btn.disabled = GameState.money < GameState.BAIT_PRICE
	bait_btn.pressed.connect(_buy_bait)
	bait_card["hbox"].add_child(bait_btn)
	_shop_body.add_child(bait_card["card"])
	var blind_card := _card_row("Засидка", "Складная ширма (Z): в приседе за ней звери вас почти не видят")
	var blind_btn := _button("")
	blind_btn.custom_minimum_size = Vector2(200, 52)
	if GameState.has_blind:
		blind_btn.text = "Куплена"
		blind_btn.disabled = true
	else:
		blind_btn.text = "Купить %d$" % GameState.BLIND_PRICE
		blind_btn.disabled = GameState.money < GameState.BLIND_PRICE
		blind_btn.pressed.connect(_buy_blind)
	blind_card["hbox"].add_child(blind_btn)
	_shop_body.add_child(blind_card["card"])

	# Улучшения оружия по уровню охотника (блок 4)
	_shop_body.add_child(_section("Улучшения оружия · уровень охотника %d" % GameState.hunter_level))
	for key in GameState.WEAPON_KEYS:
		if not GameState.owns_weapon(key):
			continue
		var tier := GameState.weapon_tier(key)
		var wdata := _load_weapon_data(key)
		var tname := "без улучшений"
		if tier == 1:
			tname = "улучшение I"
		elif tier >= 2:
			tname = "улучшение II (макс)"
		var bonus := tier * (2 if key == "sniper" else 1)
		var ucard := _card_row(wdata.display_name, "%s • урон +%d, разброс меньше, перезарядка быстрее" % [tname, bonus])
		var ub := _button("")
		ub.custom_minimum_size = Vector2(230, 52)
		if tier >= 2:
			ub.text = "Максимум"
			ub.disabled = true
		else:
			var need_lvl: int = GameState.WEAPON_UPGRADE_LEVELS[tier]
			var cost: int = GameState.WEAPON_UPGRADE_COSTS[tier]
			if GameState.hunter_level < need_lvl:
				ub.text = "Нужен уровень %d" % need_lvl
				ub.disabled = true
			else:
				ub.text = "Улучшить %d$" % cost
				ub.disabled = GameState.money < cost
				ub.pressed.connect(_buy_upgrade.bind(key))
		ucard["hbox"].add_child(ub)
		_shop_body.add_child(ucard["card"])


func _sell_one(key: String) -> void:
	var gained := GameState.sell_item(key, int(GameState.stock.get(key, 0)))
	if gained > 0:
		Sfx.play_sell()
		action_performed.emit("%s: +%d$" % [String(GameState.ITEM_NAMES[key]), gained])
	render_shop()


func _sell_all() -> void:
	var gained := GameState.sell_all()
	if gained > 0:
		Sfx.play_sell()
		action_performed.emit("Продано на %d$" % gained)
	render_shop()


func _equip(key: String) -> void:
	Sfx.play_ui()
	weapon_equip_requested.emit(key)
	render_shop()


func _buy_weapon(key: String, price: int, display_name: String) -> void:
	if GameState.buy_weapon(key, price):
		Sfx.play_buy()
		action_performed.emit("Куплено: " + display_name)
		weapon_equip_requested.emit(key)
	render_shop()


func _buy_ammo(key: String, price: int, pack: int) -> void:
	if GameState.spend(price):
		GameState.add_ammo(key, pack)
		Sfx.play_buy()
		action_performed.emit("+%d патронов" % pack)
	render_shop()


func _buy_car() -> void:
	if GameState.buy_car():
		Sfx.play_buy()
		car_purchase_requested.emit()
		action_performed.emit("Куплен внедорожник! Подойдите и нажмите F")
	render_shop()


# ------------------------------------------------------------------ деревня

func render_village() -> void:
	_clear(_village_body)
	_job_bar = null
	_job_label = null
	_blocked_label = null
	_village_money.text = "%d $" % GameState.money

	var info := "День %d • зарплата в день: %d$" % [GameState.day, GameState.wages_per_day()]
	if external_unpaid:
		info += "  •  НЕ ХВАТИЛО ДЕНЕГ — РАБОЧИЕ СТОЯТ"
	var info_label := _label(info, 15, COL_DANGER if external_unpaid else COL_MUTED, true)
	_village_body.add_child(info_label)

	# Задания старосты (этап 2): цепочка ведёт развитие деревни.
	_village_body.add_child(_section("Задания старосты"))
	if GameState.quest_stage >= GameState.QUEST_DEFS.size():
		var done_card := _card_row("Цепочка завершена", "Особо крупный зверь добыт. Деревня живёт своим трудом")
		_village_body.add_child(done_card["card"])
	else:
		var qd: Dictionary = GameState.QUEST_DEFS[GameState.quest_stage]
		var qp: Dictionary = GameState.quest_progress()
		var qcard := _card_row("%d. %s" % [GameState.quest_stage + 1, String(qd["name"])],
			"%s\nПрогресс: %d/%d · награда %d$ у старосты" % [String(qd["desc"]), int(qp.get("cur", 0)), int(qp.get("need", 0)), int(qd["reward"])])
		_village_body.add_child(qcard["card"])

	# Склад
	_village_body.add_child(_section("Склад"))
	var wh_card := _card_row(
		"Вместимость: %d / %d" % [GameState.used(), GameState.capacity()],
		"Уровень %d. Улучшение: +%d мест" % [GameState.warehouse_level, GameState.WAREHOUSE_ADD]
	)
	var wh_btn := _button("")
	wh_btn.custom_minimum_size = Vector2(220, 52)
	if GameState.warehouse_level >= GameState.WAREHOUSE_MAX_LEVEL:
		wh_btn.text = "Максимум"
		wh_btn.disabled = true
	else:
		var cost: int = GameState.WAREHOUSE_COSTS[GameState.warehouse_level]
		wh_btn.text = "Улучшить склад, %d$" % cost
		wh_btn.disabled = GameState.money < cost
		wh_btn.pressed.connect(_upgrade_warehouse)
	wh_card["hbox"].add_child(wh_btn)
	_village_body.add_child(wh_card["card"])

	# Завод
	_village_body.add_child(_section("Завод"))
	if not GameState.workshop_built:
		var card := _card_row(
			"Завод не построен",
			"Перерабатывает мясо и соль в колбасу, копчёности и сыровяленое мясо"
		)
		var b := _button("Построить завод, %d$" % GameState.WORKSHOP_PRICE, true)
		b.custom_minimum_size = Vector2(250, 52)
		b.disabled = GameState.money < GameState.WORKSHOP_PRICE
		b.pressed.connect(_build_workshop)
		card["hbox"].add_child(b)
		_village_body.add_child(card["card"])
	else:
		for key in GameState.RECIPES:
			var recipe: Dictionary = GameState.RECIPES_DATA[key]
			var inputs: Array[String] = []
			for ik in (recipe["in"] as Dictionary).keys():
				inputs.append("%s ×%d" % [String(GameState.ITEM_NAMES.get(ik, ik)), int(recipe["in"][ik])])
			var card := _card_row(
				String(recipe["name"]),
				"%s → %d шт. • %d сек" % [" + ".join(inputs), int(recipe["yield"]), int(recipe["time"])]
			)
			var b := _button("Готовить")
			b.custom_minimum_size = Vector2(170, 52)
			b.disabled = not GameState.job.is_empty() or not GameState.has_items(recipe["in"]) or external_blocked
			b.pressed.connect(_start_recipe.bind(key))
			card["hbox"].add_child(b)
			_village_body.add_child(card["card"])
		_job_label = _label("", 15, COL_ACCENT2, true)
		_village_body.add_child(_job_label)
		_job_bar = ProgressBar.new()
		_job_bar.min_value = 0.0
		_job_bar.max_value = 1.0
		_job_bar.value = 0.0
		_job_bar.show_percentage = false
		_job_bar.custom_minimum_size = Vector2(0, 16)
		_job_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_job_bar.add_theme_stylebox_override("background", _sb(Color(1, 1, 1, 0.12), 8, Color(0, 0, 0, 0), 0))
		_job_bar.add_theme_stylebox_override("fill", _sb(COL_ACCENT, 8, Color(0, 0, 0, 0), 0))
		_village_body.add_child(_job_bar)
		_blocked_label = _label("Склад полон — завод ждёт, пока вы продадите товар", 14, COL_DANGER, true)
		_village_body.add_child(_blocked_label)
		# Рецепт мясника
		_village_body.add_child(_muted_label("Рецепт мясника (запускает сам, когда хватает ингредиентов):"))
		var auto_row := HBoxContainer.new()
		auto_row.add_theme_constant_override("separation", 8)
		auto_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for key in GameState.RECIPES:
			var recipe2: Dictionary = GameState.RECIPES_DATA[key]
			var ab := _button(String(recipe2["name"]), GameState.auto_recipe == key)
			ab.disabled = GameState.auto_recipe == key
			ab.pressed.connect(_set_auto_recipe.bind(key))
			auto_row.add_child(ab)
		_village_body.add_child(auto_row)
		# Улучшение завода (блок 4)
		var fl := GameState.factory_level
		var fdesc := "Готовит на %d%% быстрее" % (int(GameState.factory_speed_mult() * 100.0) - 100)
		if GameState.factory_yield_bonus() > 0:
			fdesc += ", выход +1 шт."
		var fcard := _card_row("Завод, уровень %d" % (fl + 1), fdesc)
		var fb := _button("")
		fb.custom_minimum_size = Vector2(240, 52)
		if fl >= 2:
			fb.text = "Максимум"
			fb.disabled = true
		else:
			var fcost: int = GameState.FACTORY_UPGRADE_COSTS[fl]
			fb.text = "Улучшить завод, %d$" % fcost
			fb.disabled = GameState.money < fcost
			fb.pressed.connect(_upgrade_factory)
		fcard["hbox"].add_child(fb)
		_village_body.add_child(fcard["card"])
		_update_job_widgets()

	# Дневные заказы (блок 4)
	GameState.ensure_orders()
	_village_body.add_child(_section("Заказы на сегодня (день %d)" % GameState.day))
	for oi in GameState.orders.size():
		var o: Dictionary = GameState.orders[oi]
		var oitem := String(o["item"])
		var have_o := int(GameState.stock.get(oitem, 0))
		var oc := _card_row("%s ×%d (у вас %d)" % [String(GameState.ITEM_NAMES.get(oitem, oitem)), int(o["count"]), have_o], "Награда %d$ и +12 опыта" % int(o["reward"]))
		var ob := _button("")
		ob.custom_minimum_size = Vector2(180, 52)
		if bool(o.get("done", false)):
			ob.text = "Сдано"
			ob.disabled = true
		else:
			ob.text = "Сдать"
			ob.disabled = have_o < int(o["count"])
			ob.pressed.connect(_fulfill_order.bind(oi))
		oc["hbox"].add_child(ob)
		_village_body.add_child(oc["card"])

	# Участки и дома
	_village_body.add_child(_section("Участки"))
	_village_body.add_child(_muted_label("Мест для рабочих: %d / %d (%d занято)" % [
		GameState.hired_count(), GameState.worker_slots(), GameState.hired_count()]))
	for i in VillageWorld.PLOT_COUNT:
		var pid := VillageWorld.plot_id(i)
		var lvl := int(GameState.village.get(pid, 0))
		var title := "Участок %d" % (i + 1)
		var desc := "Пусто — можно построить дом"
		if lvl > 0:
			var hinfo: Dictionary = GameState.HOUSE_TYPES[lvl - 1]
			desc = "%s • %d места для рабочих" % [String(hinfo["name"]), int(hinfo["slots"])]
		var card := _card_row(title, desc)
		var b := _button("")
		b.custom_minimum_size = Vector2(250, 52)
		if lvl >= GameState.HOUSE_TYPES.size():
			b.text = "Максимум"
			b.disabled = true
		else:
			var next_info: Dictionary = GameState.HOUSE_TYPES[lvl]
			var verb := "Построить" if lvl == 0 else "Улучшить"
			b.text = "%s: %s, %d$" % [verb, String(next_info["name"]), int(next_info["price"])]
			b.disabled = GameState.money < int(next_info["price"])
			b.pressed.connect(_build_house.bind(pid))
		card["hbox"].add_child(b)
		_village_body.add_child(card["card"])

	# Журнал охоты (блок 4)
	_village_body.add_child(_section("Журнал охоты · уровень %d (опыта %d/%d)" % [GameState.hunter_level, GameState.hunter_xp, GameState.xp_to_next_level()]))
	var species_ru := {"rabbit": "Зайцы", "deer": "Олени", "boar": "Кабаны", "bear": "Медведи", "stag": "Олени-самцы", "fox": "Лисы", "horse": "Лошади", "bull": "Быки", "wolf": "Волки", "snow_leopard": "Снежные барсы", "otter": "Выдры"}
	for sp in GameState.SPECIES_KEYS:
		var e: Dictionary = GameState.journal.get(sp, {"kills": 0, "golden": 0})
		_village_body.add_child(_muted_label("%s: добыто %d, золотых %d" % [String(species_ru[sp]), int(e.get("kills", 0)), int(e.get("golden", 0))]))
	_village_body.add_child(_muted_label("Трофеев (золотых зверей): %d" % GameState.trophies.size()))

	# Рабочие
	_village_body.add_child(_section("Рабочие"))
	for key in GameState.WORKER_KEYS:
		var w: Dictionary = GameState.WORKER_DATA[key]
		var count := int(GameState.workers.get(key, 0))
		var card := _card_row(
			"%s — %d чел." % [String(w["name"]), count],
			"%s • найм %d$ • зарплата %d$/день" % [String(w["desc"]), int(w["hire"]), int(w["wage"])]
		)
		var hire_btn := _button("Нанять (%d$)" % int(w["hire"]))
		hire_btn.custom_minimum_size = Vector2(160, 52)
		hire_btn.disabled = GameState.money < int(w["hire"]) or GameState.hired_count() >= GameState.worker_slots()
		hire_btn.pressed.connect(_hire.bind(key))
		card["hbox"].add_child(hire_btn)
		var fire_btn := _button("Уволить")
		fire_btn.custom_minimum_size = Vector2(130, 52)
		fire_btn.disabled = count <= 0
		fire_btn.pressed.connect(_fire.bind(key))
		card["hbox"].add_child(fire_btn)
		_village_body.add_child(card["card"])


func _buy_bait() -> void:
	var r := GameState.buy_bait()
	if bool(r.get("ok", false)):
		action_performed.emit("Приманка куплена. Ставить — клавиша X в лесу")
	else:
		action_performed.emit("Не хватает денег на приманку")
	render_shop()


func _buy_blind() -> void:
	var r := GameState.buy_blind()
	if bool(r.get("ok", false)):
		action_performed.emit("Засидка куплена. Ставить — клавиша Z, сидеть в приседе (C)")
	else:
		action_performed.emit("Не удалось купить засидку: " + _reason_text(String(r.get("reason", ""))))
	render_shop()


func _buy_dog() -> void:
	var r := GameState.buy_dog()
	if bool(r.get("ok", false)):
		action_performed.emit("Собака теперь с вами и ищет раненую добычу")
		dog_purchase_requested.emit()
	else:
		action_performed.emit("Не удалось купить собаку: " + _reason_text(String(r.get("reason", ""))))
	render_shop()


func _buy_upgrade(key: String) -> void:
	var r := GameState.buy_weapon_upgrade(key)
	if bool(r.get("ok", false)):
		action_performed.emit("Оружие улучшено до тира %d" % int(r.get("tier", 0)))
	else:
		action_performed.emit("Не удалось улучшить: " + _reason_text(String(r.get("reason", ""))))
	render_shop()


func _upgrade_factory() -> void:
	var r := GameState.buy_factory_upgrade()
	if bool(r.get("ok", false)):
		action_performed.emit("Завод улучшен до уровня %d" % (int(r.get("level", 0)) + 1))
	else:
		action_performed.emit("Не удалось улучшить завод: " + _reason_text(String(r.get("reason", ""))))
	render_village()


func _fulfill_order(index: int) -> void:
	var r := GameState.fulfill_order(index)
	if bool(r.get("ok", false)):
		action_performed.emit("Заказ сдан: +%d$, +12 опыта" % int(r.get("reward", 0)))
	else:
		action_performed.emit("Не удалось сдать заказ: " + _reason_text(String(r.get("reason", ""))))
	render_village()


func _update_job_widgets() -> void:
	if _blocked_label != null and is_instance_valid(_blocked_label):
		_blocked_label.visible = external_blocked
	if _job_label == null or not is_instance_valid(_job_label):
		return
	if GameState.job.is_empty():
		_job_label.text = "Завод свободен"
		if _job_bar != null and is_instance_valid(_job_bar):
			_job_bar.value = 0.0
		return
	var key := String(GameState.job.get("key", "sausage"))
	var recipe: Dictionary = GameState.RECIPES_DATA.get(key, {})
	var total := float(recipe.get("time", 1.0))
	var left := float(GameState.job.get("left", 0.0))
	_job_label.text = "Готово: %s — осталось %d с" % [String(recipe.get("name", key)), int(ceil(left))]
	if _job_bar != null and is_instance_valid(_job_bar):
		_job_bar.value = clampf(1.0 - left / maxf(total, 0.001), 0.0, 1.0)


func _upgrade_warehouse() -> void:
	var res := GameState.warehouse_upgrade()
	if bool(res.get("ok", false)):
		Sfx.play_buy()
		action_performed.emit("Склад улучшен до уровня %d" % int(res["level"]))
	else:
		action_performed.emit(_reason_text(String(res.get("reason", ""))))
	render_village()


func _build_workshop() -> void:
	var res := GameState.build_workshop()
	if bool(res.get("ok", false)):
		Sfx.play_buy()
		action_performed.emit("Завод построен!")
	else:
		action_performed.emit(_reason_text(String(res.get("reason", ""))))
	render_village()


func _build_house(plot_id: String) -> void:
	var res := GameState.build_or_upgrade_house(plot_id)
	if bool(res.get("ok", false)):
		Sfx.play_buy()
		var lvl := int(res["level"])
		action_performed.emit("Участок: %s" % String(GameState.HOUSE_TYPES[lvl - 1]["name"]))
	else:
		action_performed.emit(_reason_text(String(res.get("reason", ""))))
	render_village()


func _hire(key: String) -> void:
	var res := GameState.hire_worker(key)
	var wname := String(GameState.WORKER_DATA[key]["name"])
	if bool(res.get("ok", false)):
		Sfx.play_buy()
		action_performed.emit("Нанят: " + wname)
	else:
		action_performed.emit(_reason_text(String(res.get("reason", ""))))
	render_village()


func _fire(key: String) -> void:
	var res := GameState.fire_worker(key)
	if bool(res.get("ok", false)):
		Sfx.play_ui()
		action_performed.emit("Уволен: " + String(GameState.WORKER_DATA[key]["name"]))
	render_village()


func _start_recipe(key: String) -> void:
	if workforce == null:
		return
	var res := workforce.start_recipe(key)
	if bool(res.get("ok", false)):
		Sfx.play_buy()
		action_performed.emit("Завод готовит: " + String(GameState.RECIPES_DATA[key]["name"]))
	else:
		action_performed.emit(_reason_text(String(res.get("reason", ""))))
	render_village()


func _set_auto_recipe(key: String) -> void:
	GameState.auto_recipe = key
	GameState.save()
	Sfx.play_ui()
	action_performed.emit("Рецепт мясника: " + String(GameState.RECIPES_DATA[key]["name"]))
	render_village()


func _reason_text(reason: String) -> String:
	match reason:
		"money":
			return "Не хватает денег"
		"max":
			return "Уже максимум"
		"busy":
			return "Завод уже готовит другой заказ"
		"items":
			return "Не хватает ингредиентов"
		"nobuild":
			return "Завод ещё не построен"
		"slots":
			return "Нет мест для рабочих — постройте дом"
		"built":
			return "Завод уже построен"
		"level":
			return "Нужен более высокий уровень охотника"
		"done":
			return "Заказ уже сдан"
		"owned":
			return "Уже куплено"
		"index":
			return "Заказа больше нет"
		"type":
			return "Неизвестный предмет"
		_:
			return "Не удалось выполнить действие"


# -------------------------------------------------------------- построение UI

func _load_fonts() -> void:
	if ResourceLoader.exists(RES_FONT):
		_font = ResourceLoader.load(RES_FONT) as Font
	if ResourceLoader.exists(RES_FONT_BOLD):
		_font_bold = ResourceLoader.load(RES_FONT_BOLD) as Font


func _apply_font(c: Control, bold: bool = false) -> void:
	var f: Font = _font_bold if bold else _font
	if f != null:
		c.add_theme_font_override("font", f)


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


func _label(text: String, size: int = 16, color: Color = COL_TEXT, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	_apply_font(l, bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _muted_label(text: String) -> Label:
	var l := _label(text, 14, COL_MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _section(text: String) -> Label:
	var l := _label(text, 19, COL_ACCENT, true)
	l.custom_minimum_size = Vector2(0, 34)
	return l


func _button(text: String, accent: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 52)
	_apply_font(b, accent)
	b.add_theme_font_size_override("font_size", 16)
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


func _card_row(title: String, desc: String) -> Dictionary:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.05), 12, Color(1, 1, 1, 0.08), 1, 14.0))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := _label(title, 17, COL_TEXT, true)
	vbox.add_child(t)
	var d := _label(desc, 14, COL_MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(d)
	hbox.add_child(vbox)
	card.add_child(hbox)
	return {"card": card, "hbox": hbox, "vbox": vbox}


func _clear(body: VBoxContainer) -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()


func _load_weapon_data(key: String) -> WeaponData:
	var path := "res://data/weapons/%s.tres" % key
	if ResourceLoader.exists(path):
		var r := ResourceLoader.load(path) as WeaponData
		if r != null:
			return r
	return WeaponData.create_default(key)


func _make_panel(title: String, close_text: String, with_reset: bool) -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 0
	root.offset_top = 0
	root.offset_right = 0
	root.offset_bottom = 0
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.04, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(780, 540)
	panel.add_theme_stylebox_override("panel", _sb(COL_PANEL, 18, Color(1, 1, 1, 0.10), 1, 20.0))
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_label(title, 26, COL_TEXT, true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(spacer)
	var money := _label("0 $", 20, COL_ACCENT2, true)
	head.add_child(money)
	vbox.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(730, 400)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(body)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var close_btn := _button(close_text, true)
	close_btn.custom_minimum_size = Vector2(210, 52)
	close_btn.pressed.connect(_close_pressed)
	foot.add_child(close_btn)
	var spacer2 := Control.new()
	spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(spacer2)
	if with_reset:
		var reset_btn := _button("Сбросить прогресс")
		reset_btn.add_theme_color_override("font_color", COL_DANGER)
		reset_btn.add_theme_color_override("font_hover_color", COL_DANGER)
		reset_btn.custom_minimum_size = Vector2(210, 52)
		reset_btn.pressed.connect(func() -> void: reset_requested.emit())
		foot.add_child(reset_btn)
	vbox.add_child(foot)
	add_child(root)
	if title == "Магазин":
		_shop_money = money
		_shop_body = body
	else:
		_village_money = money
		_village_body = body
	return root
