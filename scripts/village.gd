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
## --- блок 2: фонари, патрули рабочих
var _lantern_lights: Array = []
var _lantern_heads: Array = []
var _glass_mat: StandardMaterial3D
var _agents: Array = [] ## {node, home, target, phase}
var _time: float = 0.0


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
	_lantern_lights.clear()
	_lantern_heads.clear()
	_agents.clear()
	_build_shop()
	_build_warehouse()
	for i in PLOT_COUNT:
		_build_plot(i)
	_build_factory_site()
	_build_fences()
	_build_lanterns()
	_build_workers()
	_build_growth()


## Ночь: фонари светят. Рабочие патрулируют у своих точек (блок 2).
func _process(delta: float) -> void:
	_time += delta
	var phase := clampf(GameState.day_clock / GameState.DAY_LENGTH, 0.0, 1.0)
	var night := 1.0 - smoothstep(-0.06, 0.28, sin(phase * TAU))
	for l in _lantern_lights:
		if l is OmniLight3D and is_instance_valid(l):
			(l as OmniLight3D).light_energy = 2.3 * night * (1.0 + 0.05 * sin(_time * 7.0 + float((l as Node).get_index())))
	for m in _lantern_heads:
		if m is StandardMaterial3D:
			(m as StandardMaterial3D).emission_energy_multiplier = 0.25 + 2.2 * night
	if _glass_mat != null:
		_glass_mat.emission_energy_multiplier = 0.04 + 1.5 * night
	_update_agents(delta)
	if _sign_labels.is_empty():
		_collect_labels(self)
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var cp := cam.global_position
		for l in _sign_labels:
			if is_instance_valid(l):
				l.visible = cp.distance_squared_to(l.global_position) < 900.0


func _update_agents(delta: float) -> void:
	for a in _agents:
		var node: Node3D = a["node"]
		if node == null or not is_instance_valid(node):
			continue
		var home: Vector3 = a["home"]
		var target: Vector3 = a["target"]
		var to := target - node.global_position
		to.y = 0.0
		var d := to.length()
		if d < 0.6:
			var away := Vector3(_rng.randf_range(-1.0, 1.0), 0, _rng.randf_range(-1.0, 1.0))
			if away.length() < 0.01:
				away = Vector3.RIGHT
			var nt: Vector3 = home + away.normalized() * _rng.randf_range(2.5, 7.0)
			nt.y = TerrainMath.height_at(nt.x, nt.z)
			a["target"] = nt
			continue
		var dir := to / d
		node.global_position += dir * delta * 1.35
		node.global_position.y = TerrainMath.height_at(node.global_position.x, node.global_position.z)
		node.rotation.y = lerp_angle(node.rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-delta * 6.0))
		var ph: float = float(a["phase"]) + delta * 7.0
		a["phase"] = ph
		node.position.y = node.global_position.y + absf(sin(ph)) * 0.05
		node.rotation.z = sin(ph) * 0.05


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
	m.set("texture_repeat", 1)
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


var _sign_labels: Array[Label3D] = []


func _collect_labels(n: Node) -> void:
	for c in n.get_children():
		if c is Label3D:
			_sign_labels.append(c as Label3D)
		_collect_labels(c)


## Общее стекло окон: тёмное днём, тёплая эмиссия ночью (см. _process).
func _glass() -> StandardMaterial3D:
	if _glass_mat == null:
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.albedo_color = Color(0.13, 0.18, 0.22)
		_glass_mat.roughness = 0.28
		_glass_mat.metallic = 0.15
		_glass_mat.emission_enabled = true
		_glass_mat.emission = Color(1.0, 0.72, 0.38)
		_glass_mat.emission_energy_multiplier = 0.04
	return _glass_mat


