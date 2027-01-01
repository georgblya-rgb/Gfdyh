class_name Player
extends CharacterBody3D
## Игрок от первого лица. Цифры из старого кода (pt):
## скорость 9, бег x1.7, глаз 1.7, здоровье 100, реген 7/с через 4 с без урона,
## возрождение в лагере (0, 30) — координаты x/z, высота берётся от террейна.

signal health_changed(health: float, max_health: float)
signal died

const SPEED := 9.0
const RUN_MULT := 1.7
const EYE_HEIGHT := 1.7
const MAX_HEALTH := 100.0
const REGEN_RATE := 7.0
const REGEN_DELAY := 4.0
const RESPAWN_XZ := Vector2(0.0, 30.0)
const MOUSE_SENS := 0.0022
const PITCH_LIMIT := 1.4

var health: float = MAX_HEALTH
## Замораживает движение и обзор (меню, посадка в машину в будущем).
var frozen: bool = false
var camera: Camera3D
var pivot: Node3D
var yaw: float = 0.0
var pitch: float = 0.0

var _now: float = 0.0
var _last_damage_at: float = -999.0
var _touch_move := Vector2.ZERO ## (strafe, forward), ставит HUD
var _touch_sprint: bool = false


func _ready() -> void:
	floor_snap_length = 0.45
	collision_layer = 2
	collision_mask = 1
	if not has_node("Body"):
		var cs := CollisionShape3D.new()
		cs.name = "Body"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.8
		cs.shape = cap
		cs.position = Vector3(0, 0.9, 0)
		add_child(cs)
	if not has_node("CameraPivot"):
		var p := Node3D.new()
		p.name = "CameraPivot"
		p.position = Vector3(0, EYE_HEIGHT, 0)
		add_child(p)
		var cam := Camera3D.new()
		cam.name = "Camera"
		cam.fov = 72.0
		cam.far = 700.0
		p.add_child(cam)
	pivot = get_node("CameraPivot") as Node3D
	camera = get_node("CameraPivot/Camera") as Camera3D
	_apply_rotation()


func _physics_process(delta: float) -> void:
	_now += delta
	# Реген: 7/с после 4 секунд без урона (работает и под меню — паузы мира нет).
	if health < MAX_HEALTH and _now - _last_damage_at > REGEN_DELAY:
		var before := health
		health = minf(MAX_HEALTH, health + REGEN_RATE * delta)
		if health != before:
			health_changed.emit(health, MAX_HEALTH)
	if frozen:
		velocity = Vector3.ZERO
		return

	var kb := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var move := Vector2(kb.x, -kb.y) ## (strafe вправо, вперёд)
	if _touch_move.length() > 0.05:
		move = _touch_move
	if move.length() > 1.0:
		move = move.normalized()
	var sprint := Input.is_action_pressed("run") or _touch_sprint
	var speed := SPEED * (RUN_MULT if sprint else 1.0)

	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var wish := (fwd * move.y + right * move.x) * speed
	velocity.x = wish.x
	velocity.z = wish.z
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y -= 9.8 * delta
	move_and_slide()
	global_position = TerrainMath.clamp_to_map(global_position)


func _input(event: InputEvent) -> void:
	if frozen:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		# Защита от выбросов при (пере)захвате мыши, как в старом коде.
		if absf(mm.relative.x) > 120.0 or absf(mm.relative.y) > 120.0:
			return
		look(mm.relative * MOUSE_SENS)


## Поворот камеры на delta в радианах: x — yaw, y — pitch.
func look(delta_rad: Vector2) -> void:
	if frozen:
		return
	yaw -= delta_rad.x
	pitch = clampf(pitch - delta_rad.y, -PITCH_LIMIT, PITCH_LIMIT)
	_apply_rotation()


func _apply_rotation() -> void:
	if pivot != null:
		pivot.rotation = Vector3(pitch, yaw, 0.0)


## Сенсорный джойстик: v = (вправо, вперёд), длина <= 1.
func set_touch_move(v: Vector2, sprint: bool = false) -> void:
	_touch_move = v
	_touch_sprint = sprint


func take_damage(amount: float) -> void:
	if amount <= 0.0 or frozen or health <= 0.0:
		return
	health = maxf(0.0, health - amount)
	_last_damage_at = _now
	health_changed.emit(health, MAX_HEALTH)
	if health <= 0.0:
		died.emit()
		respawn()


func respawn() -> void:
	health = MAX_HEALTH
	_last_damage_at = _now
	velocity = Vector3.ZERO
	global_position = TerrainMath.ground_pos(RESPAWN_XZ.x, RESPAWN_XZ.y, 0.3)
	yaw = 0.0
	pitch = 0.0
	_apply_rotation()
	health_changed.emit(health, MAX_HEALTH)


func get_look_direction() -> Vector3:
	if camera != null:
		return -camera.global_transform.basis.z.normalized()
	return -global_transform.basis.z
