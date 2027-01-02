class_name Dog
extends CharacterBody3D
## Собака-помощник (блок 4): покупается в магазине за 600$, бежит за игроком.
## Находит раненую добычу (здоровье ниже максимального) в радиусе 80 м,
## подбегает к ней и лает (сигнал found_wounded -> подсказка в HUD/main);
## метка цели уходит на миникарту (main._update_minimap).
## Модель — ПОМЕЧЕННАЯ ЗАГЛУШКА из примитивов; настоящий .glb ляжет в
## assets/models/animals/dog.glb и подхватится сам (см. ASSETS_TODO.txt).

signal found_wounded(pos: Vector3)

const FOLLOW_DIST := 3.4
const SEARCH_RADIUS := 80.0
const SPEED := 9.0
const MODEL_PATH := "res://assets/models/animals/dog.glb"
const DOG_HEIGHT := 0.62

var _player: Node3D
var _target: Animal
var _scan_t: float = 0.0
var _bark_t: float = 0.0
var _rig: Node3D
var _tail: Node3D
var _legs: Array[Node3D] = []
var _phase: float = 0.0


func setup(player: Node3D, _world: Node3D) -> void:
	_player = player
	# Слой 8: собака не мешает прицелу (маска оружия 1|4) и не толкает игрока.
	collision_layer = 8
	collision_mask = 1
	floor_snap_length = 0.45
	var cs := CollisionShape3D.new()
	cs.name = "Body"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 0.9
	cs.shape = cap
	cs.position = Vector3(0, 0.5, 0)
	add_child(cs)
	_build_model()
	if is_instance_valid(_player):
		global_position = _player.global_position + Vector3(2.0, 0.3, 2.0)


## Позиция найденной раненой добычи для миникарты (INF — никого не нашла).
func get_found_pos() -> Vector3:
	if is_instance_valid(_target) and _target.state != Animal.State.DEAD:
		return _target.global_position
	return Vector3.INF


func _wounded_target() -> bool:
	return is_instance_valid(_target) and _target.state != Animal.State.DEAD \
		and _target.health < _target.data.health


func _physics_process(delta: float) -> void:
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.7
		_find_wounded()
	var goal := Vector3.ZERO
	var goal_valid := false
	var stop_dist := FOLLOW_DIST
	if _wounded_target():
		goal = _target.global_position
		goal_valid = true
		stop_dist = 1.3
		_bark_t -= delta
		if _bark_t <= 0.0:
			_bark_t = 2.5
			found_wounded.emit(goal)
			if Sfx.has_method("play_bark"):
				Sfx.call("play_bark")
	elif is_instance_valid(_player):
		var pp := _player.global_position
		var to_p := global_position - pp
		to_p.y = 0.0
		if to_p.length() > FOLLOW_DIST:
			goal = pp
			goal_valid = true
	var desired := Vector3.ZERO
	if goal_valid:
		var to_goal := goal - global_position
		to_goal.y = 0.0
		var d := to_goal.length()
		if d > stop_dist:
			desired = to_goal.normalized() * SPEED * clampf(d / 6.0, 0.35, 1.0)
	var accel := 1.0 - exp(-delta * 5.0)
	velocity.x = lerpf(velocity.x, desired.x, accel)
	velocity.z = lerpf(velocity.z, desired.z, accel)
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y -= 9.8 * delta
	move_and_slide()
	global_position = TerrainMath.clamp_to_map(global_position, 4.0)
	var hspeed := Vector2(velocity.x, velocity.z).length()
	if hspeed > 0.3:
		var target_yaw := atan2(-velocity.x, -velocity.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-delta * 8.0))
		_phase += delta * hspeed * 1.6
		var amp := clampf(hspeed / SPEED, 0.0, 1.0) * 0.55
		var offsets := [0.0, PI, PI, 0.0]
		for i in _legs.size():
			_legs[i].rotation.x = sin(_phase + offsets[i]) * amp
	if _rig != null:
		_rig.position.y = absf(sin(_phase)) * 0.04 * clampf(hspeed / SPEED, 0.0, 1.0)
	if _tail != null:
		_tail.rotation.y = sin(_phase * 2.2) * (0.45 if hspeed > 1.0 else 0.7)


