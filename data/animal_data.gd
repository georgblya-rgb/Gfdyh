class_name AnimalData
extends Resource
## Параметры животного. Цифры взяты из старого Three.js кода (El):
## health / speed / flee (дистанция реакции) / contact / meat / weight.
## Редактируются в инспекторе (.tres в папке data/animals).

@export var key: String = "deer"
@export var display_name: String = "Олень"
@export var health: int = 2
@export var speed: float = 5.5
## Дистанция, с которой животное замечает игрока (м).
@export var reaction_distance: float = 14.0
## Урон в секунду при контакте (0 — мирное животное).
@export var contact_damage: float = 0.0
## Сколько мяса даёт на склад после добычи.
@export var meat_amount: int = 4
## Вес случайного выбора при спавне.
@export var spawn_weight: int = 3
@export var aggressive: bool = false

## Запасной вариант, если .tres не загрузился (см. animal.gd).
static func create_default(p_key: String) -> AnimalData:
	var d := AnimalData.new()
	match p_key:
		"rabbit":
			d.key = "rabbit"
			d.display_name = "Заяц"
			d.health = 1
			d.speed = 8.0
			d.reaction_distance = 18.0
			d.contact_damage = 0.0
			d.meat_amount = 1
			d.spawn_weight = 5
			d.aggressive = false
		"boar":
			d.key = "boar"
			d.display_name = "Кабан"
			d.health = 3
			d.speed = 6.5
			d.reaction_distance = 12.0
			d.contact_damage = 14.0
			d.meat_amount = 6
			d.spawn_weight = 2
			d.aggressive = true
		"bear":
			d.key = "bear"
			d.display_name = "Медведь"
			d.health = 5
			d.speed = 4.0
			d.reaction_distance = 10.0
			d.contact_damage = 22.0
			d.meat_amount = 14
			d.spawn_weight = 1
			d.aggressive = true
		_: # deer
			d.key = "deer"
			d.display_name = "Олень"
			d.health = 2
			d.speed = 5.5
			d.reaction_distance = 14.0
			d.contact_damage = 0.0
			d.meat_amount = 4
			d.spawn_weight = 3
			d.aggressive = false
	
		"stag":
			d.key = "stag"
			d.display_name = "Олень (самец)"
			d.health = 3
			d.speed = 6.0
			d.reaction_distance = 15.0
			d.contact_damage = 0.0
			d.meat_amount = 5
			d.spawn_weight = 2
			d.aggressive = false
		"fox":
			d.key = "fox"
			d.display_name = "Лиса"
			d.health = 2
			d.speed = 7.5
			d.reaction_distance = 20.0
			d.contact_damage = 0.0
			d.meat_amount = 2
			d.spawn_weight = 3
			d.aggressive = false
		"horse":
			d.key = "horse"
			d.display_name = "Лошадь"
			d.health = 4
			d.speed = 7.0
			d.reaction_distance = 14.0
			d.contact_damage = 0.0
			d.meat_amount = 6
			d.spawn_weight = 1
			d.aggressive = false
		"bull":
			d.key = "bull"
			d.display_name = "Бык"
			d.health = 5
			d.speed = 5.0
			d.reaction_distance = 11.0
			d.contact_damage = 16.0
			d.meat_amount = 8
			d.spawn_weight = 1
			d.aggressive = true
		"wolf":
			d.key = "wolf"
			d.display_name = "Волк"
			d.health = 3
			d.speed = 7.0
			d.reaction_distance = 18.0
			d.contact_damage = 12.0
			d.meat_amount = 3
			d.spawn_weight = 2
			d.aggressive = true
		"snow_leopard":
			d.key = "snow_leopard"
			d.display_name = "Снежный барс"
			d.health = 4
			d.speed = 7.5
			d.reaction_distance = 16.0
			d.contact_damage = 18.0
			d.meat_amount = 5
			d.spawn_weight = 1
			d.aggressive = true
		"otter":
			d.key = "otter"
			d.display_name = "Выдра"
			d.health = 1
			d.speed = 5.0
			d.reaction_distance = 12.0
			d.contact_damage = 0.0
			d.meat_amount = 2
			d.spawn_weight = 2
			d.aggressive = false
	return d
