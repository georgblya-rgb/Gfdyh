class_name WorldBuilder
extends Node3D
## Строит мир: землю 400x400 м (высоты и коллизия — из TerrainMath),
## ~240 сосен, траву, камни и кусты MultiMesh. С этапа 2 декор живёт
## ЧАНКАМИ 32x32 м: генерация один раз складывает данные (трансформы),
## узлы создаются/выгружаются вокруг игрока менеджером ниже (очередь с
## приоритетами, подготовка в WorkerThreadPool, бюджет 2 мс/кадр на узлы,
## пул MultiMeshInstance3D). Террейн, озеро и лагерь загружены всегда.
## Деревня строится отдельно (scripts/village.gd).

const REF_MIN := Vector2(-200.0, -200.0)
const REF_MAX := Vector2(200.0, 200.0)
const CHUNK := 32.0
const TREE_TARGET := 240
const GROUND_RES := 200

var fire_light: OmniLight3D
var _water_mat: StandardMaterial3D
var tree_positions: PackedVector3Array = PackedVector3Array()

var _rng := RandomNumberGenerator.new()

## --- этап 2: данные чанков и менеджер загрузки
const DECOR_R := {"low": 80.0, "medium": 120.0, "high": 160.0}
const GRASS_R := {"low": 35.0, "medium": 45.0, "high": 55.0}
const TREE_FULL_R := {"low": 55.0, "medium": 75.0, "high": 95.0}
const BUSH_R := {"low": 70.0, "medium": 100.0, "high": 120.0}
const ROCK_R := {"low": 120.0, "medium": 170.0, "high": 220.0}
const FRAME_BUDGET_US := 2000
const POOL_MAX := 96
var _chunk_trees: Dictionary = {}       ## key -> {type_key: [items]}
var _chunk_tree_col: Dictionary = {}    ## key -> [items] для коллизий стволов
var _chunk_tf: Dictionary = {}          ## key -> {kind: Array[Transform3D]} (мировые)
var _scatter_defs: Dictionary = {}      ## kind -> {"mesh": Mesh, "mat": Material}
var _tree_part_sets: Array = []
var _fb: Dictionary = {}
var _all_keys: Array[String] = []
var _loaded: Dictionary = {}            ## key -> Node3D (корень чанка)
var _pending: Array[String] = []
var _pending_prio: Dictionary = {}      ## key -> [cone(0/1), dist]
var _prepped: Dictionary = {}
var _inflight: Dictionary = {}          ## key -> true
var _focus := Vector3.ZERO
var _focus_dir := Vector3.FORWARD
var _has_focus := false
var _aim_boost := false
var _quality := "high"
var _eval_t := 0.0
var _prep_warned := false ## краш-диагностика: воркер-преп хоть раз упал в фолбэк
var _mmi_pool: Array[MultiMeshInstance3D] = []


## Сколько чанков загружено / всего с данными.
func chunk_counts() -> Dictionary:
	return {"loaded": _loaded.size(), "total": _all_keys.size()}


func build() -> Dictionary:
	_rng.seed = 20270101
	_build_terrain()
	_build_lake()
	_build_trees()
	_build_grass()
	_build_rocks_and_bushes()
	_build_camp()
	# Множество ключей чанков из всех данных. КРАШ-ФИКС: синхронная
	# прогрузка радиуса 120 м в _ready блокировала главный поток до
	# первого кадра (на телефоне — фриза/убийство приложения). Теперь
	# чанки стримит обычный бюджетный путь (2 мс/кадр) от фокуса.
	var keyset := {}
	for k in _chunk_trees.keys():
		keyset[k] = true
	for k in _chunk_tf.keys():
		keyset[k] = true
	_all_keys.clear()
	for k in keyset.keys():
		_all_keys.append(String(k))
	set_focus(Vector3(TerrainMath.CAMP_CENTER.x, 0.0, TerrainMath.CAMP_CENTER.y), Vector3.FORWARD, false)
	return {"fire_light": fire_light, "tree_positions": tree_positions, "water_mat": _water_mat}


# -------------------------------------------------------------- материалы

func _tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	return null


## Этап 3 (2.2): PBR-карты (normal/roughness) к материалу, если файлы есть.
func _apply_pbr(m: StandardMaterial3D, base: String, normal_scale: float = 0.7) -> void:
	if not FeatureFlags.pbr:
		return
	var ntex := _tex("res://assets/textures/%s_normal.png" % base)
	if ntex != null:
		m.normal_enabled = true
		m.normal_texture = ntex
		m.normal_scale = normal_scale
	var rtex := _tex("res://assets/textures/%s_rough.png" % base)
	if rtex != null:
		m.roughness_texture = rtex


