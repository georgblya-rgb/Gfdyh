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
## --- блок 5: фары, пыль, подвеска, мотор
var _spot_l: SpotLight3D
var _spot_r: SpotLight3D
var _lights_override: int = -1 ## -1 авто (ночь), 0 выкл, 1 вкл; тумблер L
var _dust: GPUParticles3D
var _engine: AudioStreamPlayer3D
var _last_gas: float = 0.0
var _last_steer: float = 0.0
var _time: float = 0.0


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
	_build_lights()
	_build_dust()
	_build_engine()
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
	_last_gas = 0.0
	_last_steer = 0.0
	var dir := _player.get_look_direction()
	dir.y = 0.0
	if dir.length() > 0.01:
		heading = atan2(dir.x, dir.z)
	rotation.y = heading
	visible = true
	_player.frozen = true


## Выход без застревания (блок 5): пробуем 8 сторон вокруг машины и берём
## первую, куда влезает капсула игрока (без пересечений со зданиями/деревьями).
func exit_to_player() -> void:
	driving = false
	speed = 0.0
	if _player == null:
		return
	var fwd := forward_vec()
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var exit_pos := _find_exit_spot(fwd, right)
	_player.global_position = exit_pos
	_player.velocity = Vector3.ZERO
	var to_car := global_position - exit_pos
	to_car.y = 0.0
	if to_car.length() > 0.01:
		_player.yaw = atan2(-to_car.x, -to_car.z)
	_player.pitch = 0.0
	_player.look(Vector2.ZERO)
	_player.frozen = false


func _find_exit_spot(fwd: Vector3, right: Vector3) -> Vector3:
	var space := _player.get_world_3d().direct_space_state
	var f2 := Vector2(fwd.x, fwd.z)
	var r2 := Vector2(right.x, right.z)
	var dirs2: Array[Vector2] = [r2, -r2, f2, -f2,
		(r2 + f2).normalized(), (r2 - f2).normalized(), (-r2 + f2).normalized(), (-r2 - f2).normalized()]
	var radii := [2.4, 2.4, 3.2, 3.2, 2.9, 2.9, 2.9, 2.9]
	var fallback := Vector3.ZERO
	for i in dirs2.size():
		var d2: Vector2 = dirs2[i]
		var p := Vector3(global_position.x + d2.x * radii[i], 0.0, global_position.z + d2.y * radii[i])
		p = TerrainMath.clamp_to_map(p, 2.0)
		p.y = TerrainMath.height_at(p.x, p.z) + 0.3
		if i == 0:
			fallback = p
		var q := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.7
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.9, 0))
		q.collision_mask = 1
		q.exclude = [_player.get_rid()]
		if space.intersect_shape(q).is_empty():
			return p
	return fallback


## Фары: тумблер L (действие headlights ставит main) или авто-ночь.
func toggle_headlights() -> void:
	_lights_override = 0 if _effective_lights_on() else 1


func _effective_lights_on() -> bool:
	if _lights_override >= 0:
		return _lights_override == 1
	var phase := GameState.day_clock / GameState.DAY_LENGTH
	return (1.0 - smoothstep(-0.06, 0.28, sin(phase * TAU))) > 0.4


func _build_lights() -> void:
	for sx in [-0.62, 0.62]:
		var sp := SpotLight3D.new()
		sp.name = "Headlight"
		sp.position = Vector3(sx, 1.02, 2.02)
		sp.rotation.y = PI ## светим в +Z (морда машины), спот лупит вдоль -Z
		sp.spot_range = 40.0
		sp.spot_angle = 24.0
		sp.spot_attenuation = 1.1
		sp.light_color = Color(1.0, 0.93, 0.78)
		sp.light_energy = 0.0
		sp.shadow_enabled = false
		_model_root.add_child(sp)
		if sx < 0.0:
			_spot_l = sp
		else:
			_spot_r = sp


