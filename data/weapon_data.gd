class_name WeaponData
extends Resource
## Параметры оружия. Цифры взяты из старого Three.js кода (Ft).
## ВНИМАНИЕ: по старому коду ammo_price — цена за ПАЧКУ (ammoPack патронов),
## а не за штуку: покупка вида «+12 патронов (4$)» для винтовки.

@export var key: String = "rifle"
@export var display_name: String = "Винтовка"
@export var damage: int = 1
@export var range_m: float = 150.0
## Пауза между выстрелами, с.
@export var fire_interval: float = 0.42
## Разброс направления (как в старом коде: добавка к вектору направления).
@export var spread: float = 0.012
@export var pellets: int = 1
@export var price: int = 0
## Цена за пачку патронов, $.
@export var ammo_price: int = 4
## Патронов в пачке.
@export var ammo_pack: int = 12
## Патронов в магазине (ночная доработка, блок 3). Старые .tres без этих
## полей подхватят значения по умолчанию — поэтому .tres тоже обновлены.
@export var mag_size: int = 12
## Время перезарядки, с.
@export var reload_time: float = 1.6
@export var start_ammo: int = 30

## Запасной вариант, если .tres не загрузился (см. weapon.gd).
static func create_default(p_key: String) -> WeaponData:
	var d := WeaponData.new()
	match p_key:
		"shotgun":
			d.key = "shotgun"
			d.display_name = "Дробовик"
			d.damage = 1
			d.range_m = 55.0
			d.fire_interval = 0.85
			d.spread = 0.09
			d.pellets = 7
			d.price = 650
			d.ammo_price = 7
			d.ammo_pack = 10
			d.start_ammo = 0
			d.mag_size = 6
			d.reload_time = 2.4
		"sniper":
			d.key = "sniper"
			d.display_name = "Снайпер"
			d.damage = 5
			d.range_m = 340.0
			d.fire_interval = 1.1
			d.spread = 0.0
			d.pellets = 1
			d.price = 1700
			d.ammo_price = 18
			d.ammo_pack = 6
			d.start_ammo = 0
			d.mag_size = 5
			d.reload_time = 2.6
		_: # rifle
			d.key = "rifle"
			d.display_name = "Винтовка"
			d.damage = 1
			d.range_m = 150.0
			d.fire_interval = 0.42
			d.spread = 0.012
			d.pellets = 1
			d.price = 0
			d.ammo_price = 4
			d.ammo_pack = 12
			d.start_ammo = 30
			d.mag_size = 12
			d.reload_time = 1.6
	return d