func _std_mat(color: Color, rough: float = 1.0, tex: Texture2D = null, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if tex != null:
		m.albedo_texture = tex
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metallic
	m.set("texture_repeat", 1)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _mi(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


# ----------------------------------------------------------------- земля

func _build_terrain() -> void:
	var n := GROUND_RES + 1
	var spacing := 400.0 / float(GROUND_RES)
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for iz in n:
		var z := -200.0 + float(iz) * spacing
		for ix in n:
			var x := -200.0 + float(ix) * spacing
			heights[iz * n + ix] = TerrainMath.height_at(x, z)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	verts.resize(n * n)
	normals.resize(n * n)
	uvs.resize(n * n)
	colors.resize(n * n)
	for iz in n:
		var z := -200.0 + float(iz) * spacing
		for ix in n:
			var x := -200.0 + float(ix) * spacing
			var idx := iz * n + ix
			var h := heights[idx]
			verts[idx] = Vector3(x, h, z)
			var hl := heights[iz * n + maxi(0, ix - 1)]
			var hr := heights[iz * n + mini(n - 1, ix + 1)]
			var hu := heights[maxi(0, iz - 1) * n + ix]
			var hd := heights[mini(n - 1, iz + 1) * n + ix]
			var nrm := Vector3(-(hr - hl) / (2.0 * spacing), 1.0, -(hd - hu) / (2.0 * spacing))
			normals[idx] = nrm.normalized()
			uvs[idx] = Vector2(x / 8.0, z / 8.0)
			colors[idx] = _ground_color(x, z, h)
			var slope := 1.0 - normals[idx].y
			if slope > 0.12:
				colors[idx] = colors[idx].lerp(Color(0.62, 0.62, 0.60), clampf((slope - 0.12) * 2.4, 0.0, 0.65))

	var indices := PackedInt32Array()
	indices.resize(GROUND_RES * GROUND_RES * 6)
	var k := 0
	for iz in GROUND_RES:
		for ix in GROUND_RES:
			var a := iz * n + ix
			var b := a + 1
			var c := a + n
			var d := c + 1
			indices[k] = a
			indices[k + 1] = c
			indices[k + 2] = b
			indices[k + 3] = b
			indices[k + 4] = c
			indices[k + 5] = d
			k += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var ground_mat := _std_mat(Color.WHITE, 1.0, _tex("res://assets/textures/ground_diffuse.png"))
	_apply_pbr(ground_mat, "ground", 0.55)
	ground_mat.uv1_triplanar = true
	ground_mat.uv1_world_triplanar = true
	ground_mat.vertex_color_use_as_albedo = true
	ground_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "Ground"
	mi.mesh = mesh
	mi.material_override = ground_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	# HeightMap-коллизия по тем же высотам (шаг 2 м через масштаб 2,1,2).
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := HeightMapShape3D.new()
	shape.map_width = n
	shape.map_depth = n
	shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(2.0, 1.0, 2.0)
	body.add_child(cs)
	add_child(body)


func _ground_color(x: float, z: float, h: float) -> Color:
	var dry_n: float = 0.5 + 0.5 * sin(x * 0.06 + 1.7) * sin(z * 0.05 - 0.4)
	var c := Color(0.92, 0.97, 0.88).lerp(Color(1.0, 0.96, 0.80), dry_n * 0.55)
	# Тропинка лагерь–деревня.
	var path_t := 1.0 - smoothstep(1.4, 3.0, TerrainMath.path_distance(x, z))
	c = c.lerp(Color(0.74, 0.64, 0.47), path_t * 0.85)
	# Вытоптанная поляна лагеря.
	var camp_d := Vector2(x, z).distance_to(TerrainMath.CAMP_CENTER)
	c = c.lerp(Color(0.78, 0.68, 0.50), (1.0 - smoothstep(3.0, 8.0, camp_d)) * 0.7)
	# Сухая поляна деревни.
	var vil_d := Vector2(x, z).distance_to(TerrainMath.VILLAGE_CENTER)
	c = c.lerp(Color(0.98, 0.94, 0.80), (1.0 - smoothstep(16.0, 28.0, vil_d)) * 0.5)
	# Выше — каменистее.
	c = c.lerp(Color(0.86, 0.87, 0.85), smoothstep(4.0, 9.0, h) * 0.45)
	# Озеро: песчаный берег и мокрое дно.
	var lake_d := Vector2(x, z).distance_to(TerrainMath.LAKE_CENTER)
	c = c.lerp(Color(0.84, 0.78, 0.58), (1.0 - smoothstep(9.0, 16.0, lake_d)) * 0.8)
	c = c.lerp(Color(0.55, 0.50, 0.38), (1.0 - smoothstep(4.0, 10.0, lake_d)) * 0.6)
	# Мелкая вариация, чтобы сетка 2 м не читалась.
	var micro: float = 0.94 + 0.06 * sin(x * 1.7 + z * 2.3) * sin(x * 0.9 - z * 1.3)
	c.r *= micro
	c.g *= micro
	c.b *= micro
	return c


# ---------------------------------------------------------------- деревья

func _build_trees() -> void:
	var placed: Array[Vector3] = []
	var tries := 0
	while placed.size() < TREE_TARGET and tries < 9000:
		tries += 1
		var x := _rng.randf_range(REF_MIN.x, REF_MAX.x)
		var z := _rng.randf_range(REF_MIN.y, REF_MAX.y)
		if Vector2(x, z).distance_to(TerrainMath.CAMP_CENTER) < 8.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.VILLAGE_CENTER) < 32.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.FACTORY_POS) < 12.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.WAREHOUSE_POS) < 9.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.LAKE_CENTER) < 13.0:
			continue
		if TerrainMath.path_distance(x, z) < 4.5:
			continue
		var ok := true
		for p in placed:
			if Vector2(x, z).distance_to(Vector2(p.x, p.z)) < 3.0:
				ok = false
				break
		if not ok:
			continue
		placed.append(Vector3(x, TerrainMath.height_at(x, z) - 0.15, z))
	# Этап 2: густой лес получает дополнительные деревья (всего >240).
	var forest_extra := 0
	tries = 0
	while forest_extra < 80 and tries < 2500:
		tries += 1
		var x := _rng.randf_range(REF_MIN.x, REF_MAX.x)
		var z := _rng.randf_range(REF_MIN.y, REF_MAX.y)
		if TerrainMath.zone_at(x, z) != 2:
			continue
		if Vector2(x, z).distance_to(TerrainMath.VILLAGE_CENTER) < 30.0:
			continue
		if TerrainMath.path_distance(x, z) < 4.5:
			continue
		var ok2 := true
		for p in placed:
			if Vector2(x, z).distance_to(Vector2(p.x, p.z)) < 2.6:
				ok2 = false
				break
		if not ok2:
			continue
		placed.append(Vector3(x, TerrainMath.height_at(x, z) - 0.15, z))
		forest_extra += 1
	for p in placed:
		tree_positions.append(p)

	# Типы деревьев из настоящих .glb (Kenney/Quaternius, CC0): части сцены
	# (ствол/крона своим трансформами) повторяются MultiMesh'ами по чанкам.
	var part_sets: Array = []
	for glb_path in ["res://assets/models/env/pine_tall_a.glb", "res://assets/models/env/pine_quaternius_1.glb"]:
		var parts: Array = _load_glb_parts(glb_path)
		if not parts.is_empty():
			var probe := ModelFitter.load_scene(glb_path)
			var hgt := 1.0
			if probe != null:
				hgt = maxf(ModelFitter.combined_aabb(probe).size.y, 0.1)
				probe.free()
			part_sets.append({"parts": parts, "height": hgt})
	var use_glb := not part_sets.is_empty()

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.11
	trunk_mesh.bottom_radius = 0.20
	trunk_mesh.height = 2.8
	trunk_mesh.radial_segments = 7
	trunk_mesh.rings = 1
	var cone1 := CylinderMesh.new()
	cone1.top_radius = 0.03
	cone1.bottom_radius = 1.55
	cone1.height = 3.4
	cone1.radial_segments = 8
	cone1.rings = 1
	var cone2 := CylinderMesh.new()
	cone2.top_radius = 0.02
	cone2.bottom_radius = 1.05
	cone2.height = 2.6
	cone2.radial_segments = 8
	cone2.rings = 1
	var trunk_mat := _std_mat(Color(0.95, 0.90, 0.85), 1.0, _tex("res://assets/textures/bark.png"))
	_apply_pbr(trunk_mat, "bark", 0.8)
	var foliage_mat := _std_mat(Color(0.85, 0.95, 0.80), 1.0, _tex("res://assets/textures/foliage.png"))
	# Берёза (4-й вид деревьев, блок 2): белый ствол + две кроны.
	var birch_trunk := CylinderMesh.new()
	birch_trunk.top_radius = 0.07
	birch_trunk.bottom_radius = 0.12
	birch_trunk.height = 3.4
	birch_trunk.radial_segments = 7
	var birch_crown1 := SphereMesh.new()
	birch_crown1.radius = 1.3
	birch_crown1.height = 2.6
	birch_crown1.radial_segments = 8
	birch_crown1.rings = 6
	var birch_crown2 := SphereMesh.new()
	birch_crown2.radius = 0.95
	birch_crown2.height = 1.9
	birch_crown2.radial_segments = 8
	birch_crown2.rings = 6
	var birch_mat := _std_mat(Color(0.97, 0.95, 0.90), 1.0, _tex("res://assets/textures/bark.png"))
	var birch_leaf := _std_mat(Color(0.78, 0.95, 0.62), 1.0, _tex("res://assets/textures/foliage.png"))
	# Ель-карточки (этап 2/3): ярусы крестов с alpha-текстурой ветвей.
	var cone3 := CylinderMesh.new()
	cone3.top_radius = 0.01
	cone3.bottom_radius = 0.55
	cone3.height = 2.0
	cone3.radial_segments = 7
	cone3.rings = 1
	var birch_crown3 := SphereMesh.new()
	birch_crown3.radius = 0.8
	birch_crown3.height = 1.6
	birch_crown3.radial_segments = 8
	birch_crown3.rings = 6
	var spruce_mat := StandardMaterial3D.new()
	spruce_mat.albedo_texture = _tex("res://assets/textures/spruce_branch.png")
	spruce_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	spruce_mat.alpha_scissor_threshold = 0.35
	spruce_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	spruce_mat.roughness = 1.0

	# Группируем в ДАННЫЕ чанков (узлы создаёт менеджер загрузки, этап 2).
	_tree_part_sets = part_sets
	_fb = {
		"trunk_mesh": trunk_mesh, "trunk_mat": trunk_mat,
		"cone1": cone1, "cone2": cone2, "foliage_mat": foliage_mat,
		"birch_trunk": birch_trunk, "birch_crown1": birch_crown1, "birch_crown2": birch_crown2,
		"birch_crown3": birch_crown3,
		"birch_mat": birch_mat, "birch_leaf": birch_leaf,
		"cone3": cone3,
		"spruce_mat": spruce_mat, "spruce_card1": _card_mesh(3.4, 1.35), "spruce_card2": _card_mesh(2.6, 1.25), "spruce_card3": _card_mesh(1.8, 1.15),
	}
	for p in placed:
		var key := _chunk_key(p.x, p.z)
		if not _chunk_trees.has(key):
			_chunk_trees[key] = {}
			_chunk_tree_col[key] = []
		var type_key := "fb"
		var s := _rng.randf_range(0.8, 1.35)
		var h := 6.5 * s
		var roll0 := _rng.randf()
		if roll0 < 0.15:
			type_key = "spruce" ## ель-карточки: третий процедурный вид рядом с glb-соснами
			s = _rng.randf_range(0.85, 1.3)
			h = 6.5 * s
		elif use_glb:
			var roll := _rng.randf()
			if roll < 0.18:
				type_key = "birch" ## 4-й вид: берёза рядом с соснами
				s = _rng.randf_range(0.85, 1.2)
				h = 6.0 * s
			else:
				var ti := 0
				if part_sets.size() > 1 and _rng.randf() < 0.45:
					ti = 1
				type_key = str(ti)
				var target_h := _rng.randf_range(6.5, 9.5)
				h = target_h
				s = target_h / float(part_sets[ti]["height"])
		var item := {"pos": p, "s": s, "rot": _rng.randf_range(0.0, TAU), "h": h}
		if not _chunk_trees[key].has(type_key):
			_chunk_trees[key][type_key] = []
		_chunk_trees[key][type_key].append(item)
		_chunk_tree_col[key].append(item)


