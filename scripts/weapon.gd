class_name WeaponController
extends Node3D
## Оружие от первого лица: raycast-стрельба по WeaponData, отдача камеры,
## вспышка выстрела, пыль в точке попадания, звук через автозагрузку Sfx.
## Модель ствола — процедурная ЗАГЛУШКА из примитивов (см. ASSETS_TODO.txt):
## сюда потом ляжет настоящий .glb от первого лица.

signal hit_confirmed
signal no_ammo(weapon_name: String)
signal kicked(pitch_rad: float)

const RAY_MASK := 1 | 4 ## слои 1 (мир) и 3 (животные)
const BASE_POS := Vector3(0.34, -0.30, -0.62)

var data: WeaponData
var fire_requested: bool = false
var blocked: bool = true

var _camera: Camera3D
var _world: Node3D
var _cooldown: float = 0.0
var _recoil: float = 0.0
var _flash_time: float = 0.0
var _flash_base_scale: float = 1.0
var _view_model: Node3D
var _muzzle: Marker3D
var _flash: MeshInstance3D
var _flash_light: OmniLight3D
var _puffs: Array = []
var _puff_mesh: SphereMesh


func setup(p_data: WeaponData, camera: Camera3D, world: Node3D) -> void:
	_camera = camera
	_world = world
	if _camera != null:
		_camera.near = 0.05
	set_weapon(p_data)


func set_weapon(p_data: WeaponData) -> void:
	data = p_data
	_cooldown = 0.0
	_recoil = 0.0
	_flash_time = 0.0
	if _view_model != null and is_instance_valid(_view_model):
		if _view_model.get_parent() != null:
			_view_model.get_parent().remove_child(_view_model)
		_view_model.free()
	_build_view_model()


func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_recoil = maxf(0.0, _recoil - delta * 5.0)
	if _view_model != null:
		_view_model.position = BASE_POS + Vector3(0, _recoil * 0.018, _recoil * 0.085)
		_view_model.rotation.x = _recoil * 0.055
	if _flash_time > 0.0:
		_flash_time -= delta
		var k := clampf(_flash_time / 0.045, 0.0, 1.0)
		if _flash != null:
			_flash.visible = _flash_time > 0.0
			_flash.scale = Vector3.ONE * _flash_base_scale * (0.65 + 0.55 * k)
		if _flash_light != null:
			_flash_light.light_energy = 3.2 * k
	_update_puffs(delta)
	if fire_requested and not blocked:
		try_fire()


func try_fire() -> bool:
	if _cooldown > 0.0 or data == null or _camera == null:
		return false
	if not GameState.spend_ammo(data.key):
		_cooldown = 0.3
		no_ammo.emit(data.display_name)
		return false
	_cooldown = data.fire_interval
	_recoil = 1.0
	Sfx.play_shot(data.key)
	_shoot_flash()
	var kick := 0.014
	match data.key:
		"shotgun":
			kick = 0.030
		"sniper":
			kick = 0.035
	kicked.emit(kick)
	# Предупреждаем зверей о выстреле (см. Animal.alert_to_shot).
	get_tree().call_group("animals", "alert_to_shot", _camera.global_position)

	var space := _camera.get_world_3d().direct_space_state
	var from := _camera.global_position
	var base_dir := -_camera.global_transform.basis.z.normalized()
	var hit_any_animal := false
	for pellet in data.pellets:
		var dir := base_dir
		if data.spread > 0.0:
			dir = (dir + Vector3(
				(randf() - 0.5) * data.spread,
				(randf() - 0.5) * data.spread,
				(randf() - 0.5) * data.spread)).normalized()
		var query := PhysicsRayQueryParameters3D.create(from, from + dir * data.range_m, RAY_MASK)
		query.collide_with_bodies = true
		query.collide_with_areas = false
		var result := space.intersect_ray(query)
		if result.is_empty():
			continue
		var pos: Vector3 = result["position"]
		_spawn_puff(pos)
		var collider: Object = result["collider"]
		if collider is Animal:
			hit_any_animal = true
			(collider as Animal).take_damage(data.damage)
	if hit_any_animal:
		hit_confirmed.emit()
	return true


