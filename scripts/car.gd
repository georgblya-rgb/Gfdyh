class_name Car
extends CharacterBody3D
## Внедорожник: 2400$, макс. скорость 32, разгон 36, поворот 1.9 (старый код vn,
## задний ход до -11). Сесть/выйти — F или сенсорная кнопка (вызывает main).
## Модель — настоящий Kenney SUV (.glb, CC0) с автоподгонкой роста;
## если файла нет — процедурный внедорожник из примитивов.

const PRICE := 2400
const MAX_SPEED := 32.0
const REVERSE_SPEED := -11.0
const ACCEL := 36.0
const TURN := 1.9
const MODEL_PATH := "res://assets/models/vehicles/suv.glb"

var driving: bool = false
var heading: float = 0.0
var speed: float = 0.0

var _player: Player
var _camera: Camera3D
var _touch_drive := Vector2.ZERO ## (руль вправо+, газ+), ставит main из джойстика
var _model_root: Node3D


func setup(player: Player, camera: Camera3D) -> void:
	_player = player
	_camera = camera
	collision_layer = 1
	collision_mask = 1
	floor_snap_length = 0.5
	var cs := CollisionShape3D.new()
	cs.name = "Body"
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 1.4, 3.6)
	cs.shape = box
	cs.position = Vector3(0, 0.85, 0)
	add_child(cs)
	_build_model()
	visible = GameState.has_car


func set_touch_drive(v: Vector2) -> void:
	_touch_drive = v


func forward_vec() -> Vector3:
	return Vector3(sin(heading), 0.0, cos(heading))


func is_player_near(dist: float = 5.0) -> bool:
	if _player == null:
		return false
	var a := Vector2(_player.global_position.x, _player.global_position.z)
	var b := Vector2(global_position.x, global_position.z)
	return a.distance_to(b) <= dist


func park_near(pos: Vector3) -> void:
	driving = false
	speed = 0.0
	heading = 0.0
	rotation.y = 0.0
	var p := Vector3(pos.x + 2.5, 0.0, pos.z + 4.0)
	p.y = TerrainMath.height_at(p.x, p.z) + 0.2
	p = TerrainMath.clamp_to_map(p, 4.0)
	p.y = TerrainMath.height_at(p.x, p.z) + 0.2
	global_position = p
	visible = true
	GameState.has_car = true
	GameState.save()


func park_at_camp() -> void:
	park_near(Vector3(0.0, 0.0, 30.0))


func enter() -> void:
	if _player == null:
		return
	driving = true
	speed = 0.0
	var dir := _player.get_look_direction()
	dir.y = 0.0
	if dir.length() > 0.01:
		heading = atan2(dir.x, dir.z)
	rotation.y = heading
	visible = true
	_player.frozen = true


func exit_to_player() -> void:
	driving = false
	speed = 0.0
	if _player == null:
		return
	var fwd := forward_vec()
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var exit_pos := global_position + right * 2.4 + fwd * 0.5
	exit_pos = TerrainMath.clamp_to_map(exit_pos, 2.0)
	exit_pos.y = TerrainMath.height_at(exit_pos.x, exit_pos.z) + 0.3
	_player.global_position = exit_pos
	_player.velocity = Vector3.ZERO
	var to_car := global_position - exit_pos
	to_car.y = 0.0
	if to_car.length() > 0.01:
		_player.yaw = atan2(-to_car.x, -to_car.z)
	_player.pitch = 0.0
	_player.look(Vector2.ZERO)
	_player.frozen = false


