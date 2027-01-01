extends Node
## GameState (автозагрузка): прогресс, экономика и JSON-сейв в user://.
## Загрузка толерантная, как в старом Three.js коде: повреждённый или
## неполный файл не роняет игру, а откатывается к значениям по умолчанию.
## Поля деревни/завода/рабочих заведены уже сейчас (этапы 3–6), чтобы
## формат сейва не менялся по ходу разработки.

signal money_changed(money: int)
signal stock_changed
signal ammo_changed

const SAVE_PATH := "user://hunt3d_save.json"
const SAVE_VERSION := 1
const DAY_LENGTH := 300.0
const WEAPON_KEYS: Array[String] = ["rifle", "shotgun", "sniper"]
const ITEM_KEYS: Array[String] = ["meat", "salt", "berries", "mushrooms", "honey", "sausage", "smoked", "dried"]
const ITEM_NAMES := {
	"meat": "Мясо",
	"salt": "Соль",
	"berries": "Ягоды",
	"mushrooms": "Грибы",
	"honey": "Мёд",
	"sausage": "Колбаса",
	"smoked": "Копчёности",
	"dried": "Сыровяленое мясо",
}
const ITEM_PRICES := {
	"meat": 30,
	"salt": 10,
	"berries": 8,
	"mushrooms": 14,
	"honey": 40,
	"sausage": 75,
	"smoked": 110,
	"dried": 130,
}
const WAREHOUSE_BASE := 20
const WAREHOUSE_ADD := 10
const WAREHOUSE_MAX_LEVEL := 3
const RECIPES: Array[String] = ["sausage", "smoked", "dried"]
const WORKER_KEYS: Array[String] = ["hunter", "butcher", "seller"]
## Дома по уровням 1..3 (индекс = уровень-1): цена и места для рабочих.
const HOUSE_TYPES: Array = [
	{"name": "Лачуга", "price": 800, "slots": 1},
	{"name": "Изба", "price": 1500, "slots": 2},
	{"name": "Дом", "price": 3000, "slots": 3},
]
const WAREHOUSE_COSTS: Array[int] = [400, 800, 1200]
const WORKSHOP_PRICE := 1800
const CAR_PRICE := 2400
## Рецепты завода (старый код Ot): вход -> выход, время приготовления, с.
const RECIPES_DATA := {
	"sausage": {"name": "Колбаса", "in": {"meat": 2, "salt": 1}, "time": 20.0, "yield": 2},
	"smoked": {"name": "Копчёности", "in": {"meat": 3, "salt": 2}, "time": 30.0, "yield": 2},
	"dried": {"name": "Сыровяленое мясо", "in": {"meat": 2, "salt": 2}, "time": 45.0, "yield": 2},
}
## Рабочие (старый код Wt).
const WORKER_DATA := {
	"hunter": {"name": "Охотник", "hire": 350, "wage": 60, "interval": 45.0, "amount": 1, "desc": "каждые 45 сек приносит 1 мясо на склад"},
	"butcher": {"name": "Мясник", "hire": 500, "wage": 90, "desc": "сам запускает выбранный рецепт на заводе, когда хватает ингредиентов"},
	"seller": {"name": "Продавец", "hire": 400, "wage": 70, "interval": 30.0, "desc": "каждые 30 сек продаёт готовые товары и мёд"},
}

var money: int = 0
var owned_weapons: Array[String] = ["rifle"]
var current_weapon: String = "rifle"
var ammo: Dictionary = {"rifle": 30, "shotgun": 0, "sniper": 0}
var stock: Dictionary = {}
var has_car: bool = false
var village: Dictionary = {}
var warehouse_level: int = 0
var workshop_built: bool = false
## Текущий заказ завода: {} или {"key": String, "left": float}.
var job: Dictionary = {}
var workers: Dictionary = {"hunter": 0, "butcher": 0, "seller": 0}
var auto_recipe: String = "sausage"
var day_clock: float = 0.0
var day: int = 1
var saved_at_unix: int = 0
## Настройки (живут в том же сейве, чтобы не плодить файлы).
var quality_mode: String = "auto" ## auto | low | medium | high
var sound_enabled: bool = true
## Временно глушит запись сейва (офлайн-симуляция на тысячи секунд).
var suppress_saves: bool = false


