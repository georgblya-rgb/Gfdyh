class_name WorldBuilder
extends Node3D
## Строит мир: землю 400x400 м (высоты и коллизия — из TerrainMath),
## ~240 сосен, траву, камни и кусты MultiMesh чанками по 25 м по всей карте,
## костёр в лагере (0, 30). Деревня строится отдельно (scripts/village.gd).

const REF_MIN := Vector2(-200.0, -200.0)
const REF_MAX := Vector2(200.0, 200.0)
const CHUNK := 25.0
const TREE_TARGET := 240
const GROUND_RES := 200

var fire_light: OmniLight3D
var _water_mat: StandardMaterial3D
var tree_positions: PackedVector3Array = PackedVector3Array()

var _rng := RandomNumberGenerator.new()


## Сколько чанков загружено (этап 2): до чанкового рефактора карта — один кусок.
func chunk_counts() -> Dictionary:
	return {"loaded": 1, "total": 1}


func build() -> Dictionary:
	_rng.seed = 20270101
	_build_terrain()
	_build_lake()
	_build_trees()
	_build_grass()
	_build_rocks_and_bushes()
	_build_camp()
	return {"fire_light": fire_light, "tree_positions": tree_positions, "water_mat": _water_mat}


# -------------------------------------------------------------- материалы

func _tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	return null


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

	# Группируем по чанкам 25 м: ключ -> {"0": [...], "1": [...]} по типам,
	# плюс общий список для тел коллизий.
	var chunks := {}
	var chunks_col := {}
	for p in placed:
		var key := _chunk_key(p.x, p.z)
		if not chunks.has(key):
			chunks[key] = {}
			chunks_col[key] = []
		var type_key := "fb"
		var s := _rng.randf_range(0.8, 1.35)
		if use_glb:
			var roll := _rng.randf()
			if roll < 0.18:
				type_key = "birch" ## 4-й вид: берёза рядом с соснами
				s = _rng.randf_range(0.85, 1.2)
			else:
				var ti := 0
				if part_sets.size() > 1 and _rng.randf() < 0.45:
					ti = 1
				type_key = str(ti)
				var target_h := _rng.randf_range(6.5, 9.5)
				s = target_h / float(part_sets[ti]["height"])
		var item := {"pos": p, "s": s, "rot": _rng.randf_range(0.0, TAU)}
		if not chunks[key].has(type_key):
			chunks[key][type_key] = []
		chunks[key][type_key].append(item)
		chunks_col[key].append(item)
	for key in chunks.keys():
		var entry: Dictionary = chunks[key]
		for type_key in entry.keys():
			var items: Array = entry[type_key]
			if type_key == "fb":
				_add_multimesh_part(items, trunk_mesh, trunk_mat, Vector3(0, 1.4, 0), key)
				_add_multimesh_part(items, cone1, foliage_mat, Vector3(0, 3.6, 0), key)
				_add_multimesh_part(items, cone2, foliage_mat, Vector3(0, 5.2, 0), key)
			elif type_key == "birch":
				_add_multimesh_part(items, birch_trunk, birch_mat, Vector3(0, 1.7, 0), key)
				_add_multimesh_part(items, birch_crown1, birch_leaf, Vector3(0, 3.9, 0), key)
				_add_multimesh_part(items, birch_crown2, birch_leaf, Vector3(0.3, 5.0, 0.2), key)
			else:
				var ps: Dictionary = part_sets[int(type_key)]
				for part in ps["parts"]:
					_add_multimesh_part_tf(items, part["mesh"], null, part["transform"], key)
		var body := StaticBody3D.new()
		body.name = "Trees_" + key
		body.collision_layer = 1
		body.collision_mask = 0
		for item in chunks_col[key]:
			var p2: Vector3 = item["pos"]
			var s2: float = item["s"]
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.32 * minf(s2, 2.0)
			cyl.height = 3.0 * minf(s2, 2.0)
			cs.shape = cyl
			cs.position = p2 + Vector3(0, 1.5 * minf(s2, 2.0), 0)
			body.add_child(cs)
		add_child(body)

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