## Пыль из-под колёс при езде по суше (блок 5).
func _build_dust() -> void:
	_dust = GPUParticles3D.new()
	_dust.name = "Dust"
	_dust.amount = 42
	_dust.lifetime = 0.75
	_dust.emitting = false
	_dust.position = Vector3(0, 0.3, -2.1)
	_dust.visibility_aabb = AABB(Vector3(-6, -2, -8), Vector3(12, 6, 12))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.45, -1.0)
	pm.spread = 28.0
	pm.gravity = Vector3(0, 0.35, 0)
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.6
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.85, 0.12, 0.5)
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.35))
	curve.add_point(Vector2(0.4, 1.0))
	curve.add_point(Vector2(1.0, 1.7))
	var ctex := CurveTexture.new()
	ctex.curve = curve
	pm.scale_curve = ctex
	_dust.process_material = pm
	var mesh := SphereMesh.new()
	mesh.radius = 0.32
	mesh.height = 0.64
	mesh.radial_segments = 7
	mesh.rings = 5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.70, 0.58, 0.26)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	_dust.draw_pass_1 = mesh
	add_child(_dust)


## Звук мотора: луп из Sfx, тон — по скорости и газу.
func _build_engine() -> void:
	_engine = AudioStreamPlayer3D.new()
	_engine.name = "Engine"
	_engine.bus = "SfxBus"
	_engine.max_distance = 70.0
	_engine.volume_db = -15.0
	var es = Sfx.get("engine_loop")
	if es is AudioStream:
		_engine.stream = es as AudioStream
	add_child(_engine)


func _physics_process(delta: float) -> void:
	if not driving:
		return
	var kb_steer := (1.0 if Input.is_action_pressed("move_left") else 0.0) \
		- (1.0 if Input.is_action_pressed("move_right") else 0.0)
	var kb_gas := (1.0 if Input.is_action_pressed("move_forward") else 0.0) \
		- (1.0 if Input.is_action_pressed("move_back") else 0.0)
	if InputMap.has_action("headlights") and Input.is_action_just_pressed("headlights"):
		toggle_headlights()
	var steer := clampf(kb_steer - _touch_drive.x, -1.0, 1.0)
	var gas := clampf(kb_gas + _touch_drive.y, -1.0, 1.0)
	_last_gas = gas
	_last_steer = steer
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
	# Пыль и мотор (блок 5).
	if _dust != null:
		_dust.emitting = absf(speed) > 4.0 and is_on_floor()
	if _engine != null:
		if not _engine.playing:
			_engine.play()
		_engine.pitch_scale = 0.65 + absf(speed) / MAX_SPEED * 0.95 + absf(gas) * 0.12


func _process(delta: float) -> void:
	_time += delta
	_update_visuals(delta)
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


## Подвеска: кузов кренится от газа и поворота, на ходу пружинит по мелочи.
## Фары: энергия плавно к целевому состоянию (ночь/тумблер L).
func _update_visuals(delta: float) -> void:
	if _model_root != null:
		var spd_k := clampf(absf(speed) / MAX_SPEED, 0.0, 1.0) if driving else 0.0
		var pitch_t := -0.045 * _last_gas if driving else 0.0
		var roll_t := clampf(_last_steer * absf(speed) * 0.0035, -0.07, 0.07) if driving else 0.0
		var k := 1.0 - exp(-delta * 6.0)
		_model_root.rotation.x = lerpf(_model_root.rotation.x, pitch_t, k)
		_model_root.rotation.z = lerpf(_model_root.rotation.z, roll_t, k)
		_model_root.position.y = absf(sin(_time * 9.0)) * 0.02 * spd_k
	var energy_t := 3.4 if _effective_lights_on() else 0.0
	for sp in [_spot_l, _spot_r]:
		if sp != null and is_instance_valid(sp):
			sp.light_energy = lerpf(sp.light_energy, energy_t, 1.0 - exp(-delta * 7.0))
	if _engine != null and not driving and _engine.playing:
		_engine.stop()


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