func _physics_process(delta: float) -> void:
	if not driving:
		return
	var kb_steer := (1.0 if Input.is_action_pressed("move_left") else 0.0) \
		- (1.0 if Input.is_action_pressed("move_right") else 0.0)
	var kb_gas := (1.0 if Input.is_action_pressed("move_forward") else 0.0) \
		- (1.0 if Input.is_action_pressed("move_back") else 0.0)
	var steer := clampf(kb_steer - _touch_drive.x, -1.0, 1.0)
	var gas := clampf(kb_gas + _touch_drive.y, -1.0, 1.0)
	heading += steer * TURN * delta * (0.4 + minf(1.0, absf(speed) / 8.0))
	speed += gas * ACCEL * delta
	speed *= exp(-delta * 3.7)
	speed = clampf(speed, REVERSE_SPEED, MAX_SPEED)
	var fwd := forward_vec()
	velocity.x = fwd.x * speed
	velocity.z = fwd.z * speed
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y -= 9.8 * delta
	move_and_slide()
	global_position = TerrainMath.clamp_to_map(global_position, 3.0)
	rotation.y = heading
	if _player != null:
		_player.global_position = global_position


func _process(delta: float) -> void:
	if not driving or _camera == null:
		return
	var fwd := forward_vec()
	var desired := global_position - fwd * 7.0 + Vector3(0, 3.2, 0)
	var ground_y := TerrainMath.height_at(desired.x, desired.z) + 2.1
	if desired.y < ground_y:
		desired.y = ground_y
	var k := 1.0 - exp(-delta * 9.0)
	_camera.global_position = _camera.global_position.lerp(desired, k)
	var target := global_position + Vector3(0, 1.2, 0)
	if _camera.global_position.distance_to(target) > 0.2:
		_camera.look_at(target, Vector3.UP)


# -------------------------------------------------------------- модель

func _build_model() -> void:
	_model_root = Node3D.new()
	_model_root.name = "Model"
	add_child(_model_root)
	var inst := ModelFitter.load_scene(MODEL_PATH)
	if inst != null and inst is Node3D:
		var node3d := inst as Node3D
		_model_root.add_child(node3d)
		if ModelFitter.fit_height(node3d, 1.85) > 0.0:
			return
		_model_root.remove_child(node3d)
		node3d.queue_free()
	_build_procedural_suv()


func _tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	return null


func _build_procedural_suv() -> void:
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.28, 0.36, 0.22)
	body_mat.roughness = 0.55
	body_mat.metallic = 0.25
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.35, 0.48, 0.58)
	glass_mat.roughness = 0.2
	glass_mat.metallic = 0.4
	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color(0.08, 0.08, 0.09)
	tyre_mat.roughness = 0.95
	var light_mat := StandardMaterial3D.new()
	light_mat.albedo_color = Color(1.0, 0.95, 0.75)
	light_mat.emission_enabled = true
	light_mat.emission = Color(1.0, 0.9, 0.6)
	light_mat.emission_energy_multiplier = 0.6

	_add_box(Vector3(1.9, 0.75, 4.3), Vector3(0, 0.85, 0), body_mat)
	_add_box(Vector3(1.7, 0.7, 2.1), Vector3(0, 1.55, -0.25), glass_mat)
	_add_box(Vector3(1.75, 0.12, 2.2), Vector3(0, 1.95, -0.25), body_mat)
	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = 0.38
	wheel_mesh.bottom_radius = 0.38
	wheel_mesh.height = 0.28
	wheel_mesh.radial_segments = 14
	for wp in [Vector3(-0.95, 0.38, 1.45), Vector3(0.95, 0.38, 1.45),
			Vector3(-0.95, 0.38, -1.45), Vector3(0.95, 0.38, -1.45)]:
		var w := MeshInstance3D.new()
		w.mesh = wheel_mesh
		w.material_override = tyre_mat
		w.position = wp
		w.rotation.z = PI * 0.5
		_model_root.add_child(w)
	# Машина у Kenney-модели смотрит в +Z; процедурной задаём тот же фронт.
	_add_box(Vector3(0.42, 0.22, 0.08), Vector3(-0.6, 0.95, 2.16), light_mat)
	_add_box(Vector3(0.42, 0.22, 0.08), Vector3(0.6, 0.95, 2.16), light_mat)


func _add_box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	_model_root.add_child(mi)