func _window_box(parent: Node3D, pos: Vector3) -> void:
	var w := _add_box(parent, Vector3(0.66, 0.92, 0.10), pos, _glass())
	w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _sign(parent: Node3D, text: String, pos: Vector3, size: float = 0.012, color := Color(0.545, 0.831, 0.314)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = size * 0.55 # этап 1: подписи мельче, видны только вблизи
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
		_add_box(root, Vector3(1.3, 1.1, 0.12), Vector3(-1.9, 1.7, 2.62), _glass())
		_add_box(root, Vector3(1.3, 1.1, 0.12), Vector3(1.9, 1.7, 2.62), _glass())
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
	_repaint_house(node3d)
	_add_model_windows(root, node3d)
	# Дверная сторона модели смотрит в +Z: участок повёрнут к центру деревни.
	return true


## Дома-модели Kenney идут одним мешем с colormap-текстурой, которой нет в
## репозитории, — без неё дома белые. Если у всех поверхностей материала нет
## текстуры и цвет ~белый, пересобираем меш с делением треугольников на
## стены (wood) и крышу (shingle) по высоте. Текстурированные модели не трогаем.
func _repaint_house(node3d: Node3D) -> void:
	var mis: Array[MeshInstance3D] = []
	_collect_mis(node3d, mis)
	for mi in mis:
		if mi.mesh == null or not (mi.mesh is ArrayMesh):
			continue
		var blank := true
		for si in mi.mesh.get_surface_count():
			if not _is_blank_mat(mi.mesh.surface_get_material(si)):
				blank = false
		if mi.material_override != null and not _is_blank_mat(mi.material_override):
			blank = false
		if not blank:
			continue
		var painted := _split_house_mesh(mi.mesh as ArrayMesh)
		if painted != null:
			mi.mesh = painted


func _collect_mis(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n as MeshInstance3D)
	for c in n.get_children():
		_collect_mis(c, out)


func _is_blank_mat(m: Material) -> bool:
	if m == null:
		return true
	if m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		if sm.albedo_texture != null:
			return false
		var c := sm.albedo_color
		return c.r > 0.93 and c.g > 0.93 and c.b > 0.93
	return false


func _split_house_mesh(am: ArrayMesh) -> ArrayMesh:
	var arrays: Array = am.surface_get_arrays(0)
	if arrays.is_empty():
		return null
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	# Отсутствующие атрибуты в surface arrays лежат как null — типизированные
	# Packed-переменные null не принимают, поэтому берём через проверку.
	var normals := PackedVector3Array()
	if arrays[Mesh.ARRAY_NORMAL] != null:
		normals = arrays[Mesh.ARRAY_NORMAL]
	var uvs := PackedVector2Array()
	if arrays[Mesh.ARRAY_TEX_UV] != null:
		uvs = arrays[Mesh.ARRAY_TEX_UV]
	var colors := PackedColorArray()
	if arrays[Mesh.ARRAY_COLOR] != null:
		colors = arrays[Mesh.ARRAY_COLOR]
	var idxs := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		idxs = arrays[Mesh.ARRAY_INDEX]
	if verts.is_empty() or normals.is_empty() or uvs.is_empty():
		return null
	var mn := verts[0]
	var mx := verts[0]
	for v in verts:
		mn = mn.min(v)
		mx = mx.max(v)
	var roof_y := mn.y + (mx.y - mn.y) * 0.58
	# Бакеты держим отдельными переменными: Packed-массивы в словаре
	# извлекаются КОПИЕЙ (copy-on-write) — append на копии потерялся бы.
	var wall_v := PackedVector3Array()
	var wall_n := PackedVector3Array()
	var wall_uv := PackedVector2Array()
	var wall_c := PackedColorArray()
	var roof_v := PackedVector3Array()
	var roof_n := PackedVector3Array()
	var roof_uv := PackedVector2Array()
	var roof_c := PackedColorArray()
	var tri_n := (verts.size() / 3) if idxs.is_empty() else (idxs.size() / 3)
	for t in tri_n:
		var ids: Array[int] = []
		if idxs.is_empty():
			ids = [t * 3, t * 3 + 1, t * 3 + 2]
		else:
			ids = [idxs[t * 3], idxs[t * 3 + 1], idxs[t * 3 + 2]]
		var cy := (verts[ids[0]].y + verts[ids[1]].y + verts[ids[2]].y) / 3.0
		for id in ids:
			if cy > roof_y:
				roof_v.append(verts[id])
				roof_n.append(normals[id])
				roof_uv.append(uvs[id])
				if not colors.is_empty():
					roof_c.append(colors[id])
			else:
				wall_v.append(verts[id])
				wall_n.append(normals[id])
				wall_uv.append(uvs[id])
				if not colors.is_empty():
					wall_c.append(colors[id])
	var out := ArrayMesh.new()
	var mats := [
		_std(Color(0.95, 0.90, 0.85), 0.9, _tex("res://assets/textures/wood.png")),
		_std(Color(0.96, 0.93, 0.90), 0.9, _tex("res://assets/textures/shingle.png")),
	]
	var bucket_vs := [wall_v, roof_v]
	var bucket_ns := [wall_n, roof_n]
	var bucket_uvs := [wall_uv, roof_uv]
	var bucket_cs := [wall_c, roof_c]
	for bi in 2:
		if (bucket_vs[bi] as PackedVector3Array).is_empty():
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = bucket_vs[bi]
		arr[Mesh.ARRAY_NORMAL] = bucket_ns[bi]
		arr[Mesh.ARRAY_TEX_UV] = bucket_uvs[bi]
		if not (bucket_cs[bi] as PackedColorArray).is_empty():
			arr[Mesh.ARRAY_COLOR] = bucket_cs[bi]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, mats[bi])
	return out


