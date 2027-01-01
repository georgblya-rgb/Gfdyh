class_name VillageWorld
extends Node3D
## Мир деревни: магазин в центре (0,-55), 6 участков по кругу r=17,
## склад, завод (-14,-84) и фигуры нанятых рабочих. Перестраивается
## по GameState вызовом refresh() после каждой постройки/найма.
## Дома — настоящие Kenney sample-house .glb (CC0) с автоподгонкой
## размера; если файла нет — процедурные дома по уровням, как в старом коде.

const SHOP_POS := Vector2(0.0, -55.0)
const PLOT_RADIUS := 17.0
const PLOT_COUNT := 6

var _built: Node3D
var _rng := RandomNumberGenerator.new()


static func plot_position(index: int) -> Vector2:
	var ang := float(index) / float(PLOT_COUNT) * TAU + PI * 0.5
	return SHOP_POS + Vector2(cos(ang), sin(ang)) * PLOT_RADIUS


static func plot_id(index: int) -> String:
	return "p%d" % (index + 1)


func build_all() -> void:
	_rng.seed = 777
	refresh()


func refresh() -> void:
	if _built != null and is_instance_valid(_built):
		_built.queue_free()
	_built = Node3D.new()
	_built.name = "VillageBuilt"
	add_child(_built)
	_build_shop()
	_build_warehouse()
	for i in PLOT_COUNT:
		_build_plot(i)
	_build_factory_site()
	_build_workers()


# ------------------------------------------------------------------ помощники

func _ground(x: float, z: float) -> Vector3:
	return TerrainMath.ground_pos(x, z)


func _tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	return null


