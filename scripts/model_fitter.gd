class_name ModelFitter
extends RefCounted
## Общие помощники для внешних .glb: посчитать общий AABB сцены,
## подогнать масштаб по высоте/длине и собрать части меша для MultiMesh.
## Все функции локальные (без дерева сцены), поэтому работают сразу после
## instantiate() любой импортированной модели.

static func load_scene(path: String) -> Node:
	if not ResourceLoader.exists(path):
		return null
	var res := ResourceLoader.load(path) as PackedScene
	if res == null:
		return null
	return res.instantiate()


static func combined_aabb(root: Node) -> AABB:
	# bag — массив-контейнер [AABB, has_any]: лямбды в GDScript захватывают
	# локальные примитивы по значению, поэтому аккумуляцию ведём через массив.
	var bag: Array = [AABB(), false]
	_walk_aabb(root, Transform3D.IDENTITY, bag)
	if not bool(bag[1]):
		return AABB(Vector3.ZERO, Vector3.ONE)
	return bag[0] as AABB


static func _walk_aabb(node: Node, acc: Transform3D, bag: Array) -> void:
	var total := acc
	if node is Node3D:
		total = acc * (node as Node3D).transform
	if node is MeshInstance3D:
		var a := total * (node as MeshInstance3D).get_aabb()
		if bool(bag[1]):
			bag[0] = (bag[0] as AABB).merge(a)
		else:
			bag[0] = a
			bag[1] = true
	for child in node.get_children():
		_walk_aabb(child, total, bag)


static func _walk(node: Node, acc: Transform3D, visit: Callable) -> void:
	var total := acc
	if node is Node3D:
		total = acc * (node as Node3D).transform
	if node is MeshInstance3D:
		visit.call(total, node as MeshInstance3D)
	for child in node.get_children():
		_walk(child, total, visit)


## Части сцены для MultiMesh: [{mesh, transform_relative_to_root}].
static func collect_mesh_parts(root: Node) -> Array:
	var parts: Array = []
	_walk(root, Transform3D.IDENTITY, func(total: Transform3D, mi: MeshInstance3D) -> void:
		if mi.mesh != null:
			parts.append({"mesh": mi.mesh, "transform": total})
	)
	return parts


## Масштаб по высоте: нижняя грань на y=0, центр XZ в нуле.
## Возвращает применённый масштаб (0, если модель пустая).
static func fit_height(inst: Node3D, target_height: float) -> float:
	if inst == null or target_height <= 0.0:
		return 0.0
	var aabb := combined_aabb(inst)
	if aabb.size.y <= 0.001:
		return 0.0
	var s := target_height / aabb.size.y
	inst.scale = Vector3.ONE * s
	var center := aabb.get_center()
	inst.position = Vector3(-center.x * s, -aabb.position.y * s, -center.z * s)
	return s


## Масштаб по максимальному горизонтальному габариту (дома).
static func fit_max_horizontal(inst: Node3D, target_max: float) -> float:
	if inst == null or target_max <= 0.0:
		return 0.0
	var aabb := combined_aabb(inst)
	var m := maxf(aabb.size.x, aabb.size.z)
	if m <= 0.001:
		return 0.0
	var s := target_max / m
	inst.scale = Vector3.ONE * s
	var center := aabb.get_center()
	inst.position = Vector3(-center.x * s, -aabb.position.y * s, -center.z * s)
	return s


## Отключает тени всей сцене (для viewmodel оружия).
static func disable_shadows(root: Node) -> void:
	if root is GeometryInstance3D:
		(root as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in root.get_children():
		disable_shadows(child)