## Окна на фасаде (+Z) модели дома — по фактическому AABB после fit.
func _add_model_windows(parent: Node3D, node3d: Node3D) -> void:
	var aabb := ModelFitter.combined_aabb(node3d)
	if aabb.size.x <= 0.1 or aabb.size.y <= 0.1:
		return
	var cx := aabb.position.x + aabb.size.x * 0.5
	var wy := aabb.position.y + aabb.size.y * 0.40
	var wz := aabb.end.z + 0.03
	var wx := aabb.size.x * 0.27
	_window_box(parent, Vector3(cx - wx, wy, wz))
	_window_box(parent, Vector3(cx + wx, wy, wz))


func _build_procedural_house(root: Node3D, lvl: int) -> void:
	var walls: Array[Color] = [Color(0.54, 0.35, 0.22), Color(0.67, 0.50, 0.34), Color(0.78, 0.65, 0.50)]
	var s := 3.4 + float(lvl - 1) * 0.8
	var h := 2.2 + float(lvl - 1) * 0.5
	var wall_mat := _std(walls[clampi(lvl - 1, 0, 2)], 0.9, _tex("res://assets/textures/wood.png"))
	var roof_mat := _std(Color(0.96, 0.93, 0.90), 0.9, _tex("res://assets/textures/shingle.png"))
	_add_box(root, Vector3(s, h, s), Vector3(0, h * 0.5, 0), wall_mat)
	_roof(root, s, s, h, roof_mat)
	_add_box(root, Vector3(0.8, 1.3, 0.1), Vector3(0, 0.65, s * 0.5 + 0.03), _std(Color(0.30, 0.22, 0.14), 0.9))
	_window_box(root, Vector3(-s * 0.28, h * 0.58, s * 0.5 + 0.04))
	_window_box(root, Vector3(s * 0.28, h * 0.58, s * 0.5 + 0.04))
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
	_build_smoke(root, Vector3(2.8, 7.5, -1.6))
	_add_box(root, Vector3(2.4, 2.8, 0.14), Vector3(-1.5, 1.4, 3.52), _std(Color(0.25, 0.24, 0.24), 0.8))
	_sign(root, "ЗАВОД", Vector3(0, 6.4, 0), 0.014, Color(0.878, 0.643, 0.294))
	_collision(root, Vector3.ZERO, 5.6, 4.6)


