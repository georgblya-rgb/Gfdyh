class_name Workforce
extends Node
## Завод + рабочие + зарплаты (логика из старого Three.js кода:
## Workshop im/rm). Цифры — в GameState (RECIPES_DATA / WORKER_DATA).
## tick() вызывается каждый кадр из main; simulate_offline() крутит
## ту же логику по 1 секунде для офлайн-прогресса (не больше 2 часов).

signal event(text: String)
signal job_finished(recipe_key: String, count: int)
signal job_blocked_changed(blocked: bool)

const SELLER_GOODS: Array[String] = ["sausage", "smoked", "dried", "honey", "stew"]

var blocked: bool = false
var unpaid: bool = false

var _hunter_timer: float = 0.0
var _seller_timer: float = 0.0
var _full_cooldown: float = 0.0
var _prev_clock: float = 0.0
var _jobs_done_total: int = 0


func _ready() -> void:
	_prev_clock = GameState.day_clock


func reset_runtime() -> void:
	_hunter_timer = 0.0
	_seller_timer = 0.0
	_full_cooldown = 0.0
	unpaid = false
	blocked = false
	_prev_clock = GameState.day_clock


## Ручной запуск рецепта (кнопка в UI деревни). Возвращает {ok, reason}.
func start_recipe(key: String) -> Dictionary:
	if not GameState.RECIPES_DATA.has(key):
		return {"ok": false, "reason": "recipe"}
	if not GameState.workshop_built:
		return {"ok": false, "reason": "nobuild"}
	if not GameState.job.is_empty():
		return {"ok": false, "reason": "busy"}
	var recipe: Dictionary = GameState.RECIPES_DATA[key]
	if not GameState.has_items(recipe["in"]):
		return {"ok": false, "reason": "items"}
	blocked = false
	job_blocked_changed.emit(false)
	GameState.take_items(recipe["in"])
	GameState.job = {"key": key, "left": float(recipe["time"]) / GameState.factory_speed_mult()} ## блок 4: ускорение завода
	GameState.save()
	return {"ok": true, "reason": ""}


func tick(delta: float) -> void:
	# День кончился (часы перемотались) -> зарплата.
	if GameState.day_clock < _prev_clock - 0.001:
		_pay_wages()
	_prev_clock = GameState.day_clock

	if _full_cooldown > 0.0:
		_full_cooldown -= delta

	_tick_factory(delta)

	if unpaid or GameState.hired_count() == 0:
		return

	# Охотник: +1 мясо за каждые 45 с на каждого охотника.
	if int(GameState.workers.get("hunter", 0)) > 0:
		_hunter_timer += delta
		var w: Dictionary = GameState.WORKER_DATA["hunter"]
		while _hunter_timer >= float(w["interval"]):
			_hunter_timer -= float(w["interval"])
			var amount := int(GameState.workers["hunter"]) * int(w.get("amount", 1))
			var added := GameState.add_item("meat", amount)
			if added < amount and _full_cooldown <= 0.0:
				_full_cooldown = 60.0
				event.emit("Склад полон: охотники не могут сдать мясо. Продайте товар или улучшите склад")
	else:
		_hunter_timer = 0.0

	# Мясник: сам запускает выбранный рецепт.
	if int(GameState.workers.get("butcher", 0)) > 0 and GameState.workshop_built and GameState.job.is_empty():
		var key := GameState.auto_recipe
		var recipe: Dictionary = GameState.RECIPES_DATA.get(key, {})
		if not recipe.is_empty() and GameState.has_items(recipe["in"]):
			start_recipe(key)

	# Продавец: каждые 30 с продаёт готовые товары и мёд.
	if int(GameState.workers.get("seller", 0)) > 0:
		_seller_timer += delta
		var sw: Dictionary = GameState.WORKER_DATA["seller"]
		if _seller_timer >= float(sw["interval"]):
			_seller_timer = 0.0
			for goods in SELLER_GOODS:
				var have := int(GameState.stock.get(goods, 0))
				if have > 0:
					GameState.sell_item(goods, have)
	else:
		_seller_timer = 0.0


func _tick_factory(delta: float) -> void:
	if GameState.job.is_empty():
		if blocked:
			blocked = false
			job_blocked_changed.emit(false)
		return
	var left := float(GameState.job.get("left", 0.0)) - delta
	if left > 0.0:
		GameState.job["left"] = left
		return
	GameState.job["left"] = 0.0
	var key := String(GameState.job.get("key", "sausage"))
	var recipe: Dictionary = GameState.RECIPES_DATA.get(key, {})
	if recipe.is_empty():
		GameState.job = {}
		GameState.save()
		return
	var yield_count := int(recipe["yield"]) + GameState.factory_yield_bonus() ## блок 4: +1 шт. с улучшения
	if GameState.free_space() < yield_count:
		if not blocked:
			blocked = true
			job_blocked_changed.emit(true)
			event.emit("Склад полон: завод ждёт, пока вы продадите товар")
		return
	if blocked:
		blocked = false
		job_blocked_changed.emit(false)
	GameState.add_item(key, yield_count)
	GameState.job = {}
	GameState.save()
	_jobs_done_total += 1
	job_finished.emit(key, yield_count)


func _pay_wages() -> void:
	var total := GameState.wages_per_day()
	if total <= 0:
		unpaid = false
		return
	if GameState.spend(total):
		unpaid = false
	else:
		if not unpaid:
			event.emit("Не хватило денег на зарплату — рабочие стоят")
		unpaid = true


## Офлайн-прогресс: симуляция по секундам, не больше 2 часов (как в старом коде).
## Сейвы на время симуляции глушит вызывающий (GameState.suppress_saves).
func simulate_offline(seconds: int) -> Dictionary:
	var secs := clampi(seconds, 0, 7200)
	var money0 := GameState.money
	var meat0 := int(GameState.stock.get("meat", 0))
	var jobs0 := _jobs_done_total
	for i in secs:
		GameState.day_clock += 1.0
		if GameState.day_clock >= GameState.DAY_LENGTH:
			GameState.day_clock -= GameState.DAY_LENGTH
			GameState.day += 1
		tick(1.0)
	return {
		"seconds": secs,
		"money": GameState.money - money0,
		"meat": int(GameState.stock.get("meat", 0)) - meat0,
		"jobs_done": _jobs_done_total - jobs0,
		"unpaid": unpaid,
	}