signal village_changed


func _ready() -> void:
	_reset_defaults()
	load_save()


func _reset_defaults() -> void:
	money = 0
	owned_weapons = ["rifle"]
	current_weapon = "rifle"
	ammo = {"rifle": 30, "shotgun": 0, "sniper": 0}
	stock = {}
	for k in ITEM_KEYS:
		stock[k] = 0
	has_car = false
	village = {}
	warehouse_level = 0
	workshop_built = false
	job = {}
	workers = {"hunter": 0, "butcher": 0, "seller": 0}
	auto_recipe = "sausage"
	day_clock = 0.0
	day = 1
	saved_at_unix = int(Time.get_unix_time_from_system())
	quality_mode = "auto"
	sound_enabled = true


# ------------------------------------------------------------------ сейв

func load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var text := f.get_as_text()
	f.close()
	if text.strip_edges().is_empty():
		return
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Сейв повреждён (не словарь) — начинаем с чистого прогресса.")
		return
	var d: Dictionary = parsed
	money = _to_nonneg(d.get("money", 0), 0)
	# Оружие
	var owned: Array[String] = []
	var raw_owned: Variant = d.get("owned_weapons", [])
	if raw_owned is Array:
		for w in raw_owned:
			if w is String and WEAPON_KEYS.has(w) and not owned.has(w):
				owned.append(w)
	if owned.is_empty():
		owned = ["rifle"]
	elif not owned.has("rifle"):
		owned.insert(0, "rifle")
	owned_weapons = owned
	var cw: Variant = d.get("current_weapon", "rifle")
	current_weapon = cw if (cw is String and owned_weapons.has(cw)) else "rifle"
	var raw_ammo: Variant = d.get("ammo", {})
	if raw_ammo is Dictionary:
		for k in WEAPON_KEYS:
			ammo[k] = _to_nonneg(raw_ammo.get(k, ammo.get(k, 0)), int(ammo.get(k, 0)))
	has_car = d.get("has_car", false) == true
	# Деревня: plot_id -> уровень дома 1..3
	var raw_village: Variant = d.get("village", {})
	if raw_village is Dictionary:
		for plot_id in raw_village.keys():
			var lvl := int(raw_village[plot_id]) if raw_village[plot_id] is int or raw_village[plot_id] is float else 0
			if lvl >= 1 and lvl <= 3:
				village[String(plot_id)] = lvl
	for k in ITEM_KEYS:
		var raw_stock: Variant = d.get("stock", {})
		var v: Variant = raw_stock.get(k, 0) if raw_stock is Dictionary else 0
		stock[k] = _to_nonneg(v, 0)
	warehouse_level = clampi(_to_nonneg(d.get("warehouse_level", 0), 0), 0, WAREHOUSE_MAX_LEVEL)
	workshop_built = d.get("workshop_built", false) == true
	job = {}
	var raw_job: Variant = d.get("job", {})
	if raw_job is Dictionary:
		var jk: Variant = raw_job.get("key", "")
		var jl: Variant = raw_job.get("left", -1.0)
		if jk is String and RECIPES.has(jk) and (jl is int or jl is float) and float(jl) >= 0.0:
			job = {"key": jk, "left": float(jl)}
	var raw_workers: Variant = d.get("workers", {})
	if raw_workers is Dictionary:
		for k in WORKER_KEYS:
			workers[k] = _to_nonneg(raw_workers.get(k, 0), 0)
	var ar: Variant = d.get("auto_recipe", "sausage")
	auto_recipe = ar if (ar is String and RECIPES.has(ar)) else "sausage"
	day_clock = clampf(_to_nonneg_float(d.get("day_clock", 0.0), 0.0), 0.0, DAY_LENGTH)
	day = maxi(1, _to_nonneg(d.get("day", 1), 1))
	saved_at_unix = _to_nonneg(d.get("saved_at", int(Time.get_unix_time_from_system())), 0)
	var raw_settings: Variant = d.get("settings", {})
	if raw_settings is Dictionary:
		var q: Variant = raw_settings.get("quality_mode", "auto")
		quality_mode = q if (q is String and ["auto", "low", "medium", "high"].has(q)) else "auto"
		sound_enabled = raw_settings.get("sound_enabled", true) == true