# ------------------------------------------------------------------ рабочие

func _build_workers() -> void:
	var roles := [
		{"key": "hunter", "label": "Охотник", "color": Color(0.30, 0.48, 0.24), "anchor": TerrainMath.WAREHOUSE_POS, "off": Vector3(5.5, 0, 3.5), "roam": Vector2(24.0, -40.0)},
		{"key": "butcher", "label": "Мясник", "color": Color(0.62, 0.30, 0.22), "anchor": TerrainMath.FACTORY_POS, "off": Vector3(6.5, 0, 4.0), "roam": TerrainMath.FACTORY_POS},
		{"key": "seller", "label": "Продавец", "color": Color(0.28, 0.42, 0.62), "anchor": SHOP_POS, "off": Vector3(4.6, 0, 3.2), "roam": SHOP_POS},
	]
	for role in roles:
		var count := int(GameState.workers.get(role["key"], 0))
		var anchor: Vector2 = role["anchor"]
		var off: Vector3 = role["off"]
		for i in count:
			var p := anchor + Vector2(off.x + float(i) * 1.3, off.z + 0.4 * float(i % 2))
			var fig := _build_worker_figure(
				TerrainMath.ground_pos(p.x, p.y),
				String(role["label"]),
				role["color"]
			)
			var roam_xz: Vector2 = role["roam"]
			_agents.append({"node": fig, "home": TerrainMath.ground_pos(roam_xz.x, roam_xz.y),
				"target": fig.global_position, "phase": _rng.randf() * TAU})


func _build_worker_figure(pos: Vector3, label_text: String, color: Color) -> Node3D:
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
	return root


# ------------------------------------------------------------- блок 2: фонари/дым/забор

## Фонари деревни: столб, тёплая головка, OmniLight без теней; яркость — в _process.
## Этап 2: староста (всегда) и визуальный рост деревни по цепочке заданий.
func _build_growth() -> void:
	# Староста у магазина: фигура + подпись. Задания — в панели деревни (V).
	var elder := Node3D.new()
	elder.name = "Starosta"
	elder.position = _ground(SHOP_POS.x + 3.2, SHOP_POS.y + 2.2)
	_build_elder(elder)
	_built.add_child(elder)
	var stage := GameState.quest_stage
	if stage >= 1:
		# Торговый навес у склада.
		var stall := Node3D.new()
		stall.position = _ground(TerrainMath.WAREHOUSE_POS.x + 5.5, TerrainMath.WAREHOUSE_POS.y + 1.0)
		_build_stall(stall)
		_built.add_child(stall)
	if stage >= 2:
		# Два дополнительных фонаря по тропе.
		_add_lantern(_ground(3.5, -40.0))
		_add_lantern(_ground(-4.0, -70.0))
	if stage >= 3:
		# Дровник у завода.
		var pile := Node3D.new()
		pile.position = _ground(TerrainMath.FACTORY_POS.x - 5.5, TerrainMath.FACTORY_POS.y + 2.0)
		_build_woodpile(pile)
		_built.add_child(pile)
	if stage >= 4:
		# Большой указатель у дороги.
		var sign := Node3D.new()
		sign.position = _ground(2.8, -38.0)
		_build_sign(sign)
		_built.add_child(sign)


