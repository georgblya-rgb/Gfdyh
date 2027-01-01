extends Node
## GameState (автозагрузка): прогресс, экономика и JSON-сейв в user://.
## Загрузка толерантная, как в старом Three.js коде: повреждённый или
## неполный файл не роняет игру, а откатывается к значениям по умолчанию.
## Поля деревни/завода/рабочих заведены уже сейчас (этапы 3–6), чтобы
## формат сейва не менялся по ходу разработки.

signal money_changed(money: int)
signal stock_changed
signal ammo_changed

const SPECIES_KEYS := ["rabbit", "deer", "boar", "bear", "stag", "fox", "horse", "bull", "wolf", "snow_leopard", "otter"]
const SAVE_PATH := "user://hunt3d_save.json"
## Формат сейва v2 (ночная доработка): прогрессия/заказы/журнал/собака.
## v1-загрузки мигрируют молча: новых полей нет в файле — берутся дефолты.
const SAVE_VERSION := 2
const DAY_LENGTH := 300.0
const WEAPON_KEYS: Array[String] = ["rifle", "shotgun", "sniper"]
const ITEM_KEYS: Array[String] = ["meat", "salt", "berries", "mushrooms", "honey", "sausage", "smoked", "dried", "stew"]
const ITEM_NAMES := {
	"meat": "Мясо",
	"salt": "Соль",
	"berries": "Ягоды",
	"mushrooms": "Грибы",
	"honey": "Мёд",
	"sausage": "Колбаса",
	"smoked": "Копчёности",
	"dried": "Сыровяленое мясо",
	"stew": "Рагу",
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
	"stew": 95,
}
const WAREHOUSE_BASE := 20
const WAREHOUSE_ADD := 10
const WAREHOUSE_MAX_LEVEL := 3
const RECIPES: Array[String] = ["sausage", "smoked", "dried", "stew"]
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
## --- блок 4 (прогрессия): цены и пороги
const DOG_PRICE := 600
const WEAPON_UPGRADE_COSTS: Array[int] = [600, 1200]
## Уровень охотника, открывающий тиры улучшений 1 и 2.
const WEAPON_UPGRADE_LEVELS: Array[int] = [2, 4]
const FACTORY_UPGRADE_COSTS: Array[int] = [1200, 2400]
## Шаблоны дневных заказов: товар -> надо штук, награда $.
const ORDER_TEMPLATES: Array = [
	{"item": "meat", "count": 6, "reward": 230},
	{"item": "meat", "count": 10, "reward": 350},
	{"item": "berries", "count": 6, "reward": 90},
	{"item": "mushrooms", "count": 4, "reward": 100},
	{"item": "honey", "count": 2, "reward": 120},
	{"item": "sausage", "count": 2, "reward": 210},
	{"item": "smoked", "count": 2, "reward": 280},
	{"item": "dried", "count": 2, "reward": 330},
	{"item": "stew", "count": 2, "reward": 250},
	{"item": "salt", "count": 4, "reward": 70},
]
## Рецепты завода (старый код Ot): вход -> выход, время приготовления, с.
const RECIPES_DATA := {
	"sausage": {"name": "Колбаса", "in": {"meat": 2, "salt": 1}, "time": 20.0, "yield": 2},
	"smoked": {"name": "Копчёности", "in": {"meat": 3, "salt": 2}, "time": 30.0, "yield": 2},
	"dried": {"name": "Сыровяленое мясо", "in": {"meat": 2, "salt": 2}, "time": 45.0, "yield": 2},
	"stew": {"name": "Рагу", "in": {"meat": 2, "berries": 1}, "time": 25.0, "yield": 2},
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
## --- блок 4: прогрессия охотника
var hunter_level: int = 1
var hunter_xp: int = 0 ## опыт внутри текущего уровня
var weapon_upgrades: Dictionary = {} ## key -> {"tier": 0..2}
var factory_level: int = 0 ## 0 — базовый завод, 1-2 — улучшения
var has_dog: bool = false
var journal: Dictionary = {} ## вид -> {"kills": n, "golden": n}
var trophies: Array = [] ## [{species, day, golden}]
var orders: Array = [] ## [{item, count, reward, done}] на orders_day
var orders_day: int = 0
var tutorial_done: bool = false
## --- этап 2 блок 3: вес, багажник машины, статистика, квесты, приманки
const ITEM_WEIGHTS := {"meat": 1.0, "salt": 2.0, "berries": 1.0, "mushrooms": 1.0, "honey": 1.0, "sausage": 1.5, "smoked": 2.0, "dried": 1.0, "stew": 1.5}
const BAIT_PRICE := 25
const BLIND_PRICE := 150
const CARRY_HEAVY_KG := 45.0
const CARRY_MAX_KG := 65.0
var car_stock: Dictionary = {} ## багажник машины (этап 2): вещи уезжают с игроком
var stats: Dictionary = {}     ## счётчики для квестов: "meat_sold", "kills_deer", ...
var quest_stage: int = 0       ## цепочка старосты 0..6 (6 — всё пройдено)
var baits: int = 0             ## купленные приманки (расходник)
var has_blind: bool = false    ## засидка куплена (ставится клавишей Z)
## Цепочка заданий старосты (этап 2): ведёт развитие деревни до гигантского зверя.
const QUEST_DEFS := [
	{"name": "Первая добыча", "desc": "Продайте 10 мяса в магазине (B у дороги)", "reward": 150},
	{"name": "Свой завод", "desc": "Постройте завод у деревни (панель V)", "reward": 300},
	{"name": "Переработка", "desc": "Продайте 5 изделий завода: колбаса, копчёности, сыровяленое, рагу", "reward": 400},
	{"name": "Команда", "desc": "Наймите двух рабочих в деревне (V)", "reward": 500},
	{"name": "Золотой зверь", "desc": "Добыть золотого зверя. Редкий (2%), ночью шанс втрое выше", "reward": 800},
	{"name": "Особо крупный зверь", "desc": "В горах на северо-западе замечен огромный медведь. Добыть его — разделать тушу", "reward": 5000},
]
## Настройки (живут в том же сейве, чтобы не плодить файлы).
var quality_mode: String = "auto" ## auto | low | medium | high
var sound_enabled: bool = true
## --- блок 5: настройки под себя (хранятся в settings сейва)
var mouse_sens: float = 1.0 ## множитель чувствительности обзора 0.4..2.0
var perf_overlay_on: bool = false ## оверлей производительности (блок 0 этапа 2)
var vol_master: float = 1.0 ## громкости шин 0..1 линейно
var vol_sfx: float = 0.9
var vol_music: float = 0.5
var touch_btn_scale: float = 1.0 ## размер сенсорных кнопок 0.8..1.35
var touch_opacity: float = 1.0 ## прозрачность сенсорных кнопок 0.4..1.0
var touch_lefty: bool = false ## левша: джойстик справа, кнопки огня слева
var touch_layout: Dictionary = {} ## имя кнопки -> [dx, dy] сдвиг от раскладки (перетаскивание в настройках)
var waypoint_xz := Vector2.ZERO ## путевая метка большой карты (x, z)
var has_waypoint: bool = false
## Временно глушит запись сейва (офлайн-симуляция на тысячи секунд).
var suppress_saves: bool = false


signal village_changed


func _ready() -> void:
	FeatureFlags.apply_all()
	var diag := FeatureFlags.rung >= 40
	if diag:
		FeatureFlags.write_last_stage("[%s] GameState _ready: перед load_save" % Time.get_datetime_string_from_system())
	_reset_defaults()
	load_save()
	if diag:
		FeatureFlags.write_last_stage("[%s] GameState _ready ок" % Time.get_datetime_string_from_system())


func _empty_stock() -> Dictionary:
	var d := {}
	for k in ITEM_KEYS:
		d[k] = 0
	return d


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
	mouse_sens = 1.0
	perf_overlay_on = false
	vol_master = 1.0
	vol_sfx = 0.9
	vol_music = 0.5
	touch_btn_scale = 1.0
	touch_opacity = 1.0
	touch_lefty = false
	touch_layout = {}
	waypoint_xz = Vector2.ZERO
	has_waypoint = false
	# Блок 4: прогрессию сброс стирает полностью
	hunter_level = 1
	hunter_xp = 0
	weapon_upgrades = {}
	factory_level = 0
	has_dog = false
	journal = {}
	trophies = []
	orders = []
	orders_day = 0
	tutorial_done = false
	car_stock = _empty_stock()
	stats = {}
	quest_stage = 0
	baits = 0
	has_blind = false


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
		mouse_sens = _settings_float(raw_settings.get("mouse_sens", 1.0), 1.0, 0.4, 2.0)
		vol_master = _settings_float(raw_settings.get("vol_master", 1.0), 1.0, 0.0, 1.0)
		vol_sfx = _settings_float(raw_settings.get("vol_sfx", 0.9), 0.9, 0.0, 1.0)
		vol_music = _settings_float(raw_settings.get("vol_music", 0.5), 0.5, 0.0, 1.0)
		touch_btn_scale = _settings_float(raw_settings.get("touch_btn_scale", 1.0), 1.0, 0.8, 1.35)
		touch_opacity = _settings_float(raw_settings.get("touch_opacity", 1.0), 1.0, 0.4, 1.0)
		touch_lefty = raw_settings.get("touch_lefty", false) == true
		touch_layout = {}
		var raw_layout: Variant = raw_settings.get("touch_layout", {})
		if raw_layout is Dictionary:
			for k in raw_layout.keys():
				var v: Variant = raw_layout[k]
				if v is Array and v.size() == 2:
					touch_layout[String(k)] = [float(v[0]), float(v[1])]
		perf_overlay_on = raw_settings.get("perf_overlay", false) == true
	# Блок 4 (миграция v1->v2): отсутствующие поля остаются дефолтными.
	hunter_level = maxi(1, _to_nonneg(d.get("hunter_level", 1), 1))
	hunter_xp = _to_nonneg(d.get("hunter_xp", 0), 0)
	factory_level = clampi(_to_nonneg(d.get("factory_level", 0), 0), 0, 2)
	has_dog = d.get("has_dog", false) == true
	tutorial_done = d.get("tutorial_done", false) == true
	var raw_wp: Variant = d.get("waypoint", null)
	if raw_wp is Array and raw_wp.size() == 2:
		waypoint_xz = Vector2(float(raw_wp[0]), float(raw_wp[1]))
		has_waypoint = true
	car_stock = _empty_stock()
	var raw_car: Variant = d.get("car_stock", {})
	if raw_car is Dictionary:
		for k in ITEM_KEYS:
			if raw_car.has(k):
				car_stock[k] = _to_nonneg(raw_car.get(k, 0), 0)
	stats = {}
	var raw_stats: Variant = d.get("stats", {})
	if raw_stats is Dictionary:
		for k in raw_stats.keys():
			stats[String(k)] = _to_nonneg(raw_stats.get(k, 0), 0)
	quest_stage = clampi(_to_nonneg(d.get("quest_stage", 0), 0), 0, 6)
	baits = _to_nonneg(d.get("baits", 0), 0)
	has_blind = d.get("has_blind", false) == true
	weapon_upgrades = {}
	var raw_up: Variant = d.get("weapon_upgrades", {})
	if raw_up is Dictionary:
		for k in WEAPON_KEYS:
			var per: Variant = raw_up.get(k, null)
			if per is Dictionary:
				weapon_upgrades[k] = {"tier": clampi(_to_nonneg(per.get("tier", 0), 0), 0, 2)}
	journal = {}
	var raw_j: Variant = d.get("journal", {})
	if raw_j is Dictionary:
		for k in SPECIES_KEYS:
			var e: Variant = raw_j.get(k, null)
			if e is Dictionary:
				journal[k] = {"kills": _to_nonneg(e.get("kills", 0), 0), "golden": _to_nonneg(e.get("golden", 0), 0)}
	trophies = []
	var raw_tr: Variant = d.get("trophies", [])
	if raw_tr is Array:
		for t in raw_tr:
			if t is Dictionary and SPECIES_KEYS.has(String(t.get("species", ""))):
				trophies.append({"species": String(t["species"]), "day": _to_nonneg(t.get("day", day), day), "golden": t.get("golden", false) == true})
	orders = []
	var raw_o: Variant = d.get("orders", [])
	if raw_o is Array:
		for o in raw_o:
			if o is Dictionary and ITEM_KEYS.has(String(o.get("item", ""))):
				orders.append({"item": String(o["item"]), "count": clampi(_to_nonneg(o.get("count", 1), 1), 1, 20), "reward": _to_nonneg(o.get("reward", 0), 0), "done": o.get("done", false) == true})
	orders_day = _to_nonneg(d.get("orders_day", 0), 0)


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
		"hunter_level": hunter_level,
		"hunter_xp": hunter_xp,
		"weapon_upgrades": weapon_upgrades,
		"factory_level": factory_level,
		"has_dog": has_dog,
		"journal": journal,
		"trophies": trophies,
		"orders": orders,
		"orders_day": orders_day,
		"tutorial_done": tutorial_done,
		"waypoint": [waypoint_xz.x, waypoint_xz.y] if has_waypoint else null,
		"car_stock": car_stock,
		"stats": stats,
		"quest_stage": quest_stage,
		"baits": baits,
		"has_blind": has_blind,
		"settings": {
			"quality_mode": quality_mode,
			"sound_enabled": sound_enabled,
			"mouse_sens": mouse_sens,
			"perf_overlay": perf_overlay_on,
			"vol_master": vol_master,
			"vol_sfx": vol_sfx,
			"vol_music": vol_music,
			"touch_btn_scale": touch_btn_scale,
			"touch_opacity": touch_opacity,
			"touch_lefty": touch_lefty,
			"touch_layout": touch_layout,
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


## Настройка-float из сейва: неверный тип -> дефолт, значение клампится.
func _settings_float(v: Variant, def: float, lo: float, hi: float) -> float:
	if v is float or v is int:
		return clampf(float(v), lo, hi)
	return def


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
	for k in car_stock.keys():
		s += int(car_stock[k])
	return s


## Вес товаров пула (для рюкзака/багажника, этап 2).
func _pool_weight(pool: Dictionary) -> float:
	var w := 0.0
	for k in pool.keys():
		w += float(ITEM_WEIGHTS.get(k, 1.0)) * float(int(pool[k]))
	return w


## Вес того, что несёт игрок на себе (без багажника машины).
func carried_weight() -> float:
	return _pool_weight(stock)


## Множитель скорости от веса: до 45 кг свободно, дальше тяжелее и медленнее.
func load_speed_mult() -> float:
	var w := carried_weight()
	if w <= CARRY_HEAVY_KG:
		return 1.0
	return clampf(1.0 - (w - CARRY_HEAVY_KG) * 0.008, 0.62, 1.0)


## Сел в машину: весь груз — в багажник (на спине пусто, машина везёт).
func load_car_trunk() -> void:
	for k in ITEM_KEYS:
		car_stock[k] = int(car_stock.get(k, 0)) + int(stock.get(k, 0))
		stock[k] = 0
	save()
	stock_changed.emit()


## Вышел из машины: груз обратно на себя, что не влезло — остаётся в багажнике.
## Возвращает, сколько предметов осталось в багажнике.
func unload_car_trunk() -> int:
	for k in ITEM_KEYS:
		var have := int(car_stock.get(k, 0))
		if have <= 0:
			continue
		var put := mini(have, free_space())
		stock[k] = int(stock.get(k, 0)) + put
		car_stock[k] = have - put
	save()
	stock_changed.emit()
	var left := 0
	for k in car_stock.keys():
		left += int(car_stock[k])
	return left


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
	var avail := int(stock[key]) + int(car_stock.get(key, 0))
	var n := mini(amount, avail)
	if n <= 0:
		return 0
	var from_stock := mini(n, int(stock[key]))
	stock[key] = int(stock[key]) - from_stock
	var rest := n - from_stock
	if rest > 0:
		car_stock[key] = int(car_stock.get(key, 0)) - rest
	stats[key + "_sold"] = int(stats.get(key + "_sold", 0)) + n
	var gained := n * int(ITEM_PRICES.get(key, 0))
	money += gained
	add_xp(gained / 60) ## блок 4: торговля качает уровень охотника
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

# ------------------------------------------------- блок 4: прогрессия

## Опыта до следующего уровня (сумма порогов не хранится — только внутриуровневый остаток).
func xp_to_next_level() -> int:
	return 80 + 60 * (hunter_level - 1)


## Начислить опыт; возвращает новый уровень, если повышен, иначе 0.
func add_xp(amount: int) -> int:
	if amount <= 0:
		return 0
	hunter_xp += amount
	var leveled := 0
	while hunter_xp >= xp_to_next_level():
		hunter_xp -= xp_to_next_level()
		hunter_level += 1
		leveled = hunter_level
	if leveled > 0:
		save()
	return leveled


## Журнал охоты: добыча по видам, золотые — в трофеи.
func record_kill(species: String, is_golden: bool) -> void:
	if not SPECIES_KEYS.has(species):
		return
	var e: Dictionary = journal.get(species, {"kills": 0, "golden": 0})
	e["kills"] = int(e["kills"]) + 1
	if is_golden:
		e["golden"] = int(e["golden"]) + 1
		trophies.append({"species": species, "day": day, "golden": true})
	journal[species] = e
	save()
	stats["kills_" + species] = int(stats.get("kills_" + species, 0)) + 1


func weapon_tier(key: String) -> int:
	var per: Variant = weapon_upgrades.get(key, null)
	if per is Dictionary:
		return clampi(int((per as Dictionary).get("tier", 0)), 0, 2)
	return 0


## Улучшение оружия: тир 1 (уровень 2) и тир 2 (уровень 4).
func buy_weapon_upgrade(key: String) -> Dictionary:
	if not WEAPON_KEYS.has(key):
		return {"ok": false, "reason": "type"}
	var tier := weapon_tier(key)
	if tier >= 2:
		return {"ok": false, "reason": "max"}
	if hunter_level < int(WEAPON_UPGRADE_LEVELS[tier]):
		return {"ok": false, "reason": "level"}
	if not spend(int(WEAPON_UPGRADE_COSTS[tier])):
		return {"ok": false, "reason": "money"}
	weapon_upgrades[key] = {"tier": tier + 1}
	save()
	return {"ok": true, "reason": "", "tier": tier + 1}


## Завод работает быстрее с уровнем; выход +1 шт. со 2-го улучшения.
func factory_speed_mult() -> float:
	return 1.0 + 0.35 * float(factory_level)


func factory_yield_bonus() -> int:
	return 1 if factory_level >= 2 else 0


func buy_factory_upgrade() -> Dictionary:
	if not workshop_built:
		return {"ok": false, "reason": "nobuild"}
	if factory_level >= 2:
		return {"ok": false, "reason": "max"}
	if not spend(int(FACTORY_UPGRADE_COSTS[factory_level])):
		return {"ok": false, "reason": "money"}
	factory_level += 1
	save()
	village_changed.emit()
	return {"ok": true, "reason": "", "level": factory_level}


## Приманка — расходник (этап 2): ставится клавишей X, звери идут на запах.
## Прогресс ТЕКУЩЕГО задания старосты: {"cur","need","done"}.
func quest_progress() -> Dictionary:
	match quest_stage:
		0:
			var n := mini(int(stats.get("meat_sold", 0)), 10)
			return {"cur": n, "need": 10, "done": n >= 10}
		1:
			return {"cur": 1 if workshop_built else 0, "need": 1, "done": workshop_built}
		2:
			var ps := int(stats.get("sausage_sold", 0)) + int(stats.get("smoked_sold", 0)) + int(stats.get("dried_sold", 0)) + int(stats.get("stew_sold", 0))
			return {"cur": mini(ps, 5), "need": 5, "done": ps >= 5}
		3:
			var hc := hired_count()
			return {"cur": mini(hc, 2), "need": 2, "done": hc >= 2}
		4:
			var g := 0
			for k in journal.keys():
				g += int((journal[k] as Dictionary).get("golden", 0))
			return {"cur": mini(g, 1), "need": 1, "done": g >= 1}
		5:
			var gd := int(stats.get("giant_killed", 0))
			return {"cur": mini(gd, 1), "need": 1, "done": gd >= 1}
	return {"cur": 1, "need": 1, "done": true}


## Продвинуть цепочку, пока условия выполнены; награда деньгами.
## Возвращает {"advanced": bool, "reward": int, "stage": int}.
func check_quests() -> Dictionary:
	var reward := 0
	var advanced := false
	while quest_stage < QUEST_DEFS.size():
		var p: Dictionary = quest_progress()
		if not bool(p.get("done", false)):
			break
		reward += int(QUEST_DEFS[quest_stage]["reward"])
		quest_stage += 1
		advanced = true
	if advanced:
		money += reward
		save()
		money_changed.emit(money)
	return {"advanced": advanced, "reward": reward, "stage": quest_stage}


func buy_bait() -> Dictionary:
	if not spend(BAIT_PRICE):
		return {"ok": false, "reason": "money"}
	baits += 1
	save()
	return {"ok": true, "reason": "bait"}


## Засидка — складная ширма (этап 2): куплена один раз, ставится клавишей Z.
func buy_blind() -> Dictionary:
	if has_blind:
		return {"ok": false, "reason": "owned"}
	if not spend(BLIND_PRICE):
		return {"ok": false, "reason": "money"}
	has_blind = true
	save()
	return {"ok": true, "reason": "blind"}


func buy_dog() -> Dictionary:
	if has_dog:
		return {"ok": false, "reason": "owned"}
	if not spend(DOG_PRICE):
		return {"ok": false, "reason": "money"}
	has_dog = true
	save()
	return {"ok": true, "reason": ""}


## Дневные заказы: 3 случайных из шаблонов, пересоздаются при смене дня.
func ensure_orders() -> void:
	if orders_day == day and not orders.is_empty():
		return
	orders_day = day
	orders = []
	var pool := ORDER_TEMPLATES.duplicate()
	pool.shuffle()
	for i in mini(3, pool.size()):
		var t: Dictionary = pool[i]
		orders.append({"item": String(t["item"]), "count": int(t["count"]), "reward": int(t["reward"]), "done": false})
	save()


## Сдать заказ с номером index: списывает товар, платит награду и +12 опыта.
func fulfill_order(index: int) -> Dictionary:
	ensure_orders()
	if index < 0 or index >= orders.size():
		return {"ok": false, "reason": "index"}
	var o: Dictionary = orders[index]
	if bool(o.get("done", false)):
		return {"ok": false, "reason": "done"}
	var need := {String(o["item"]): int(o["count"])}
	if not has_items(need):
		return {"ok": false, "reason": "items"}
	take_items(need)
	o["done"] = true
	orders[index] = o
	var reward := int(o["reward"])
	add_money(reward)
	add_xp(12)
	save()
	return {"ok": true, "reason": "", "reward": reward, "xp": 12}