func _shoot_flash() -> void:
	_flash_time = 0.045
	var fs := 1.0
	if data != null and data.pellets > 1:
		fs = 1.45
	elif data != null and data.key == "sniper":
		fs = 1.25
	_flash_base_scale = fs
	if _flash != null:
		_flash.visible = true
		_flash.rotation.z = randf() * TAU
		_flash.scale = Vector3.ONE * fs
	if _flash_light != null:
		_flash_light.light_energy = 3.2


func _spawn_puff(pos: Vector3) -> void:
	if _world == null:
		return
	if _puff_mesh == null:
		_puff_mesh = SphereMesh.new()
		_puff_mesh.radius = 0.5
		_puff_mesh.height = 1.0
		_puff_mesh.radial_segments = 8
		_puff_mesh.rings = 5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.66, 0.55, 0.8)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = _puff_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * 0.12
	_world.add_child(mi)
	_puffs.append({"node": mi, "mat": mat, "t": 0.0})


func _update_puffs(delta: float) -> void:
	for i in range(_puffs.size() - 1, -1, -1):
		var puff: Dictionary = _puffs[i]
		puff["t"] = float(puff["t"]) + delta
		var t: float = puff["t"]
		var node: MeshInstance3D = puff["node"]
		var mat: StandardMaterial3D = puff["mat"]
		if is_instance_valid(node):
			var grow := 0.12 + t * 0.55
			node.scale = Vector3.ONE * grow
			node.position.y += delta * 0.25
		if mat != null:
			mat.albedo_color.a = clampf(0.8 * (1.0 - t / 0.35), 0.0, 0.8)
		if t >= 0.35:
			if is_instance_valid(node):
				node.queue_free()
			_puffs.remove_at(i)


# ------------------------------------------------------- модель (заглушка)

func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	return null


func _mat(color: Color, rough: float, tex: Texture2D = null, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if tex != null:
		m.albedo_texture = tex
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metallic
	m.texture_repeat = BaseMaterial3D.TEXTURE_REPEAT_ENABLED
	# Оружие всегда поверх мира: не клиппит в стены на близких дистанциях.
	m.no_depth_test = true
	m.render_priority = 5
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bot
	mesh.height = h
	mesh.radial_segments = 10
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Настоящий .glb ствола: длина у Quaternius-моделей идёт по +X
## (ствол — в +X, проверено по геометрии файлов), поэтому holder
## поворачиваем на +90° вокруг Y: +X -> -Z (куда смотрит игрок).
func _build_external_viewmodel() -> bool:
	if data == null:
		return false
	var path := "res://assets/models/weapons/%s.glb" % data.key
	if not ResourceLoader.exists(path):
		return false
	var res := ResourceLoader.load(path) as PackedScene
	if res == null:
		return false
	var inst := res.instantiate()
	if not (inst is Node3D):
		inst.queue_free()
		return false
	var model := inst as Node3D
	var targets := {"rifle": 0.95, "shotgun": 0.95, "sniper": 1.20}
	var target_len: float = targets.get(data.key, 0.95)
	var holder := Node3D.new()
	holder.name = "ExtModel"
	holder.rotation.y = PI * 0.5
	_view_model.add_child(holder)
	holder.add_child(model)
	var aabb := ModelFitter.combined_aabb(model)
	if aabb.size.x < 0.01:
		holder.queue_free()
		return false
	var s := target_len / aabb.size.x
	model.scale = Vector3.ONE * s
	var center := aabb.get_center()
	model.position = Vector3(-center.x, -center.y, -center.z) * s
	ModelFitter.disable_shadows(model)
	_make_viewmodel_on_top(model)
	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0.02, -target_len * 0.5)
	_view_model.add_child(_muzzle)
	return true