func _add_multimesh_part_tf(items: Array, mesh: Mesh, mat: Material, part_tf: Transform3D, chunk_key: String) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		var item: Dictionary = items[i]
		var p: Vector3 = item["pos"]
		var s: float = item["s"]
		var rot: float = item["rot"]
		var base := Transform3D(Basis(Vector3.UP, rot).scaled(Vector3.ONE * s), p)
		mm.set_instance_transform(i, base * part_tf)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	var parts: PackedStringArray = chunk_key.split(",")
	var cx := REF_MIN.x + (float(parts[0]) + 0.5) * CHUNK
	var cz := REF_MIN.y + (float(parts[1]) + 0.5) * CHUNK
	var center := Vector3(cx, 4.0, cz)
	mmi.custom_aabb = AABB(center - Vector3(CHUNK * 0.75, 2.0, CHUNK * 0.75), Vector3(CHUNK * 1.5, 10.0, CHUNK * 1.5))
	add_child(mmi)


func _add_multimesh_part(items: Array, mesh: Mesh, mat: Material, local_offset: Vector3, chunk_key: String) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		var item: Dictionary = items[i]
		var p: Vector3 = item["pos"]
		var s: float = item["s"]
		var rot: float = item["rot"]
		var base := Transform3D(Basis(Vector3.UP, rot).scaled(Vector3.ONE * s), p)
		var t := base * Transform3D(Basis.IDENTITY, local_offset)
		mm.set_instance_transform(i, t)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	var parts: PackedStringArray = chunk_key.split(",")
	var cx := REF_MIN.x + (float(parts[0]) + 0.5) * CHUNK
	var cz := REF_MIN.y + (float(parts[1]) + 0.5) * CHUNK
	var center := Vector3(cx, 4.0, cz)
	mmi.custom_aabb = AABB(center - Vector3(CHUNK * 0.75, 2.0, CHUNK * 0.75), Vector3(CHUNK * 1.5, 10.0, CHUNK * 1.5))
	add_child(mmi)