## Ближайший раненый зверь в радиусе поиска.
func _find_wounded() -> void:
	var best: Animal = null
	var best_d := SEARCH_RADIUS
	for a in get_tree().get_nodes_in_group("animals"):
		if not is_instance_valid(a) or a.data == null:
			continue
		if a.state == Animal.State.DEAD or a.health >= a.data.health:
			continue
		var d := Vector2(a.global_position.x - global_position.x,
			a.global_position.z - global_position.z).length()
		if d < best_d:
			best_d = d
			best = a
	_target = best


# ------------------------------------------------------------------ модель

func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r * 0.85
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = 8
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_model() -> void:
	if ResourceLoader.exists(MODEL_PATH):
		var res := ResourceLoader.load(MODEL_PATH) as PackedScene
		if res != null:
			var inst := res.instantiate()
			if inst is Node3D:
				_rig = inst as Node3D
				_rig.name = "Rig_GLB"
				add_child(_rig)
				ModelFitter.fit_height(_rig, DOG_HEIGHT)
				return
	# ЗАГЛУШКА из примитивов (собака смотрит в -Z).
	_rig = Node3D.new()
	_rig.name = "Rig_PLACEHOLDER_Dog"
	add_child(_rig)
	var coat := _mat(Color(0.46, 0.33, 0.20))
	var coat_dark := _mat(Color(0.32, 0.22, 0.14))
	var tan := _mat(Color(0.68, 0.53, 0.36))
	var dark := _mat(Color(0.14, 0.11, 0.09))
	_box(_rig, Vector3(0.30, 0.34, 0.64), Vector3(0, 0.52, 0.02), coat)
	var neck := Node3D.new()
	neck.position = Vector3(0, 0.60, -0.30)
	_rig.add_child(neck)
	_box(neck, Vector3(0.24, 0.26, 0.30), Vector3(0, 0.06, -0.08), coat)
	_box(neck, Vector3(0.16, 0.16, 0.24), Vector3(0, -0.03, -0.30), tan)
	_box(neck, Vector3(0.08, 0.08, 0.07), Vector3(0, -0.01, -0.44), dark)
	_box(neck, Vector3(0.07, 0.18, 0.05), Vector3(-0.13, 0.20, -0.02), coat_dark, Vector3(0, 0, 0.35))
	_box(neck, Vector3(0.07, 0.18, 0.05), Vector3(0.13, 0.20, -0.02), coat_dark, Vector3(0, 0, -0.35))
	_legs.clear()
	for lp in [Vector3(-0.11, 0.42, -0.22), Vector3(0.11, 0.42, -0.22), Vector3(-0.11, 0.42, 0.24), Vector3(0.11, 0.42, 0.24)]:
		var pivot := Node3D.new()
		pivot.name = "LegPivot"
		pivot.position = lp
		_rig.add_child(pivot)
		_cyl(pivot, 0.045, 0.42, Vector3(0, -0.21, 0), coat)
		_legs.append(pivot)
	_tail = Node3D.new()
	_tail.name = "TailPivot"
	_tail.position = Vector3(0, 0.62, 0.34)
	_tail.rotation.x = -0.7
	_rig.add_child(_tail)
	_cyl(_tail, 0.028, 0.30, Vector3(0, -0.13, 0), tan)
	var label := Label3D.new()
	label.name = "PlaceholderLabel"
	label.text = "СОБАКА · ЗАГЛУШКА"
	label.font_size = 80
	label.pixel_size = 0.0035
	label.modulate = Color(1.0, 0.82, 0.35)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = Vector3(0, 1.15, 0)
	_rig.add_child(label)
