class_name Forage
extends Node3D
## Сбор в лесу: 30 предметов на карте, автоподбор с 1.8 м (старый код sm/gr).
## Соль x2, ягоды x3, грибы x2, мёд x1 — веса спавна 4/3/2/1.
## Визуал — маленькие 3D-предметы без спрайтов; после подбора предмет
## сразу появляется в другом месте карты (как в оригинале).

signal got_item(item_name: String, amount: int)
signal warehouse_full

const TARGET_COUNT := 30
const PICKUP_RADIUS := 1.8
const TYPES := {
	"salt": {"name": "Соль", "amount": 2, "weight": 4, "color": Color(0.92, 0.92, 0.95)},
	"berries": {"name": "Ягоды", "amount": 3, "weight": 3, "color": Color(0.82, 0.29, 0.42)},
	"mushrooms": {"name": "Грибы", "amount": 2, "weight": 2, "color": Color(0.79, 0.64, 0.48)},
	"honey": {"name": "Мёд", "amount": 1, "weight": 1, "color": Color(0.95, 0.71, 0.20)},
}

var active: bool = false

var _player: Node3D
var _rng := RandomNumberGenerator.new()
var _items: Array[Node3D] = []
var _warn_cooldown: float = 0.0
var _time: float = 0.0


func setup(player: Node3D) -> void:
	_rng.seed = 20270101
	_player = player
	for i in TARGET_COUNT:
		_spawn()


func _weighted_key() -> String:
	var total := 0
	for k in TYPES.keys():
		total += int(TYPES[k]["weight"])
	var roll := _rng.randi_range(1, total)
	for k in TYPES.keys():
		roll -= int(TYPES[k]["weight"])
		if roll <= 0:
			return k
	return "salt"


func _random_spot() -> Vector3:
	for attempt in 16:
		var x := _rng.randf_range(-190.0, 190.0)
		var z := _rng.randf_range(-190.0, 190.0)
		if Vector2(x, z).distance_to(TerrainMath.VILLAGE_CENTER) < 21.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.FACTORY_POS) < 9.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.WAREHOUSE_POS) < 7.0:
			continue
		return TerrainMath.ground_pos(x, z)
	return TerrainMath.ground_pos(0.0, 10.0)


func _spawn() -> void:
	var key := _weighted_key()
	var root := Node3D.new()
	root.name = "Forage_" + key
	root.position = _random_spot() + Vector3(0, 0.05, 0)
	root.set_meta("key", key)
	root.set_meta("phase", _rng.randf_range(0.0, TAU))
	_build_visual(root, key)
	add_child(root)
	_items.append(root)


func _process(delta: float) -> void:
	_time += delta
	_warn_cooldown = maxf(0.0, _warn_cooldown - delta)
	# Лёгкое покачивание предметов (дешёвая анимация без скелетов).
	for item in _items:
		if is_instance_valid(item):
			item.rotation.y += delta * 0.6
			var phase := float(item.get_meta("phase", 0.0))
			item.position.y = item.get_meta("base_y", item.position.y) + sin(_time * 2.0 + phase) * 0.04
	if not active or _player == null or not is_instance_valid(_player):
		return
	var pp := _player.global_position
	for i in range(_items.size() - 1, -1, -1):
		var item := _items[i]
		if not is_instance_valid(item):
			_items.remove_at(i)
			continue
		var dx := item.global_position.x - pp.x
		var dz := item.global_position.z - pp.z
		if dx * dx + dz * dz > PICKUP_RADIUS * PICKUP_RADIUS:
			continue
		var key := String(item.get_meta("key", "salt"))
		var info: Dictionary = TYPES[key]
		var added := GameState.add_item(key, int(info["amount"]))
		if added <= 0:
			if _warn_cooldown <= 0.0:
				_warn_cooldown = 3.0
				warehouse_full.emit()
			continue
		got_item.emit(String(info["name"]), added)
		_items.remove_at(i)
		item.queue_free()
		_spawn()


func _mat(color: Color, rough: float = 0.85, emission_energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission_energy
	return m


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, scl: Vector3 = Vector3.ONE, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_visual(root: Node3D, key: String) -> void:
	var info: Dictionary = TYPES[key]
	var color: Color = info["color"]
	var base_y := 0.0
	match key:
		"salt":
			var sack := BoxMesh.new()
			sack.size = Vector3(0.42, 0.5, 0.34)
			_add_mesh(root, sack, _mat(color, 0.9), Vector3(0, 0.25, 0), Vector3.ONE, Vector3(0, 0.4, 0))
			var pile := SphereMesh.new()
			pile.radius = 0.16
			pile.height = 0.2
			pile.radial_segments = 10
			pile.rings = 6
			_add_mesh(root, pile, _mat(color.lightened(0.05), 1.0), Vector3(0, 0.52, 0))
		"berries":
			var bush := SphereMesh.new()
			bush.radius = 0.34
			bush.height = 0.6
			bush.radial_segments = 10
			bush.rings = 7
			_add_mesh(root, bush, _mat(Color(0.24, 0.38, 0.20), 1.0), Vector3(0, 0.30, 0))
			var berry_mesh := SphereMesh.new()
			berry_mesh.radius = 0.055
			berry_mesh.height = 0.11
			berry_mesh.radial_segments = 8
			berry_mesh.rings = 5
			var berry_mat := _mat(color, 0.45, 0.25)
			for k in 7:
				var ang := TAU * float(k) / 7.0
				var off := Vector3(cos(ang) * 0.30, 0.38 + 0.10 * sin(float(k) * 2.3), sin(ang) * 0.30)
				_add_mesh(root, berry_mesh, berry_mat, off)
		"mushrooms":
			var stem_mat := _mat(Color(0.88, 0.80, 0.66), 0.9)
			var cap_mat := _mat(color.darkened(0.15), 0.7)
			for k in 3:
				var off := Vector3(-0.18 + 0.18 * float(k), 0, 0.08 * sin(float(k) * 2.1))
				var s := 0.8 + 0.18 * float(k % 2)
				var stem := CylinderMesh.new()
				stem.top_radius = 0.045 * s
				stem.bottom_radius = 0.06 * s
				stem.height = 0.22 * s
				stem.radial_segments = 8
				_add_mesh(root, stem, stem_mat, off + Vector3(0, 0.11 * s, 0))
				var cap := SphereMesh.new()
				cap.radius = 0.13 * s
				cap.height = 0.16 * s
				cap.radial_segments = 12
				cap.rings = 7
				_add_mesh(root, cap, cap_mat, off + Vector3(0, 0.26 * s, 0), Vector3(1, 0.75, 1))
		_: # honey — горшочек
			var pot := CylinderMesh.new()
			pot.top_radius = 0.17
			pot.bottom_radius = 0.22
			pot.height = 0.36
			pot.radial_segments = 12
			_add_mesh(root, pot, _mat(color.darkened(0.25), 0.5), Vector3(0, 0.18, 0))
			var top := CylinderMesh.new()
			top.top_radius = 0.19
			top.bottom_radius = 0.19
			top.height = 0.07
			top.radial_segments = 12
			_add_mesh(root, top, _mat(color, 0.35, 0.2), Vector3(0, 0.40, 0))
	root.set_meta("base_y", root.position.y)


	