# ------------------------------------------------------------------ трава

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
	var tex := _tex("res://assets/textures/grass_blades.png")
	var mat: Material = null
	if tex != null:
		# Трава качается ветром (блок 2): фаза — от позиции экземпляра MultiMesh,
		# alpha-тест discard'ом (без сортировки; края сглаживает MSAA).
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, specular_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
void vertex() {
	vec2 ip = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xz;
	float bend = VERTEX.y * VERTEX.y;
	float ph = ip.x * 0.35 + ip.y * 0.27;
	VERTEX.x += (sin(TIME * 1.6 + ph) + 0.5 * sin(TIME * 3.1 + ph * 1.7)) * 0.18 * bend;
	VERTEX.z += cos(TIME * 1.3 + ph * 1.31) * 0.12 * bend;
}
void fragment() {
	vec4 c = texture(tex, UV);
	if (c.a < 0.45) {
		discard;
	}
	ALBEDO = c.rgb;
	ROUGHNESS = 1.0;
}
"""
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("tex", tex)
		mat = sm
	else:
		var std := StandardMaterial3D.new()
		std.albedo_color = Color(1, 1, 1)
		std.roughness = 1.0
		std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		std.alpha_scissor_threshold = 0.45
		std.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat = std
	var mesh := _make_cross_mesh()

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
			var transforms: Array[Transform3D] = []
			var target := int((x1 - x0) * (z1 - z0) * density)
			var guard := 0
			while transforms.size() < target and guard < target * 4:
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
				var s := _rng.randf_range(0.7, 1.25)
				var sy := _rng.randf_range(0.8, 1.35)
				var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * sy, s))
				var pos := TerrainMath.ground_pos(x, z, -0.03)
				transforms.append(Transform3D(basis, pos))
			if not transforms.is_empty():
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = mesh
				mm.instance_count = transforms.size()
				for i in transforms.size():
					mm.set_instance_transform(i, transforms[i])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.material_override = mat
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var center := Vector3((x0 + x1) * 0.5, 1.0, (z0 + z1) * 0.5)
				mmi.custom_aabb = AABB(center - Vector3(CHUNK, 1.0, CHUNK), Vector3(CHUNK * 2.0, 4.0, CHUNK * 2.0))
				add_child(mmi)
			z0 += CHUNK
		x0 += CHUNK


# --------------------------------------------------------- камни и кусты

func _build_rocks_and_bushes() -> void:
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.5
	rock_mesh.height = 1.0
	rock_mesh.radial_segments = 10
	rock_mesh.rings = 6
	var rock_mat := _std_mat(Color(0.62, 0.65, 0.68), 0.95, _tex("res://assets/textures/ground_diffuse.png"))
	_scatter_chunked(rock_mesh, rock_mat, 260, false)

	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.55
	bush_mesh.height = 1.1
	bush_mesh.radial_segments = 10
	bush_mesh.rings = 6
	var bush_mat := _std_mat(Color(0.70, 0.85, 0.65), 1.0, _tex("res://assets/textures/foliage.png"))
	_scatter_chunked(bush_mesh, bush_mat, 150, true)

	# Пни (блок 2) — тем же скаттером, что камни.
	var stump_mesh := CylinderMesh.new()
	stump_mesh.top_radius = 0.24
	stump_mesh.bottom_radius = 0.30
	stump_mesh.height = 0.55
	stump_mesh.radial_segments = 9
	var stump_mat := _std_mat(Color(0.92, 0.86, 0.78), 1.0, _tex("res://assets/textures/bark.png"))
	_scatter_chunked(stump_mesh, stump_mat, 70, false)
	_build_logs()


func _scatter_chunked(mesh: Mesh, mat: Material, count: int, is_bush: bool) -> void:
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
		var transforms: Array = by_chunk[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = transforms.size()
		for idx in transforms.size():
			mm.set_instance_transform(idx, transforms[idx])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		var parts: PackedStringArray = key.split(",")
		var cx := REF_MIN.x + (float(parts[0]) + 0.5) * CHUNK
		var cz := REF_MIN.y + (float(parts[1]) + 0.5) * CHUNK
		var center := Vector3(cx, 2.0, cz)
		mmi.custom_aabb = AABB(center - Vector3(CHUNK, 3.0, CHUNK), Vector3(CHUNK * 2.0, 10.0, CHUNK * 2.0))
		add_child(mmi)


## Валежник: лежащие стволы по лесу (блок 2; без коллизии — редкие).
func _build_logs() -> void:
	var log_mesh := CylinderMesh.new()
	log_mesh.top_radius = 0.13
	log_mesh.bottom_radius = 0.17
	log_mesh.height = 2.8
	log_mesh.radial_segments = 8
	var log_mat := _std_mat(Color(0.90, 0.83, 0.72), 1.0, _tex("res://assets/textures/bark.png"))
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
		var mi := _mi(log_mesh, log_mat)
		mi.position = TerrainMath.ground_pos(x, z, 0.16)
		mi.rotation = Vector3(0, _rng.randf_range(0.0, TAU), PI * 0.5)
		mi.scale = Vector3.ONE * _rng.randf_range(0.8, 1.5)
		add_child(mi)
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

	var rock_mat := _std_mat(Color(0.55, 0.57, 0.60), 0.95, _tex("res://assets/textures/ground_diffuse.png"))
	var wood_mat := _std_mat(Color(0.95, 0.90, 0.85), 1.0, _tex("res://assets/textures/wood.png"))
	var bark_mat := _std_mat(Color(0.95, 0.90, 0.85), 1.0, _tex("res://assets/textures/bark.png"))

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