func _build_elder(root: Node3D) -> void:
	var cloth := _std(Color(0.55, 0.42, 0.26))
	var skin := _std(Color(0.85, 0.65, 0.5))
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.26
	cm.height = 1.25
	body.mesh = cm
	body.material_override = cloth
	body.position = Vector3(0, 0.85, 0)
	root.add_child(body)
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.19
	hm.height = 0.38
	head.mesh = hm
	head.material_override = skin
	head.position = Vector3(0, 1.68, 0)
	root.add_child(head)
	var hat := MeshInstance3D.new()
	var hatm := CylinderMesh.new()
	hatm.top_radius = 0.16
	hatm.bottom_radius = 0.30
	hatm.height = 0.16
	hat.mesh = hatm
	hat.material_override = _std(Color(0.35, 0.28, 0.18))
	hat.position = Vector3(0, 1.88, 0)
	root.add_child(hat)
	var lab := Label3D.new()
	lab.text = "Староста"
	lab.font_size = 64
	lab.pixel_size = 0.004
	lab.position = Vector3(0, 2.25, 0)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.modulate = Color(1, 0.9, 0.6)
	root.add_child(lab)
	root.rotation.y = PI


func _build_stall(root: Node3D) -> void:
	var wood := _std(Color(0.6, 0.47, 0.32))
	var top := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.6, 0.12, 1.4)
	top.mesh = bm
	top.material_override = wood
	top.position = Vector3(0, 0.85, 0)
	root.add_child(top)
	for sx in [-1.15, 1.15]:
		var leg := MeshInstance3D.new()
		var lm := CylinderMesh.new()
		lm.top_radius = 0.05
		lm.bottom_radius = 0.05
		lm.height = 1.9
		leg.mesh = lm
		leg.material_override = wood
		leg.position = Vector3(sx, 0.95, 0.55)
		root.add_child(leg)
	var canopy := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.8, 1.8)
	pm.orientation = PlaneMesh.FACE_Z
	canopy.mesh = pm
	canopy.material_override = _std(Color(0.78, 0.62, 0.45))
	canopy.position = Vector3(0, 2.0, 0)
	canopy.rotation.x = -0.35
	root.add_child(canopy)


func _build_woodpile(root: Node3D) -> void:
	var bark := _std(Color(0.55, 0.45, 0.35))
	for row in 3:
		for i in 4:
			var log := MeshInstance3D.new()
			var lm := CylinderMesh.new()
			lm.top_radius = 0.16
			lm.bottom_radius = 0.18
			lm.height = 2.2
			log.mesh = lm
			log.material_override = bark
			log.rotation = Vector3(0, 0, PI * 0.5)
			log.position = Vector3(0, 0.18 + float(row) * 0.3, -0.55 + float(i) * 0.37)
			root.add_child(log)


func _build_sign(root: Node3D) -> void:
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.06
	pm.bottom_radius = 0.07
	pm.height = 2.2
	post.mesh = pm
	post.material_override = _std(Color(0.6, 0.47, 0.32))
	post.position = Vector3(0, 1.1, 0)
	root.add_child(post)
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.7, 0.45, 0.08)
	board.mesh = bm
	board.material_override = _std(Color(0.72, 0.62, 0.45))
	board.position = Vector3(0, 1.85, 0)
	root.add_child(board)
	var lab := Label3D.new()
	lab.text = "Деревня"
	lab.font_size = 72
	lab.pixel_size = 0.0035
	lab.position = Vector3(0, 1.85, -0.08)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.modulate = Color(0.25, 0.18, 0.10)
	root.add_child(lab)


func _build_lanterns() -> void:
	_add_lantern(_ground(SHOP_POS.x + 4.4, SHOP_POS.y + 3.6))
	_add_lantern(_ground(SHOP_POS.x - 4.4, SHOP_POS.y + 3.6))
	_add_lantern(_ground(TerrainMath.WAREHOUSE_POS.x + 4.8, TerrainMath.WAREHOUSE_POS.y + 4.2))
	_add_lantern(_ground(TerrainMath.FACTORY_POS.x + 6.5, TerrainMath.FACTORY_POS.y + 5.0))
	_add_lantern(_ground(SHOP_POS.x + 8.5, SHOP_POS.y - 6.5))
	_add_lantern(_ground(SHOP_POS.x - 8.5, SHOP_POS.y - 6.5))