func _chunk_key(x: float, z: float) -> String:
	var cx := int(floor((x - REF_MIN.x) / CHUNK))
	var cz := int(floor((z - REF_MIN.y) / CHUNK))
	return "%d,%d" % [cx, cz]


func _load_glb_parts(path: String) -> Array:
	var inst := ModelFitter.load_scene(path)
	if inst == null:
		return []
	var parts: Array = ModelFitter.collect_mesh_parts(inst)
	inst.free()
	return parts


# ----------------------------------------------------- менеджер чанков (этап 2)

func _chunk_center(key: String) -> Vector3:
	var parts: PackedStringArray = key.split(",")
	var cx := REF_MIN.x + (float(parts[0]) + 0.5) * CHUNK
	var cz := REF_MIN.y + (float(parts[1]) + 0.5) * CHUNK
	return Vector3(cx, 0.0, cz)


## Игрок/камера сообщают фокус каждый кадр (дёшево); пересчёт — 4 раза/сек.
func set_focus(pos: Vector3, view_dir: Vector3, aiming: bool) -> void:
	_focus = pos
	var d := Vector3(view_dir.x, 0.0, view_dir.z)
	_focus_dir = d.normalized() if d.length() > 0.001 else Vector3.FORWARD
	_aim_boost = aiming
	_has_focus = true