func _make_viewmodel_on_top(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat := mi.get_surface_override_material(i)
				if mat == null:
					mat = mi.mesh.surface_get_material(i)
				if mat is BaseMaterial3D:
					var dup := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
					dup.no_depth_test = true
					dup.render_priority = 5
					mi.set_surface_override_material(i, dup)
	for child in node.get_children():
		_make_viewmodel_on_top(child)


func _build_flash_equipment() -> void:
	# Вспышка выстрела (квад с текстурой, материал не зависит от света).
	var flash_mesh := QuadMesh.new()
	flash_mesh.size = Vector2(0.36, 0.36)
	var flash_mat := StandardMaterial3D.new()
	var flash_tex := _load_tex("res://assets/textures/muzzle_flash.png")
	if flash_tex != null:
		flash_mat.albedo_texture = flash_tex
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	flash_mat.no_depth_test = true
	flash_mat.render_priority = 10
	_flash = MeshInstance3D.new()
	_flash.name = "MuzzleFlash"
	_flash.mesh = flash_mesh
	_flash.material_override = flash_mat
	var mp := _muzzle.position if _muzzle != null else Vector3.ZERO
	_flash.position = mp + Vector3(0, 0, -0.04)
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	_view_model.add_child(_flash)

	_flash_light = OmniLight3D.new()
	_flash_light.name = "MuzzleLight"
	_flash_light.position = mp
	_flash_light.light_color = Color(1.0, 0.70, 0.35)
	_flash_light.light_energy = 0.0
	_flash_light.omni_range = 7.0
	_flash_light.omni_attenuation = 1.5
	_flash_light.shadow_enabled = false
	_view_model.add_child(_flash_light)


func _build_view_model() -> void:
	_view_model = Node3D.new()
	_view_model.name = "ViewModel"
	_view_model.position = BASE_POS
	add_child(_view_model)
	if _build_external_viewmodel():
		_build_flash_equipment()
		return

	var metal := _mat(Color(0.16, 0.17, 0.18), 0.45, null, 0.85)
	var metal_dark := _mat(Color(0.10, 0.10, 0.11), 0.55, null, 0.7)
	var wood := _mat(Color(0.95, 0.88, 0.80), 0.8, _load_tex("res://assets/textures/wood.png"))

	var key := data.key if data != null else "rifle"
	var barrel_len := 0.50
	if key == "shotgun":
		barrel_len = 0.42
	elif key == "sniper":
		barrel_len = 0.68

	# Ствольная коробка и приклад (ствол смотрит в -Z).
	_box(_view_model, Vector3(0.075, 0.115, 0.44), Vector3(0, 0, -0.02), metal)
	_box(_view_model, Vector3(0.065, 0.14, 0.38), Vector3(0, -0.045, 0.30), wood, Vector3(0.16, 0, 0))
	_box(_view_model, Vector3(0.05, 0.13, 0.07), Vector3(0, -0.11, 0.10), metal_dark, Vector3(-0.35, 0, 0))
	_box(_view_model, Vector3(0.055, 0.15, 0.09), Vector3(0, -0.12, -0.10), metal_dark, Vector3(0.12, 0, 0))
	# Цевье; у дробовика — подвижное цевье помпы.
	_box(_view_model, Vector3(0.07, 0.075, 0.30), Vector3(0, 0.0, -0.34), wood)
	if key == "shotgun":
		_box(_view_model, Vector3(0.075, 0.085, 0.16), Vector3(0, -0.005, -0.38), wood)
	# Ствол и дульный срез.
	var barrel_z := -0.24 - barrel_len * 0.5 + 0.06
	_cyl(_view_model, 0.016, 0.018, barrel_len, Vector3(0, 0.035, barrel_z), metal, Vector3(PI * 0.5, 0, 0))
	var tip_z := barrel_z - barrel_len * 0.5
	_cyl(_view_model, 0.024, 0.024, 0.07, Vector3(0, 0.035, tip_z + 0.02), metal_dark, Vector3(PI * 0.5, 0, 0))
	# Прицельные приспособления.
	_box(_view_model, Vector3(0.012, 0.045, 0.012), Vector3(0, 0.075, tip_z + 0.05), metal_dark)
	_box(_view_model, Vector3(0.05, 0.03, 0.02), Vector3(0, 0.07, 0.14), metal_dark)
	if key == "sniper":
		# Оптический прицел: труба + крепления.
		_cyl(_view_model, 0.028, 0.028, 0.26, Vector3(0, 0.115, -0.06), metal_dark, Vector3(PI * 0.5, 0, 0))
		_box(_view_model, Vector3(0.03, 0.05, 0.03), Vector3(0, 0.075, -0.14), metal_dark)
		_box(_view_model, Vector3(0.03, 0.05, 0.03), Vector3(0, 0.075, 0.02), metal_dark)

	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0.035, tip_z - 0.03)
	_view_model.add_child(_muzzle)

	_build_flash_equipment()
