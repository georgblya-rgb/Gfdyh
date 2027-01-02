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
const AIM_POS := Vector3(0.0, -0.155, -0.48)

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

## --- ночная доработка (блок 3): прицеливание, магазин, фонарь, гильзы
var aiming: bool = false
var _aim_k: float = 0.0 ## 0 — от бедра, 1 — в прицеле (плавный переход)
var _base_fov: float = 72.0
var _time: float = 0.0
var _bob_t: float = 0.0
var _mag: Dictionary = {} ## патронов в магазине по ключам оружия
var _reloading: float = 0.0
var _reload_total: float = 1.6
var _spot: SpotLight3D
var _flashlight_on: bool = false
var _shells: Array = []
var _shell_mesh: CylinderMesh
var _scope_layer: CanvasLayer
var _scope_rect: TextureRect


func setup(p_data: WeaponData, camera: Camera3D, world: Node3D) -> void:
	_camera = camera
	_world = world
	if _camera != null:
		_camera.near = 0.05
		_base_fov = _camera.fov
		_build_flashlight()
	_build_scope()
	set_weapon(p_data)


func set_weapon(p_data: WeaponData) -> void:
	data = p_data
	_cooldown = 0.0
	_recoil = 0.0
	_flash_time = 0.0
	aiming = false
	_aim_k = 0.0
	_reloading = 0.0
	if data != null and not _mag.has(data.key):
		_mag[data.key] = _mag_size()
	if _camera != null:
		_camera.fov = _base_fov
	if _view_model != null and is_instance_valid(_view_model):
		if _view_model.get_parent() != null:
			_view_model.get_parent().remove_child(_view_model)
		_view_model.free()
	_build_view_model()


func _process(delta: float) -> void:
	_time += delta
	_cooldown = maxf(0.0, _cooldown - delta)
	_recoil = maxf(0.0, _recoil - delta * 5.0)
	if _reloading > 0.0:
		_reloading -= delta
		if _reloading <= 0.0:
			_finish_reload()
	# Прицеливание: FOV и позиция ствола плавно уходят в центр.
	var aim_target := 1.0 if (aiming and not blocked and data != null) else 0.0
	_aim_k = move_toward(_aim_k, aim_target, delta * 5.0)
	if _camera != null:
		_camera.fov = lerpf(_base_fov, _aim_fov(), _aim_k)
	var scoped := data != null and data.key == "sniper" and _aim_k > 0.55
	if _scope_rect != null and is_instance_valid(_scope_rect):
		_scope_rect.visible = scoped
	if _view_model != null:
		_view_model.visible = not scoped
		var spd := _player_speed()
		_bob_t += delta * (2.0 + spd * 0.6)
		var bob_amp := lerpf(0.014, 0.0035, _aim_k) * clampf(spd / 9.0, 0.0, 1.6)
		var bob := Vector2(sin(_bob_t) * bob_amp, absf(sin(_bob_t * 2.0)) * bob_amp * 0.7)
		var idle := Vector2(sin(_time * 0.9) * 0.0022, sin(_time * 1.3 + 1.0) * 0.0018) * (1.0 - _aim_k)
		var dip := 0.0
		if _reloading > 0.0 and _reload_total > 0.0:
			dip = sin(clampf(1.0 - _reloading / _reload_total, 0.0, 1.0) * PI)
		var pos := BASE_POS.lerp(AIM_POS, _aim_k) + Vector3(bob.x + idle.x, bob.y + idle.y - 0.17 * dip, _recoil * 0.085)
		pos.y += _recoil * 0.018
		_view_model.position = pos
		_view_model.rotation.x = _recoil * 0.055 + 0.55 * dip
	_update_shells(delta)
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
	if _cooldown > 0.0 or data == null or _camera == null or _reloading > 0.0:
		return false
	var msize := _mag_size()
	var cur := int(_mag.get(data.key, msize))
	if cur <= 0:
		if GameState.get_ammo(data.key) > 0:
			start_reload()
		_cooldown = 0.3
		no_ammo.emit(data.display_name)
		return false
	_mag[data.key] = cur - 1
	_cooldown = data.fire_interval * (1.0 - 0.10 * float(_upgrade_tier()))
	_recoil = 1.0
	Sfx.play_shot(data.key)
	_shoot_flash()
	_eject_shell()
	var kick := 0.014
	match data.key:
		"shotgun":
			kick = 0.030
		"sniper":
			kick = 0.035
	kicked.emit(kick * lerpf(1.0, 0.55, _aim_k))
	# Предупреждаем зверей о выстреле (см. Animal.alert_to_shot).
	get_tree().call_group("animals", "alert_to_shot", _camera.global_position)

	var space := _camera.get_world_3d().direct_space_state
	var from := _camera.global_position
	var base_dir := -_camera.global_transform.basis.z.normalized()
	var hit_any_animal := false
	var dmg := data.damage + _bonus_damage()
	var spread_mul := _spread_mult() * lerpf(1.0, 0.35, _aim_k)
	for pellet in data.pellets:
		var dir := base_dir
		if data.spread > 0.0:
			dir = (dir + Vector3(
				(randf() - 0.5) * data.spread * spread_mul,
				(randf() - 0.5) * data.spread * spread_mul,
				(randf() - 0.5) * data.spread * spread_mul)).normalized()
		var query := PhysicsRayQueryParameters3D.create(from, from + dir * data.range_m, RAY_MASK)
		query.collide_with_bodies = true
		query.collide_with_areas = false
		var result := space.intersect_ray(query)
		if result.is_empty():
			continue
		var pos: Vector3 = result["position"]
		var collider: Object = result["collider"]
		if collider is Animal:
			hit_any_animal = true
			var zone := (collider as Animal).get_hit_zone_name(int(result.get("shape", 0)))
			(collider as Animal).take_damage(dmg, zone)
			_spawn_puff(pos, Color(0.45, 0.05, 0.05, 0.85), 0.8)
		elif collider is Node and (collider as Node).is_in_group("trees"):
			_spawn_puff(pos, Color(0.48, 0.34, 0.18, 0.85), 0.9)
		else:
			_spawn_puff(pos)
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