func _add_lantern(pos: Vector3) -> void:
	var root := Node3D.new()
	root.name = "Lantern"
	root.position = pos
	_built.add_child(root)
	var post := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.08
	cyl.height = 2.7
	cyl.radial_segments = 8
	post.mesh = cyl
	post.material_override = _std(Color(0.30, 0.24, 0.18), 0.9, _tex("res://assets/textures/bark.png"))
	post.position = Vector3(0, 1.35, 0)
	root.add_child(post)
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(1.0, 0.82, 0.5)
	head_mat.emission_enabled = true
	head_mat.emission = Color(1.0, 0.72, 0.38)
	head_mat.emission_energy_multiplier = 0.25
	var head := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.26, 0.34, 0.26)
	head.mesh = hb
	head.material_override = head_mat
	head.position = Vector3(0, 2.85, 0)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(head)
	_lantern_heads.append(head_mat)
	var light := OmniLight3D.new()
	light.name = "LanternLight"
	light.position = Vector3(0, 2.85, 0)
	light.light_color = Color(1.0, 0.74, 0.42)
	light.light_energy = 0.0
	light.omni_range = 11.0
	light.omni_attenuation = 1.4
	light.shadow_enabled = false
	root.add_child(light)
	_lantern_lights.append(light)


## Дым из трубы завода: частицы сносит ветром WIND_DIR, растут по кривой.
func _build_smoke(parent: Node3D, pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.name = "FactorySmoke"
	p.amount = 26
	p.lifetime = 3.4
	p.explosiveness = 0.0
	p.position = pos
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.15, 1.0, 0.1)
	pm.spread = 10.0
	pm.gravity = Vector3(TerrainMath.WIND_DIR.x * 0.7, 0.55, TerrainMath.WIND_DIR.y * 0.7)
	pm.initial_velocity_min = 1.1
	pm.initial_velocity_max = 1.7
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.3
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.4))
	curve.add_point(Vector2(0.35, 1.0))
	curve.add_point(Vector2(1.0, 2.1))
	var ctex := CurveTexture.new()
	ctex.curve = curve
	pm.scale_curve = ctex
	p.process_material = pm
	var mesh := SphereMesh.new()
	mesh.radius = 0.38
	mesh.height = 0.76
	mesh.radial_segments = 8
	mesh.rings = 5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.62, 0.62, 0.30)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	p.draw_pass_1 = mesh
	parent.add_child(p)


## Забор по периметру деревни r=21.5, с разрывами у тропинки (+Z) и дороги к заводу.
func _build_fences() -> void:
	var fence_mat := _std(Color(0.52, 0.40, 0.27), 0.95, _tex("res://assets/textures/bark.png"))
	var body := StaticBody3D.new()
	body.name = "VillageFence"
	body.collision_layer = 1
	body.collision_mask = 0
	_built.add_child(body)
	var radius := 21.5
	var steps := 56
	var prev := Vector3.ZERO
	var have_prev := false
	for i in range(steps + 1):
		var ang := TAU * float(i) / float(steps)
		var dirv := Vector2(cos(ang), sin(ang))
		var gap := dirv.y > 0.90 or dirv.distance_to(Vector2(-0.44, -0.90)) < 0.28
		var xz := SHOP_POS + dirv * radius
		var gp := _ground(xz.x, xz.y)
		if gap:
			have_prev = false
			continue
		_add_box(_built, Vector3(0.13, 1.15, 0.13), gp + Vector3(0, 0.55, 0), fence_mat, Vector3(0, ang, 0))
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.09
		cyl.height = 1.15
		cs.shape = cyl
		cs.position = gp + Vector3(0, 0.58, 0)
		body.add_child(cs)
		if have_prev:
			var mid := (prev + gp) * 0.5 + Vector3(0, 0.78, 0)
			var d := gp - prev
			d.y = 0.0
			_add_box(_built, Vector3(d.length(), 0.09, 0.05), mid, fence_mat, Vector3(0, atan2(-d.z, d.x), 0))
		prev = gp
		have_prev = true