## Профили качества двигают дистанции LOD/видимости загруженных чанков.
func set_quality_ranges(quality: String) -> void:
	_quality = quality
	for gkind in ["grass", "grass_b", "grass_c"]:
		var gdef: Dictionary = _scatter_defs.get(gkind, {})
		var gm := gdef.get("mat") as Material
		if gm is ShaderMaterial:
			(gm as ShaderMaterial).set_shader_parameter("fade_end", float(GRASS_R.get(_quality, 55.0)))
	for root_v in _loaded.values():
		var root := root_v as Node3D
		for child in root.get_children():
			if child is MultiMeshInstance3D:
				_apply_vis_range(child as MultiMeshInstance3D)


func _vis_end_for(kind: String) -> float:
	match kind:
		"grass", "grass_b", "grass_c":
			return float(GRASS_R.get(_quality, 55.0))
		"tree_full":
			return float(TREE_FULL_R.get(_quality, 95.0))
		"tree_imp":
			return float(DECOR_R.get(_quality, 160.0)) + 80.0
		"bush", "stump", "log":
			return float(BUSH_R.get(_quality, 120.0))
		"rock":
			return float(ROCK_R.get(_quality, 220.0))
	return 300.0


func _apply_vis_range(mmi: MultiMeshInstance3D) -> void:
	var kind := String(mmi.get_meta("kind", ""))
	if kind == "tree_imp":
		mmi.visibility_range_begin = float(TREE_FULL_R.get(_quality, 95.0)) * 0.85
		mmi.visibility_range_end = _vis_end_for(kind)
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	elif kind == "tree_full" or kind.begins_with("grass"):
		mmi.visibility_range_begin = 0.0
		mmi.visibility_range_end = _vis_end_for(kind)
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	else:
		mmi.visibility_range_begin = 0.0
		mmi.visibility_range_end = _vis_end_for(kind)
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


## Синхронная прогрузка радиуса (стартовый экран): тяжёлый путь без бюджета.
func preload_chunks_around(center: Vector3, radius: float) -> void:
	for key in _all_keys:
		var c := _chunk_center(key)
		if Vector2(c.x - center.x, c.z - center.z).length() <= radius + CHUNK * 0.7:
			if not _loaded.has(key):
				_create_chunk(key, _prep_chunk_data(key))


func _process(delta: float) -> void:
	if not _has_focus:
		return
	_eval_t -= delta
	if _eval_t <= 0.0:
		_eval_t = 0.25
		_evaluate_chunks()
	# Подготовка в воркерах, создание узлов в главном потоке с бюджетом 2 мс.
	_collect_preps()
	for key in _pending:
		if _inflight.size() >= 4:
			break
		if not _prepped.has(key) and not _inflight.has(key):
			_submit_prep(key)
	var budget_end := Time.get_ticks_usec() + FRAME_BUDGET_US
	# Создаём любые готовые (приоритет — порядок _pending), не только
	# голову: один битый преп не должен блокировать остальные чанки.
	var progressed := true
	while progressed and Time.get_ticks_usec() < budget_end:
		progressed = false
		for key_v in _pending.duplicate():
			var key := String(key_v)
			if _prepped.has(key):
				_pending.erase(key)
				_pending_prio.erase(key)
				_create_chunk(key, _prepped[key])
				_prepped.erase(key)
				progressed = true
				if Time.get_ticks_usec() >= budget_end:
					break


func _evaluate_chunks() -> void:
	var decor_r := float(DECOR_R.get(_quality, 160.0))
	if _aim_boost:
		decor_r *= 1.5
	# Кандидаты в загрузку/выгрузку по расстоянию; конус 45°+30° запаса —
	# приоритет тем, кто впереди (резкий поворот не открывает пустоту).
	var new_prio := {}
	for key in _all_keys:
		var c := _chunk_center(key)
		var to := Vector2(c.x - _focus.x, c.z - _focus.z)
		var dist := to.length()
		var in_cone := false
		if dist > 0.01:
			in_cone = to.normalized().dot(Vector2(_focus_dir.x, _focus_dir.z)) > 0.2588
		var need_r := decor_r * (1.35 if in_cone else 1.0)
		if _loaded.has(key):
			if dist > need_r * 1.3:
				_unload_chunk(key)
			else:
				_set_chunk_near(key, dist < 70.0)
		elif dist <= need_r:
			new_prio[key] = [0 if in_cone else 1, dist]
	_pending_prio = new_prio
	_pending.clear()
	for key in _pending_prio.keys():
		_pending.append(String(key))
	_pending.sort_custom(func(a: String, b: String) -> bool:
		var pa: Array = _pending_prio[a]
		var pb: Array = _pending_prio[b]
		if int(pa[0]) != int(pb[0]):
			return int(pa[0]) < int(pb[0])
		return float(pa[1]) < float(pb[1]))


func _set_chunk_near(key: String, near: bool) -> void:
	var root := _loaded.get(key) as Node3D
	if root == null:
		return
	if bool(root.get_meta("near", false)) == near:
		return
	root.set_meta("near", near)
	for child in root.get_children():
		if child is StaticBody3D:
			(child as StaticBody3D).collision_layer = 1 if near else 0
		elif child is MultiMeshInstance3D:
			var mmi := child as MultiMeshInstance3D
			if String(mmi.get_meta("kind", "")).begins_with("tree"):
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _unload_chunk(key: String) -> void:
	var root := _loaded.get(key) as Node3D
	_loaded.erase(key)
	if root == null:
		return
	# MMIs — в пул на переиспользование; тело коллизии освобождается с корнем.
	for child in root.get_children():
		if child is MultiMeshInstance3D:
			var mmi := child as MultiMeshInstance3D
			mmi.get_parent().remove_child(mmi)
			mmi.multimesh = null
			if _mmi_pool.size() < POOL_MAX:
				_mmi_pool.append(mmi)
			else:
				mmi.free()
	root.queue_free()
	# Отложенная миссия подготовки для выгруженного чанка не нужна.
	_prepped.erase(key)


func _submit_prep(key: String) -> void:
	var task_id := WorkerThreadPool.add_task(Callable(self, "_prep_chunk_data").bind(key))
	if task_id < 0:
		# Воркеры недоступны — синхронно в главном потоке (бюджет всё равно есть).
		_prepped[key] = _prep_chunk_data(key)
	else:
		_inflight[key] = task_id