func _spawn_puff(pos: Vector3, color: Color = Color(0.72, 0.66, 0.55, 0.8), size_mul: float = 1.0) -> void:
	if _world == null:
		return
	if _puff_mesh == null:
		_puff_mesh = SphereMesh.new()
		_puff_mesh.radius = 0.5
		_puff_mesh.height = 1.0
		_puff_mesh.radial_segments = 8
		_puff_mesh.rings = 5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = _puff_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * 0.12 * size_mul
	_world.add_child(mi)
	_puffs.append({"node": mi, "mat": mat, "t": 0.0, "size": size_mul, "a0": color.a})


func _update_puffs(delta: float) -> void:
	for i in range(_puffs.size() - 1, -1, -1):
		var puff: Dictionary = _puffs[i]
		puff["t"] = float(puff["t"]) + delta
		var t: float = puff["t"]
		var node: MeshInstance3D = puff["node"]
		var mat: StandardMaterial3D = puff["mat"]
		if is_instance_valid(node):
			var grow := (0.12 + t * 0.55) * float(puff.get("size", 1.0))
			node.scale = Vector3.ONE * grow
			node.position.y += delta * 0.25
		if mat != null:
			mat.albedo_color.a = clampf(float(puff.get("a0", 0.8)) * (1.0 - t / 0.35), 0.0, 0.8)
		if t >= 0.35:
			if is_instance_valid(node):
				node.queue_free()
			_puffs.remove_at(i)


# -------------------------------------------------- блок 3: ADS/магазин/etc

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			set_aiming(mb.pressed)


## Прицеливание вкл/выкл (ПКМ держит main/weapon._input, сенсор — кнопка HUD).
func set_aiming(v: bool) -> void:
	aiming = v


## 0..1 — насколько «в прицеле» сейчас ствол (для чувствительности обзора).
func get_aim_factor() -> float:
	return _aim_k


## Патронов в магазине текущего ствола.
func get_magazine() -> int:
	if data == null:
		return 0
	return int(_mag.get(data.key, _mag_size()))


func is_reloading() -> bool:
	return _reloading > 0.0


## Доля перезарядки 0..1 (кольцо на сенсорной кнопке «Перезарядка»).
func reload_frac() -> float:
	if _reloading > 0.0 and _reload_total > 0.0:
		return clampf(1.0 - _reloading / _reload_total, 0.0, 1.0)
	return 0.0


## Перезарядка из общего запаса патронов (GameState.ammo).
func start_reload() -> bool:
	if _reloading > 0.0 or data == null:
		return false
	var msize := _mag_size()
	var cur := int(_mag.get(data.key, msize))
	if cur >= msize or GameState.get_ammo(data.key) <= 0:
		return false
	_reload_total = data.reload_time * (1.0 - 0.15 * float(_upgrade_tier()))
	_reloading = _reload_total
	if Sfx.has_method("play_reload"):
		Sfx.call("play_reload")
	return true


func _finish_reload() -> void:
	if data == null:
		return
	var msize := _mag_size()
	var cur := int(_mag.get(data.key, msize))
	var need := msize - cur
	var taken := 0
	while taken < need and GameState.spend_ammo(data.key):
		taken += 1
	_mag[data.key] = cur + taken


## Фонарь на стволе (T / сенсор). Возвращает новое состояние.
func toggle_flashlight() -> bool:
	_flashlight_on = not _flashlight_on
	if _spot != null and is_instance_valid(_spot):
		_spot.light_energy = 3.2 if _flashlight_on else 0.0
	return _flashlight_on