func _std(color: Color, rough: float = 0.95, tex: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if tex != null:
		m.albedo_texture = tex
	m.albedo_color = color
	m.roughness = rough
	m.texture_repeat = BaseMaterial3D.TEXTURE_REPEAT_ENABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _sign(parent: Node3D, text: String, pos: Vector3, size: float = 0.012, color := Color(0.545, 0.831, 0.314)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = size
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	parent.add_child(l)
	return l


func _collision(parent: Node3D, pos: Vector3, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	cs.shape = cyl
	cs.position = pos + Vector3(0, height * 0.5, 0)
	body.add_child(cs)
	parent.add_child(body)


func _roof(parent: Node3D, w: float, d: float, y: float, mat: Material) -> void:
	var roof := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(w * 1.15, 1.4, d * 1.12)
	prism.left_to_right = 0.5
	roof.mesh = prism
	roof.material_override = mat
	roof.position = Vector3(0, y + 0.7, 0)
	parent.add_child(roof)


# ------------------------------------------------------------------ магазин

func _build_shop() -> void:
	var root := Node3D.new()
	root.name = "Shop"
	root.position = _ground(SHOP_POS.x, SHOP_POS.y)
	_built.add_child(root)
	var placed := _try_house_model(root, "house_c", 9.0)
	if not placed:
		var wood := _std(Color(0.95, 0.90, 0.85), 0.9, _tex("res://assets/textures/wood.png"))
		var dark := _std(Color(0.32, 0.24, 0.16), 0.9)
		_add_box(root, Vector3(6.4, 3.0, 5.2), Vector3(0, 1.5, 0), wood)
		_roof(root, 6.4, 5.2, 3.0, dark)
		_add_box(root, Vector3(1.0, 1.9, 0.12), Vector3(0, 0.95, 2.62), dark)
		_add_box(root, Vector3(1.3, 1.1, 0.12), Vector3(-1.9, 1.7, 2.62), _std(Color(0.98, 0.90, 0.65), 0.4))
		_add_box(root, Vector3(1.3, 1.1, 0.12), Vector3(1.9, 1.7, 2.62), _std(Color(0.98, 0.90, 0.65), 0.4))
	_sign(root, "МАГАЗИН", Vector3(0, 5.4, 0))
	_collision(root, Vector3.ZERO, 3.4, 3.4)


# ------------------------------------------------------------------- склад

func _build_warehouse() -> void:
	var root := Node3D.new()
	root.name = "Warehouse"
	root.position = _ground(TerrainMath.WAREHOUSE_POS.x, TerrainMath.WAREHOUSE_POS.y)
	root.rotation.y = -0.5
	_built.add_child(root)
	var wood := _std(Color(0.88, 0.80, 0.68), 0.9, _tex("res://assets/textures/wood.png"))
	var dark := _std(Color(0.26, 0.20, 0.14), 0.9)
	_add_box(root, Vector3(7.5, 3.4, 5.5), Vector3(0, 1.7, 0), wood)
	_roof(root, 7.5, 5.5, 3.4, dark)
	_add_box(root, Vector3(2.2, 2.4, 0.14), Vector3(0, 1.2, 2.78), dark)
	# Ящики у входа.
	var crate_mat := _std(Color(0.95, 0.88, 0.78), 0.9, _tex("res://assets/textures/wood.png"))
	_add_box(root, Vector3(0.8, 0.8, 0.8), Vector3(2.6, 0.4, 3.2), crate_mat, Vector3(0, 0.4, 0))
	_add_box(root, Vector3(0.65, 0.65, 0.65), Vector3(3.3, 0.33, 2.6), crate_mat, Vector3(0, -0.3, 0))
	_sign(root, "СКЛАД", Vector3(0, 5.6, 0), 0.012, Color(0.878, 0.643, 0.294))
	_collision(root, Vector3.ZERO, 4.4, 3.6)


# ----------------------------------------------------------------- участки

func _build_plot(index: int) -> void:
	var xz := plot_position(index)
	var root := Node3D.new()
	root.name = "Plot_" + plot_id(index)
	root.position = _ground(xz.x, xz.y)
	_built.add_child(root)
	var lvl := int(GameState.village.get(plot_id(index), 0))
	var dir_to_center := (SHOP_POS - xz).normalized()
	var yaw := atan2(dir_to_center.x, dir_to_center.y)
	root.rotation.y = yaw

	var disc_mat := _std(Color(0.72, 0.64, 0.48) if lvl == 0 else Color(0.45, 0.62, 0.34), 1.0)
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.4
	cyl.bottom_radius = 3.4
	cyl.height = 0.08
	cyl.radial_segments = 24
	disc.mesh = cyl
	disc.material_override = disc_mat
	disc.position = Vector3(0, 0.04, 0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)

	if lvl <= 0:
		_sign(root, "Участок %d" % (index + 1), Vector3(0, 1.6, 0), 0.009, Color(0.85, 0.88, 0.82))
		return

	var model_keys := ["house_a", "house_b", "house_c"]
	var target := 5.5 + float(lvl - 1) * 1.5
	var placed := _try_house_model(root, model_keys[clampi(lvl - 1, 0, 2)], target)
	if not placed:
		_build_procedural_house(root, lvl)
	var info: Dictionary = GameState.HOUSE_TYPES[lvl - 1]
	_sign(root, String(info["name"]).to_upper(), Vector3(0, 3.6 + float(lvl) * 0.7, 0), 0.010)
	_collision(root, Vector3.ZERO, 2.4 + float(lvl) * 0.5, 3.2)


func _try_house_model(root: Node3D, key_name: String, target_max: float) -> bool:
	var inst := ModelFitter.load_scene("res://assets/models/buildings/%s.glb" % key_name)
	if inst == null or not (inst is Node3D):
		return false
	var node3d := inst as Node3D
	root.add_child(node3d)
	if ModelFitter.fit_max_horizontal(node3d, target_max) <= 0.0:
		root.remove_child(node3d)
		node3d.queue_free()
		return false
	# Дверная сторона модели смотрит в +Z: участок повёрнут к центру деревни.
	return true


func _build_procedural_house(root: Node3D, lvl: int) -> void:
	var walls: Array[Color] = [Color(0.54, 0.35, 0.22), Color(0.67, 0.50, 0.34), Color(0.78, 0.65, 0.50)]
	var s := 3.4 + float(lvl - 1) * 0.8
	var h := 2.2 + float(lvl - 1) * 0.5
	var wall_mat := _std(walls[clampi(lvl - 1, 0, 2)], 0.9)
	var roof_mat := _std(Color(0.36, 0.26, 0.18), 0.85)
	_add_box(root, Vector3(s, h, s), Vector3(0, h * 0.5, 0), wall_mat)
	_roof(root, s, s, h, roof_mat)
	_add_box(root, Vector3(0.8, 1.3, 0.1), Vector3(0, 0.65, s * 0.5 + 0.03), _std(Color(0.30, 0.22, 0.14), 0.9))
	if lvl >= 2:
		_add_box(root, Vector3(0.5, 1.1, 0.5), Vector3(s * 0.28, h + 1.2, 0), _std(Color(0.55, 0.52, 0.50), 0.95))


# ------------------------------------------------------------------- завод

func _build_factory_site() -> void:
	var root := Node3D.new()
	root.name = "FactorySite"
	root.position = _ground(TerrainMath.FACTORY_POS.x, TerrainMath.FACTORY_POS.y)
	root.rotation.y = 0.35
	_built.add_child(root)
	if not GameState.workshop_built:
		var post_mat := _std(Color(0.45, 0.34, 0.22), 0.95, _tex("res://assets/textures/bark.png"))
		_add_box(root, Vector3(0.18, 2.2, 0.18), Vector3(-1.4, 1.1, 0), post_mat)
		_add_box(root, Vector3(0.18, 2.2, 0.18), Vector3(1.4, 1.1, 0), post_mat)
		_add_box(root, Vector3(3.2, 0.9, 0.10), Vector3(0, 1.6, 0), _std(Color(0.92, 0.86, 0.70), 0.9))
		_sign(root, "ЗАВОД · %d$" % GameState.WORKSHOP_PRICE, Vector3(0, 2.9, 0), 0.011, Color(0.95, 0.75, 0.40))
		return
	var wall := _std(Color(0.52, 0.48, 0.44), 0.85)
	var roof_mat := _std(Color(0.30, 0.28, 0.27), 0.85)
	_add_box(root, Vector3(10.0, 4.5, 7.0), Vector3(0, 2.25, 0), wall)
	_add_box(root, Vector3(10.8, 0.5, 7.8), Vector3(0, 4.7, 0), roof_mat)
	var chim := CylinderMesh.new()
	chim.top_radius = 0.45
	chim.bottom_radius = 0.55
	chim.height = 2.6
	chim.radial_segments = 12
	var chim_mi := MeshInstance3D.new()
	chim_mi.mesh = chim
	chim_mi.material_override = _std(Color(0.45, 0.32, 0.28), 0.9)
	chim_mi.position = Vector3(2.8, 6.1, -1.6)
	root.add_child(chim_mi)
	_add_box(root, Vector3(2.4, 2.8, 0.14), Vector3(-1.5, 1.4, 3.52), _std(Color(0.25, 0.24, 0.24), 0.8))
	_sign(root, "ЗАВОД", Vector3(0, 6.4, 0), 0.014, Color(0.878, 0.643, 0.294))
	_collision(root, Vector3.ZERO, 5.6, 4.6)


# ------------------------------------------------------------------ рабочие

func _build_workers() -> void:
	var roles := [
		{"key": "hunter", "label": "Охотник", "color": Color(0.30, 0.48, 0.24), "anchor": TerrainMath.WAREHOUSE_POS, "off": Vector3(5.5, 0, 3.5)},
		{"key": "butcher", "label": "Мясник", "color": Color(0.62, 0.30, 0.22), "anchor": TerrainMath.FACTORY_POS, "off": Vector3(6.5, 0, 4.0)},
		{"key": "seller", "label": "Продавец", "color": Color(0.28, 0.42, 0.62), "anchor": SHOP_POS, "off": Vector3(4.6, 0, 3.2)},
	]
	for role in roles:
		var count := int(GameState.workers.get(role["key"], 0))
		var anchor: Vector2 = role["anchor"]
		var off: Vector3 = role["off"]
		for i in count:
			var p := anchor + Vector2(off.x + float(i) * 1.3, off.z + 0.4 * float(i % 2))
			_build_worker_figure(
				TerrainMath.ground_pos(p.x, p.y),
				String(role["label"]),
				role["color"]
			)


func _build_worker_figure(pos: Vector3, label_text: String, color: Color) -> void:
	var root := Node3D.new()
	root.name = "Worker"
	root.position = pos
	root.rotation.y = _rng.randf_range(0.0, TAU)
	_built.add_child(root)
	var body_mat := _std(color.darkened(0.15), 0.9)
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.26
	cap.height = 1.25
	cap.radial_segments = 10
	body.mesh = cap
	body.material_override = body_mat
	body.position = Vector3(0, 0.85, 0)
	root.add_child(body)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.19
	sph.height = 0.38
	sph.radial_segments = 10
	sph.rings = 7
	head.mesh = sph
	head.material_override = _std(Color(0.85, 0.66, 0.52), 0.7)
	head.position = Vector3(0, 1.68, 0)
	root.add_child(head)
	var hat := MeshInstance3D.new()
	var hat_mesh := CylinderMesh.new()
	hat_mesh.top_radius = 0.24
	hat_mesh.bottom_radius = 0.26
	hat_mesh.height = 0.12
	hat_mesh.radial_segments = 12
	hat.mesh = hat_mesh
	hat.material_override = _std(color.lightened(0.25), 0.9)
	hat.position = Vector3(0, 1.84, 0)
	root.add_child(hat)
	var l := _sign(root, label_text, Vector3(0, 2.25, 0), 0.007, Color(0.92, 0.94, 0.90))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