func save() -> void:
	if suppress_saves:
		return
	saved_at_unix = int(Time.get_unix_time_from_system())
	var data := {
		"v": SAVE_VERSION,
		"money": money,
		"owned_weapons": owned_weapons,
		"current_weapon": current_weapon,
		"ammo": ammo,
		"stock": stock,
		"has_car": has_car,
		"village": village,
		"warehouse_level": warehouse_level,
		"workshop_built": workshop_built,
		"job": job,
		"workers": workers,
		"auto_recipe": auto_recipe,
		"day_clock": day_clock,
		"day": day,
		"saved_at": saved_at_unix,
		"settings": {
			"quality_mode": quality_mode,
			"sound_enabled": sound_enabled,
		},
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Не удалось открыть сейв на запись: " + SAVE_PATH)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func reset_save() -> void:
	_reset_defaults()
	save()
	money_changed.emit(money)
	stock_changed.emit()
	ammo_changed.emit()


func _to_nonneg(v: Variant, def: int) -> int:
	if v is int:
		return maxi(0, v)
	if v is float and is_finite(v):
		return maxi(0, int(v))
	return def


func _to_nonneg_float(v: Variant, def: float) -> float:
	if v is int:
		return float(maxi(0, v))
	if v is float and is_finite(v):
		return maxf(0.0, v)
	return def


# -------------------------------------------------------------- экономика

func capacity() -> int:
	return WAREHOUSE_BASE + WAREHOUSE_ADD * warehouse_level


func used() -> int:
	var s := 0
	for k in stock.keys():
		s += int(stock[k])
	return s


func free_space() -> int:
	return maxi(0, capacity() - used())


## Добавляет товар на склад с учётом вместимости. Возвращает, сколько реально легло.
func add_item(key: String, amount: int) -> int:
	if amount <= 0 or not stock.has(key):
		return 0
	var added := mini(amount, free_space())
	if added > 0:
		stock[key] = int(stock[key]) + added
		save()
		stock_changed.emit()
	return added


func has_items(need: Dictionary) -> bool:
	for k in need.keys():
		if int(stock.get(k, 0)) < int(need[k]):
			return false
	return true


func take_items(need: Dictionary) -> void:
	for k in need.keys():
		stock[k] = int(stock.get(k, 0)) - int(need[k])
	save()
	stock_changed.emit()


func sell_item(key: String, amount: int) -> int:
	if not stock.has(key):
		return 0
	var n := mini(amount, int(stock[key]))
	if n <= 0:
		return 0
	stock[key] = int(stock[key]) - n
	var gained := n * int(ITEM_PRICES.get(key, 0))
	money += gained
	save()
	stock_changed.emit()
	money_changed.emit(money)
	return gained


func sell_all() -> int:
	var total := 0
	for k in ITEM_KEYS:
		if int(stock.get(k, 0)) > 0:
			total += sell_item(k, int(stock[k]))
	return total


func spend(amount: int) -> bool:
	if amount < 0 or money < amount:
		return false
	money -= amount
	save()
	money_changed.emit(money)
	return true


func add_money(amount: int) -> void:
	money += amount
	save()
	money_changed.emit(money)


# ----------------------------------------------------------------- оружие

func owns_weapon(key: String) -> bool:
	return owned_weapons.has(key)


func set_current_weapon(key: String) -> bool:
	if not owned_weapons.has(key):
		return false
	current_weapon = key
	save()
	ammo_changed.emit()
	return true


func get_ammo(key: String) -> int:
	return int(ammo.get(key, 0))


func spend_ammo(key: String) -> bool:
	if get_ammo(key) <= 0:
		return false
	ammo[key] = get_ammo(key) - 1
	save()
	ammo_changed.emit()
	return true


func add_ammo(key: String, count: int) -> void:
	if count == 0 or not ammo.has(key):
		return
	ammo[key] = get_ammo(key) + count
	save()
	ammo_changed.emit()


func buy_weapon(key: String, price: int) -> bool:
	if owned_weapons.has(key) or not WEAPON_KEYS.has(key):
		return false
	if not spend(price):
		return false
	owned_weapons.append(key)
	current_weapon = key
	save()
	ammo_changed.emit()
	return true


func buy_car() -> bool:
	if has_car:
		return false
	if not spend(CAR_PRICE):
		return false
	has_car = true
	save()
	return true


# ------------------------------------------- деревня, склад, завод, рабочие

func warehouse_upgrade() -> Dictionary:
	if warehouse_level >= WAREHOUSE_MAX_LEVEL:
		return {"ok": false, "reason": "max"}
	if not spend(WAREHOUSE_COSTS[warehouse_level]):
		return {"ok": false, "reason": "money"}
	warehouse_level += 1
	save()
	stock_changed.emit()
	village_changed.emit()
	return {"ok": true, "reason": "", "level": warehouse_level}


func build_workshop() -> Dictionary:
	if workshop_built:
		return {"ok": false, "reason": "built"}
	if not spend(WORKSHOP_PRICE):
		return {"ok": false, "reason": "money"}
	workshop_built = true
	save()
	village_changed.emit()
	return {"ok": true, "reason": ""}


func build_or_upgrade_house(plot_id: String) -> Dictionary:
	var num := plot_id.trim_prefix("p").to_int()
	if num < 1 or num > 6 or not plot_id.begins_with("p"):
		return {"ok": false, "reason": "plot"}
	var lvl := int(village.get(plot_id, 0))
	if lvl >= HOUSE_TYPES.size():
		return {"ok": false, "reason": "max"}
	var price := int(HOUSE_TYPES[lvl]["price"])
	if not spend(price):
		return {"ok": false, "reason": "money"}
	village[plot_id] = lvl + 1
	save()
	village_changed.emit()
	return {"ok": true, "reason": "", "level": lvl + 1}


func worker_slots() -> int:
	var s := 0
	for plot_id in village.keys():
		var lvl := int(village[plot_id])
		if lvl >= 1 and lvl <= HOUSE_TYPES.size():
			s += int(HOUSE_TYPES[lvl - 1]["slots"])
	return s


func hired_count() -> int:
	var s := 0
	for k in WORKER_KEYS:
		s += int(workers.get(k, 0))
	return s


func wages_per_day() -> int:
	var s := 0
	for k in WORKER_KEYS:
		s += int(workers.get(k, 0)) * int(WORKER_DATA[k]["wage"])
	return s


func hire_worker(key: String) -> Dictionary:
	if not WORKER_DATA.has(key):
		return {"ok": false, "reason": "type"}
	if hired_count() >= worker_slots():
		return {"ok": false, "reason": "slots"}
	if not spend(int(WORKER_DATA[key]["hire"])):
		return {"ok": false, "reason": "money"}
	workers[key] = int(workers.get(key, 0)) + 1
	save()
	village_changed.emit()
	return {"ok": true, "reason": ""}


func fire_worker(key: String) -> Dictionary:
	if not WORKER_DATA.has(key) or int(workers.get(key, 0)) <= 0:
		return {"ok": false, "reason": "none"}
	workers[key] = int(workers[key]) - 1
	save()
	village_changed.emit()
	return {"ok": true, "reason": ""}