## Забрать готовые результаты воркеров (главный поток, опрос по task id).
func _collect_preps() -> void:
	if _inflight.is_empty():
		return
	for key in _inflight.keys():
		var task_id := int(_inflight[key])
		if WorkerThreadPool.is_task_completed(task_id):
			var res: Variant = WorkerThreadPool.wait_for_task_completion(task_id)
			if res is Dictionary:
				_prepped[key] = res
			else:
				# Воркер вернул мусор/ошибку: синхронный фолбэк в главном
				# потоке (ошибки препары всплывут SCRIPT ERROR в лог, а не
				# молча заблокируют очередь загрузки навсегда).
				if not _prep_warned:
					_prep_warned = true
					print("BOOT: chunk prep worker failed -> main-thread fallback")
				_prepped[key] = _prep_chunk_data(key)
			_inflight.erase(key)


## ТЯЖЁЛАЯ подготовка (воркер-поток): мировые трансформы в локальные +
## MultiMesh-буферы частей деревьев. Только чтение общих данных.
func _prep_chunk_data(key: String) -> Dictionary:
	var out := {"mmis": [], "col": []}
	var center := _chunk_center(key)
	if _chunk_tf.has(key):
		var by_kind: Dictionary = _chunk_tf[key]
		for kind in by_kind.keys():
			var def: Dictionary = _scatter_defs.get(kind, {})
			if def.is_empty():
				continue
			var local: Array[Transform3D] = []
			for t in by_kind[kind]:
				var lt: Transform3D = t
				lt.origin -= center
				local.append(lt)
			out["mmis"].append({"kind": String(kind), "mesh": def["mesh"], "mat": def["mat"], "tf": local})
	if _chunk_trees.has(key):
		var entry: Dictionary = _chunk_trees[key]
		for type_key in entry.keys():
			var items: Array = entry[type_key]
			_prep_tree_part(out, items, type_key, "tree_full", center, 1.0)
			_prep_tree_part(out, items, type_key, "tree_imp", center, 0.0)
	if _chunk_tree_col.has(key):
		out["col"] = (_chunk_tree_col[key] as Array).duplicate()
	return out