func _build_flashlight() -> void:
	if _camera == null:
		return
	_spot = SpotLight3D.new()
	_spot.name = "Flashlight"
	_spot.position = Vector3(0.16, -0.14, -0.05)
	_spot.light_energy = 0.0
	_spot.spot_range = 45.0
	_spot.spot_angle = 27.0
	_spot.spot_attenuation = 1.2
	_spot.light_color = Color(1.0, 0.95, 0.84)
	_spot.shadow_enabled = false
	_camera.add_child(_spot)


func _mag_size() -> int:
	if data == null or data.mag_size <= 0:
		return 12
	return data.mag_size


func _aim_fov() -> float:
	if data == null:
		return _base_fov
	match data.key:
		"sniper":
			return 13.0
		"shotgun":
			return 60.0
		_:
			return 54.0


## Тир улучшений из GameState.weapon_upgrades (блок 4); до него — 0.
func _upgrade_tier() -> int:
	if data == null:
		return 0
	var up = GameState.get("weapon_upgrades")
	if up is Dictionary:
		var per: Variant = (up as Dictionary).get(data.key, null)
		if per is Dictionary:
			return clampi(int((per as Dictionary).get("tier", 0)), 0, 2)
	return 0


func _bonus_damage() -> int:
	var tier := _upgrade_tier()
	if data != null and data.key == "sniper":
		return tier * 2
	return tier


func _spread_mult() -> float:
	if data == null:
		return 1.0
	return maxf(0.55, 1.0 - 0.18 * float(_upgrade_tier()))


func _player_speed() -> float:
	if _camera == null:
		return 0.0
	var p := _camera.get_parent()
	if p != null:
		p = p.get_parent()
	if p != null:
		var v = p.get("velocity")
		if v is Vector3:
			var vv := v as Vector3
			return Vector2(vv.x, vv.z).length()
	return 0.0


## Выброс гильзы: латунная гильза с физикой-параметрами, живёт ~1.1 с.
func _eject_shell() -> void:
	if _world == null or _camera == null:
		return
	if _shell_mesh == null:
		_shell_mesh = CylinderMesh.new()
		_shell_mesh.top_radius = 0.006
		_shell_mesh.bottom_radius = 0.006
		_shell_mesh.height = 0.032
		_shell_mesh.radial_segments = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.62, 0.25)
	mat.metallic = 0.8
	mat.roughness = 0.35
	var mi := MeshInstance3D.new()
	mi.mesh = _shell_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(mi)
	var basis := _camera.global_transform.basis
	mi.global_position = _camera.global_position + basis.x * 0.16 - basis.y * 0.13 - basis.z * 0.35
	var vel := basis.x * randf_range(0.9, 1.5) + basis.y * randf_range(1.3, 2.0) - basis.z * randf_range(0.1, 0.5)
	_shells.append({"node": mi, "vel": vel, "t": 0.0,
		"spin": Vector3(randf_range(-9.0, 9.0), randf_range(-9.0, 9.0), randf_range(-9.0, 9.0))})
	if _shells.size() > 24:
		var old: Dictionary = _shells.pop_front()
		if is_instance_valid(old.get("node")):
			(old["node"] as Node).queue_free()


func _update_shells(delta: float) -> void:
	for i in range(_shells.size() - 1, -1, -1):
		var sh: Dictionary = _shells[i]
		sh["t"] = float(sh["t"]) + delta
		var node: MeshInstance3D = sh["node"]
		if is_instance_valid(node):
			var vel: Vector3 = sh["vel"]
			vel.y -= 9.8 * delta
			sh["vel"] = vel
			node.global_position += vel * delta
			var sp: Vector3 = sh["spin"]
			node.rotation += sp * delta
			if float(sh["t"]) > 0.9:
				var k := clampf(1.0 - (float(sh["t"]) - 0.9) / 0.25, 0.0, 1.0)
				node.scale = Vector3.ONE * k
		if float(sh["t"]) >= 1.15:
			if is_instance_valid(node):
				node.queue_free()
			_shells.remove_at(i)


## Оверлей оптики снайперки (чёрный круг + перекрестие), рисуется кодом.
func _build_scope() -> void:
	_scope_layer = CanvasLayer.new()
	_scope_layer.name = "ScopeLayer"
	_scope_layer.layer = 50
	add_child(_scope_layer)
	_scope_rect = TextureRect.new()
	_scope_rect.name = "Scope"
	_scope_rect.texture = _make_scope_texture()
	_scope_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_scope_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_scope_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope_rect.visible = false
	_scope_layer.add_child(_scope_rect)


func _make_scope_texture() -> Texture2D:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := float(size) * 0.5
	var r := c - 4.0
	for y in size:
		for x in size:
			var dx := float(x) - c
			var dy := float(y) - c
			var d := sqrt(dx * dx + dy * dy)
			var col := Color(0, 0, 0, 0)
			if d > r:
				col = Color(0, 0, 0, 0.98)
			elif d > r - 5.0:
				col = Color(0.04, 0.04, 0.04, 1.0)
			elif x == size / 2 or y == size / 2:
				col = Color(0, 0, 0, 0.9)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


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
	m.set("texture_repeat", 1)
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