## imp_scale==0 -> импосторы: те же предметы, но последовательная дешёвая
## геометрия (конусы/кроны), масштаб от высоты дерева.
func _prep_tree_part(out: Dictionary, items: Array, type_key: String, kind: String, center: Vector3, imp_scale: float) -> void:
	var parts: Array = []  # {mesh, mat, tf}
	if kind == "tree_imp":
		if type_key == "birch":
			parts = [
				{"mesh": _fb["birch_trunk"], "mat": _fb["birch_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 1.7, 0))},
				{"mesh": _fb["birch_crown1"], "mat": _fb["birch_leaf"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 3.9, 0))},
				{"mesh": _fb["birch_crown2"], "mat": _fb["birch_leaf"], "tf": Transform3D(Basis.IDENTITY, Vector3(0.3, 5.0, 0.2))},
				{"mesh": _fb["birch_crown3"], "mat": _fb["birch_leaf"], "tf": Transform3D(Basis.IDENTITY, Vector3(-0.35, 4.55, -0.2))},
			]
		else:
			parts = [
				{"mesh": _fb["trunk_mesh"], "mat": _fb["trunk_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 1.4, 0))},
				{"mesh": _fb["cone1"], "mat": _fb["foliage_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 3.6, 0))},
				{"mesh": _fb["cone2"], "mat": _fb["foliage_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 5.2, 0))},
				{"mesh": _fb["cone3"], "mat": _fb["foliage_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 6.15, 0))},
			]
	else:
		if type_key == "fb":
			parts = [
				{"mesh": _fb["trunk_mesh"], "mat": _fb["trunk_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 1.4, 0))},
				{"mesh": _fb["cone1"], "mat": _fb["foliage_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 3.6, 0))},
				{"mesh": _fb["cone2"], "mat": _fb["foliage_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 5.2, 0))},
			]
		elif type_key == "birch":
			parts = [
				{"mesh": _fb["birch_trunk"], "mat": _fb["birch_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 1.7, 0))},
				{"mesh": _fb["birch_crown1"], "mat": _fb["birch_leaf"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 3.9, 0))},
				{"mesh": _fb["birch_crown2"], "mat": _fb["birch_leaf"], "tf": Transform3D(Basis.IDENTITY, Vector3(0.3, 5.0, 0.2))},
				{"mesh": _fb["birch_crown3"], "mat": _fb["birch_leaf"], "tf": Transform3D(Basis.IDENTITY, Vector3(-0.35, 4.55, -0.2))},
			]
		elif type_key == "spruce":
			parts = [
				{"mesh": _fb["trunk_mesh"], "mat": _fb["trunk_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 1.4, 0))},
				{"mesh": _fb["spruce_card1"], "mat": _fb["spruce_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 2.7, 0))},
				{"mesh": _fb["spruce_card2"], "mat": _fb["spruce_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 4.1, 0))},
				{"mesh": _fb["spruce_card3"], "mat": _fb["spruce_mat"], "tf": Transform3D(Basis.IDENTITY, Vector3(0, 5.3, 0))},
			]
		else:
			var ps: Dictionary = _tree_part_sets[int(type_key)]
			for part in ps["parts"]:
				parts.append({"mesh": part["mesh"], "mat": null, "tf": part["transform"]})
	for part in parts:
		var local: Array[Transform3D] = []
		for item in items:
			var it: Dictionary = item
			var sc: float = float(it["s"]) if imp_scale > 0.5 else float(it["h"]) / 6.5
			var base := Transform3D(Basis(Vector3.UP, float(it["rot"])).scaled(Vector3.ONE * sc), (it["pos"] as Vector3) - center)
			local.append(base * (part["tf"] as Transform3D))
		out["mmis"].append({"kind": kind, "mesh": part["mesh"], "mat": part.get("mat"), "tf": local})


## Создание узлов чанка (главный поток, бюджетом выше): MMIs из пула.
func _create_chunk(key: String, prep: Dictionary) -> void:
	if _loaded.has(key):
		return
	var center := _chunk_center(key)
	var root := Node3D.new()
	root.name = "Chunk_" + key
	root.position = center
	root.set_meta("near", false)
	add_child(root)
	var specs: Array = prep.get("mmis", [])
	for spec_v in specs:
		var spec: Dictionary = spec_v
		var tf_list: Array = spec["tf"]
		if tf_list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = spec["mesh"]
		mm.instance_count = tf_list.size()
		for i in tf_list.size():
			mm.set_instance_transform(i, tf_list[i])
		var mmi: MultiMeshInstance3D
		if not _mmi_pool.is_empty():
			mmi = _mmi_pool.pop_back()
		else:
			mmi = MultiMeshInstance3D.new()
		mmi.multimesh = mm
		var mat: Material = spec.get("mat")
		mmi.material_override = mat
		mmi.set_meta("kind", String(spec["kind"]))
		mmi.custom_aabb = AABB(Vector3(-CHUNK * 0.85, -2.0, -CHUNK * 0.85), Vector3(CHUNK * 1.7, 16.0, CHUNK * 1.7))
		if String(spec["kind"]).begins_with("grass"):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_apply_vis_range(mmi)
		root.add_child(mmi)
	var col_items: Array = prep.get("col", [])
	if not col_items.is_empty():
		var body := StaticBody3D.new()
		body.name = "Trees_" + key
		body.collision_layer = 0
		body.collision_mask = 0
		for item_v in col_items:
			var item: Dictionary = item_v
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			var sc2: float = minf(float(item["s"]), 2.0)
			cyl.radius = 0.32 * sc2
			cyl.height = 3.0 * sc2
			cs.shape = cyl
			cs.position = (item["pos"] as Vector3) - center + Vector3(0, 1.5 * sc2, 0)
			body.add_child(cs)
		root.add_child(body)
	_loaded[key] = root
	# Сразу выставим near-состояние по фокусу, если он уже известен.
	if _has_focus:
		var d := Vector2(center.x - _focus.x, center.z - _focus.z).length()
		_set_chunk_near(key, d < 70.0)
		if d > float(DECOR_R.get(_quality, 160.0)) * 1.6:
			_set_chunk_near(key, false)


# ------------------------------------------------------------------ трава

## Плоский крест (2 плоскости) заданных размеров для карточек хвои/листвы.
func _card_mesh(w: float, h: float) -> ArrayMesh:
	var hw := w * 0.5
	var verts := PackedVector3Array([
		Vector3(-hw, 0, 0), Vector3(hw, 0, 0), Vector3(hw, h, 0), Vector3(-hw, h, 0),
		Vector3(0, 0, -hw), Vector3(0, 0, hw), Vector3(0, h, hw), Vector3(0, h, -hw),
	])
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in 8:
		normals.append(Vector3.UP)
	var quad_uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for i in 8:
		uvs.append(quad_uv[i % 4])
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Материал пучка травы: ветер в вершинном шейдере, затемнение у корня и
## плавное растворение к дальней границе видимости (fade_end — качество).
func _grass_material(tex_path: String) -> Material:
	var tex := _tex(tex_path)
	if tex == null:
		var std := StandardMaterial3D.new()
		std.albedo_color = Color(0.45, 0.6, 0.3)
		std.roughness = 1.0
		std.cull_mode = BaseMaterial3D.CULL_DISABLED
		return std
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, specular_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float fade_end = 55.0;
varying float v_dist;
void vertex() {
	vec2 ip = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xz;
	float bend = VERTEX.y * VERTEX.y;
	float ph = ip.x * 0.35 + ip.y * 0.27;
	VERTEX.x += (sin(TIME * 1.6 + ph) + 0.5 * sin(TIME * 3.1 + ph * 1.7)) * 0.18 * bend;
	VERTEX.z += cos(TIME * 1.3 + ph * 1.31) * 0.12 * bend;
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_dist = length(wp.xyz - CAMERA_POSITION_WORLD);
}
void fragment() {
	vec4 c = texture(tex, UV);
	float fade = smoothstep(fade_end * 0.68, fade_end, v_dist);
	if (c.a < 0.45 + fade * 0.55) {
		discard;
	}
	ALBEDO = c.rgb * mix(1.06, 0.60, UV.y);
	ROUGHNESS = 1.0;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("tex", tex)
	return sm


func _make_cross_mesh() -> ArrayMesh:
	var w := 0.5
	var h := 0.55
	var verts := PackedVector3Array([
		Vector3(-w, 0, 0), Vector3(w, 0, 0), Vector3(w, h, 0), Vector3(-w, h, 0),
		Vector3(0, 0, -w), Vector3(0, 0, w), Vector3(0, h, w), Vector3(0, h, -w),
	])
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in 8:
		normals.append(Vector3.UP)
	var quad_uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for i in 8:
		uvs.append(quad_uv[i % 4])
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_grass() -> void:
	## Три вида пучков (этап 2/3): основной + широколистный с цветками +
	## низкий густой. Все — кресты с alpha-текстурами, ветер и затенение
	## у корня в шейдере (_grass_material), растворение вдали по fade_end.
	var mesh := _make_cross_mesh()
	_scatter_defs["grass"] = {"mesh": mesh, "mat": _grass_material("res://assets/textures/grass_blades.png")}
	_scatter_defs["grass_b"] = {"mesh": mesh, "mat": _grass_material("res://assets/textures/grass_blades_b.png")}
	_scatter_defs["grass_c"] = {"mesh": mesh, "mat": _grass_material("res://assets/textures/grass_blades_c.png")}

	# Плотность пучков на м² зависит от чанка: у лагеря/деревни густо, вдали редко.
	var x0 := REF_MIN.x
	while x0 < REF_MAX.x:
		var z0 := REF_MIN.y
		while z0 < REF_MAX.y:
			var x1 := minf(x0 + CHUNK, REF_MAX.x)
			var z1 := minf(z0 + CHUNK, REF_MAX.y)
			var center_xz := Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5)
			var dc := minf(center_xz.distance_to(TerrainMath.CAMP_CENTER), center_xz.distance_to(TerrainMath.VILLAGE_CENTER))
			var density := 3.0 if dc < 30.0 else (0.8 if dc < 85.0 else 0.16)
			# Этап 2: зоны режут густоту травы (болото/горы/лес реже луга).
			match TerrainMath.zone_at(center_xz.x, center_xz.y):
				1:
					density *= 0.4
				2:
					density *= 0.65
				3:
					density *= 0.45
			var by_kind: Dictionary = {"grass": [], "grass_b": [], "grass_c": []}
			var placed := 0
			var target := int((x1 - x0) * (z1 - z0) * density)
			var guard := 0
			while placed < target and guard < target * 4:
				guard += 1
				var x := _rng.randf_range(x0, x1)
				var z := _rng.randf_range(z0, z1)
				if Vector2(x, z).distance_to(TerrainMath.CAMP_CENTER) < 2.2:
					continue
				if TerrainMath.height_at(x, z) < TerrainMath.WATER_Y + 0.12:
					continue ## под водой трава не растёт
				var pd := TerrainMath.path_distance(x, z)
				if pd < 1.2:
					continue
				if pd < 2.2 and _rng.randf() < 0.6:
					continue
				# Пятна голой земли крупным шумом: трава растёт кластерами.
				var patch := sin(x * 0.045 + 1.3) * sin(z * 0.052 - 0.7) + 0.5 * sin(x * 0.11 - 0.4) * sin(z * 0.09 + 2.0)
				if patch > 0.85 and _rng.randf() < 0.8:
					continue
				var s := _rng.randf_range(0.62, 1.05)
				var sy := _rng.randf_range(0.72, 1.12)
				var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * sy, s))
				var pos := TerrainMath.ground_pos(x, z, -0.03)
				var roll := _rng.randf()
				var kind := "grass" if roll < 0.5 else ("grass_b" if roll < 0.8 else "grass_c")
				(by_kind[kind] as Array).append(Transform3D(basis, pos))
				placed += 1
			# Узлы создаёт менеджер чанков из этих данных (этап 2).
			var gkey := _chunk_key((x0 + x1) * 0.5, (z0 + z1) * 0.5)
			for kind in by_kind.keys():
				var arr: Array = by_kind[kind]
				if arr.is_empty():
					continue
				if not _chunk_tf.has(gkey):
					_chunk_tf[gkey] = {}
				if not _chunk_tf[gkey].has(kind):
					_chunk_tf[gkey][kind] = []
				for t in arr:
					_chunk_tf[gkey][kind].append(t)
			z0 += CHUNK
		x0 += CHUNK


# --------------------------------------------------------- камни и кусты

func _build_rocks_and_bushes() -> void:
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.5
	rock_mesh.height = 1.0
	rock_mesh.radial_segments = 10
	rock_mesh.rings = 6
	var rock_mat := _std_mat(Color(0.90, 0.92, 0.95), 0.95, _tex("res://assets/textures/rock_diffuse.png"))
	_apply_pbr(rock_mat, "rock", 0.8)
	rock_mat.uv1_triplanar = true
	rock_mat.uv1_world_triplanar = true
	_scatter_chunked(rock_mesh, rock_mat, 260, false, "rock", 3)

	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.55
	bush_mesh.height = 1.1
	bush_mesh.radial_segments = 10
	bush_mesh.rings = 6
	var bush_mat := _std_mat(Color(0.70, 0.85, 0.65), 1.0, _tex("res://assets/textures/foliage.png"))
	_scatter_chunked(bush_mesh, bush_mat, 150, true, "bush", 2)

	# Пни (блок 2) — тем же скаттером, что камни.
	var stump_mesh := CylinderMesh.new()
	stump_mesh.top_radius = 0.24
	stump_mesh.bottom_radius = 0.30
	stump_mesh.height = 0.55
	stump_mesh.radial_segments = 9
	var stump_mat := _std_mat(Color(0.92, 0.86, 0.78), 1.0, _tex("res://assets/textures/bark.png"))
	_scatter_chunked(stump_mesh, stump_mat, 70, false, "stump")
	_build_logs()


func _scatter_chunked(mesh: Mesh, mat: Material, count: int, is_bush: bool, kind: String, zone_pref: int = -1) -> void:
	_scatter_defs[kind] = {"mesh": mesh, "mat": mat}
	var by_chunk := {}
	var tries := 0
	var placed_count := 0
	while placed_count < count and tries < count * 12:
		tries += 1
		var x := _rng.randf_range(REF_MIN.x + 4.0, REF_MAX.x - 4.0)
		var z := _rng.randf_range(REF_MIN.y + 4.0, REF_MAX.y - 4.0)
		if Vector2(x, z).distance_to(TerrainMath.CAMP_CENTER) < 3.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.VILLAGE_CENTER) < 21.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.FACTORY_POS) < 9.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.WAREHOUSE_POS) < 7.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.LAKE_CENTER) < 12.0:
			continue
		if TerrainMath.path_distance(x, z) < 2.0:
			continue
		# Этап 2: зональные предпочтения (камни — в горы, кусты — в лес).
		if zone_pref >= 0 and TerrainMath.zone_at(x, z) != zone_pref and _rng.randf() < 0.55:
			continue
		var gy := TerrainMath.height_at(x, z)
		var basis: Basis
		var pos: Vector3
		if is_bush:
			var s := Vector3(_rng.randf_range(0.8, 1.6), _rng.randf_range(0.55, 0.9), _rng.randf_range(0.8, 1.6))
			basis = Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(s)
			pos = Vector3(x, gy + 0.30 * s.y, z)
		else:
			var s := Vector3(_rng.randf_range(0.35, 1.5), _rng.randf_range(0.3, 0.9), _rng.randf_range(0.35, 1.5))
			basis = Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(s)
			pos = Vector3(x, gy + 0.18 * s.y, z)
		var key := _chunk_key(x, z)
		if not by_chunk.has(key):
			by_chunk[key] = []
		by_chunk[key].append(Transform3D(basis, pos))
		placed_count += 1
	for key in by_chunk.keys():
		# Узлы создаёт менеджер чанков из этих данных (этап 2).
		if not _chunk_tf.has(key):
			_chunk_tf[key] = {}
		if not _chunk_tf[key].has(kind):
			_chunk_tf[key][kind] = []
		for t in by_chunk[key]:
			_chunk_tf[key][kind].append(t)


## Валежник: лежащие стволы по лесу (блок 2; без коллизии — редкие).
func _build_logs() -> void:
	var log_mesh := CylinderMesh.new()
	log_mesh.top_radius = 0.13
	log_mesh.bottom_radius = 0.17
	log_mesh.height = 2.8
	log_mesh.radial_segments = 8
	var log_mat := _std_mat(Color(0.90, 0.83, 0.72), 1.0, _tex("res://assets/textures/bark.png"))
	_scatter_defs["log"] = {"mesh": log_mesh, "mat": log_mat}
	var placed := 0
	var tries := 0
	while placed < 26 and tries < 400:
		tries += 1
		var x := _rng.randf_range(REF_MIN.x + 6.0, REF_MAX.x - 6.0)
		var z := _rng.randf_range(REF_MIN.y + 6.0, REF_MAX.y - 6.0)
		if Vector2(x, z).distance_to(TerrainMath.LAKE_CENTER) < 13.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.CAMP_CENTER) < 6.0:
			continue
		if Vector2(x, z).distance_to(TerrainMath.VILLAGE_CENTER) < 24.0:
			continue
		if TerrainMath.path_distance(x, z) < 3.0:
			continue
		var sc := _rng.randf_range(0.8, 1.5)
		var basis := Basis.from_euler(Vector3(0, _rng.randf_range(0.0, TAU), PI * 0.5)).scaled(Vector3.ONE * sc)
		var lkey := _chunk_key(x, z)
		if not _chunk_tf.has(lkey):
			_chunk_tf[lkey] = {}
		if not _chunk_tf[lkey].has("log"):
			_chunk_tf[lkey]["log"] = []
		_chunk_tf[lkey]["log"].append(Transform3D(basis, TerrainMath.ground_pos(x, z, 0.16)))
		placed += 1


# ------------------------------------------------------------------ озеро

## Вода: плоскость на уровне WATER_Y в котловине (блок 2). Нормалями
## бежит рябь (uv1_offset крутит main), блик даёт низкое roughness.
func _build_lake() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(36.0, 36.0)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	_water_mat = StandardMaterial3D.new()
	_water_mat.albedo_color = Color(0.14, 0.32, 0.40, 0.78)
	_water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water_mat.roughness = 0.12
	_water_mat.metallic = 0.05
	var ntex := _tex("res://assets/textures/water_normal.png")
	if ntex != null:
		_water_mat.normal_enabled = true
		_water_mat.normal_texture = ntex
		_water_mat.normal_scale = 0.6
	_water_mat.uv1_scale = Vector3(5.0, 5.0, 0.0)
	_water_mat.set("texture_repeat", 1)
	var mi := MeshInstance3D.new()
	mi.name = "Lake"
	mi.mesh = plane
	mi.material_override = _water_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(TerrainMath.LAKE_CENTER.x, TerrainMath.WATER_Y, TerrainMath.LAKE_CENTER.y)
	add_child(mi)


# ------------------------------------------------------------------ лагерь

func _build_camp() -> void:
	var camp := Node3D.new()
	camp.name = "Camp"
	camp.position = TerrainMath.ground_pos(TerrainMath.CAMP_CENTER.x, TerrainMath.CAMP_CENTER.y)
	add_child(camp)

	var rock_mat := _std_mat(Color(0.90, 0.92, 0.95), 0.95, _tex("res://assets/textures/rock_diffuse.png"))
	_apply_pbr(rock_mat, "rock", 0.8)
	var wood_mat := _std_mat(Color(0.95, 0.90, 0.85), 0.8, _tex("res://assets/textures/wood.png"))
	_apply_pbr(wood_mat, "wood", 0.5)
	var bark_mat := _std_mat(Color(0.95, 0.90, 0.85), 1.0, _tex("res://assets/textures/bark.png"))
	_apply_pbr(bark_mat, "bark", 0.8)

	# Костёр: кольцо камней, поленья, тлеющие угли.
	var fire_pos := Vector3(0.8, 0, 0.5)
	var stone_mesh := SphereMesh.new()
	stone_mesh.radius = 0.5
	stone_mesh.height = 1.0
	stone_mesh.radial_segments = 8
	stone_mesh.rings = 5
	for i in 9:
		var ang := TAU * float(i) / 9.0
		var st := _mi(stone_mesh, rock_mat)
		var ss := _rng.randf_range(0.22, 0.34)
		st.scale = Vector3(ss, ss * 0.7, ss)
		st.position = fire_pos + Vector3(cos(ang) * 0.55, 0.08, sin(ang) * 0.55)
		st.rotation.y = _rng.randf_range(0.0, TAU)
		camp.add_child(st)
	var log_mesh := CylinderMesh.new()
	log_mesh.top_radius = 0.055
	log_mesh.bottom_radius = 0.065
	log_mesh.height = 0.85
	log_mesh.radial_segments = 7
	for i in 4:
		var lg := _mi(log_mesh, wood_mat)
		lg.position = fire_pos + Vector3(0, 0.10, 0)
		lg.rotation = Vector3(PI * 0.5, 0, TAU * float(i) / 4.0 + 0.4)
		camp.add_child(lg)
	var ember_mat := StandardMaterial3D.new()
	ember_mat.albedo_color = Color(0.25, 0.10, 0.06)
	ember_mat.emission_enabled = true
	ember_mat.emission = Color(1.0, 0.42, 0.10)
	ember_mat.emission_energy_multiplier = 1.6
	var ember_mesh := SphereMesh.new()
	ember_mesh.radius = 0.22
	ember_mesh.height = 0.3
	ember_mesh.radial_segments = 10
	ember_mesh.rings = 5
	var ember := _mi(ember_mesh, ember_mat)
	ember.position = fire_pos + Vector3(0, 0.08, 0)
	ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camp.add_child(ember)

	# Сидения-брёвна у костра.
	var seat_mesh := CylinderMesh.new()
	seat_mesh.top_radius = 0.14
	seat_mesh.bottom_radius = 0.15
	seat_mesh.height = 1.7
	seat_mesh.radial_segments = 9
	var seat1 := _mi(seat_mesh, bark_mat)
	seat1.position = fire_pos + Vector3(-1.5, 0.15, 0.9)
	seat1.rotation = Vector3(0, 0.7, PI * 0.5)
	camp.add_child(seat1)
	var seat2 := _mi(seat_mesh, bark_mat)
	seat2.position = fire_pos + Vector3(1.6, 0.15, -0.7)
	seat2.rotation = Vector3(0, -0.5, PI * 0.5)
	camp.add_child(seat2)

	# Свет костра: ночью греет лагерь (мерцание — в main.gd).
	fire_light = OmniLight3D.new()
	fire_light.name = "CampFireLight"
	fire_light.position = fire_pos + Vector3(0, 0.9, 0)
	fire_light.light_color = Color(1.0, 0.62, 0.30)
	fire_light.light_energy = 1.2
	fire_light.omni_range = 9.0
	fire_light.omni_attenuation = 1.2
	fire_light.shadow_enabled = false
	camp.add_child(fire_light)
