class_name Player
extends CharacterBody3D
## Игрок от первого лица. Цифры из старого кода (pt):
## скорость 9, бег x1.7, глаз 1.7, здоровье 100, реген 7/с через 4 с без урона,
## возрождение в лагере (0, 30) — координаты x/z, высота берётся от террейна.

signal health_changed(health: float, max_health: float)
signal died
## Шаг сделан (для звуков шагов в main/Sfx). sprint — бежит ли.
signal footstep(sprint: bool)

const SPEED := 9.0
## Этап 2: множитель скорости от веса рюкзака (ставит main) и запрет бега.
var load_mult: float = 1.0
var allow_sprint: bool = true
const RUN_MULT := 1.7
const EYE_HEIGHT := 1.7
const MAX_HEALTH := 100.0
const REGEN_RATE := 7.0
const REGEN_DELAY := 4.0
const RESPAWN_XZ := Vector2(0.0, 30.0)
const MOUSE_SENS := 0.0022
const PITCH_LIMIT := 1.4
const CROUCH_EYE := 1.02
const CROUCH_SPEED := 0.55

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

## Присед (C / сенсорная кнопка): ниже глаз, медленнее, тише — звери
## замечают слабее (см. Animal._sense_update).
var crouching: bool = false
var _crouch_latch: bool = false
## Уровень шума 0..1 для слуха животных: стоит 0, шаг ~0.5, бег 1, присед x0.35.
var noise_level: float = 0.0
var sprinting_now: bool = false
var _cap: CapsuleShape3D
var _body_cs: CollisionShape3D
var _prev_pos := Vector3.ZERO
var _stride_acc: float = 0.0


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
		_cap = cap
		_body_cs = cs
	_prev_pos = global_position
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
	var sprint := (Input.is_action_pressed("run") or _touch_sprint) and not crouching and allow_sprint
	sprinting_now = sprint
	var speed := SPEED * (RUN_MULT if sprint else 1.0) * load_mult
	if crouching:
		speed *= CROUCH_SPEED

	# Движение относительно взгляда камеры (только yaw, без pitch). Раньше
	# считалось от базиса тела, а тело не вращается (вращается pivot) —
	# джойстик и WASD шли по мировым осям. Покрыто тестом stick_to_world.
	var wish := stick_to_world(move, yaw) * speed
	velocity.x = wish.x
	velocity.z = wish.y
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y -= 9.8 * delta
	var before_pos := global_position
	move_and_slide()
	global_position = TerrainMath.clamp_to_map(global_position)
	_update_posture(delta)
	_update_noise_and_steps(before_pos)


## Плавный присед: глаз и капсула ниже/короче.
func _update_posture(delta: float) -> void:
	crouching = _crouch_latch
	var k := 1.0 - exp(-delta * 10.0)
	var eye_target := CROUCH_EYE if crouching else EYE_HEIGHT
	if pivot != null:
		pivot.position.y = lerpf(pivot.position.y, eye_target, k)
	if _cap != null and _body_cs != null:
		var h_target := 1.25 if crouching else 1.8
		_cap.height = lerpf(_cap.height, h_target, k)
		_body_cs.position.y = _cap.height * 0.5


## Шум для слуха зверей + шаги по пройденной дистанции.
func _update_noise_and_steps(before_pos: Vector3) -> void:
	var moved := Vector2(global_position.x - before_pos.x, global_position.z - before_pos.z).length()
	var hspeed := Vector2(velocity.x, velocity.z).length()
	var target := 0.0
	if moved > 0.001 and is_on_floor():
		target = 1.0 if sprinting_now else 0.5
		if crouching:
			target *= 0.35
	noise_level = lerpf(noise_level, target, 0.35)
	_stride_acc += moved
	var stride := 3.4 if sprinting_now else (1.7 if crouching else 2.5)
	if _stride_acc >= stride and hspeed > 0.4:
		_stride_acc = 0.0
		footstep.emit(sprinting_now)
	_prev_pos = global_position


## Переключить присед (клавиша C ставит main, сенсор — кнопка HUD).
func toggle_crouch() -> void:
	set_crouch(not _crouch_latch)


## Установить присед явно (сенсорная кнопка-тумблер HUD).
func set_crouch(v: bool) -> void:
	_crouch_latch = v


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


## Джойстик/клавиатура (вправо, вперёд) -> мировое направление (x, z)
## при горизонтальном повороте камеры yaw (радианы). Вперёд = туда, куда
## смотрит камера; pitch на движение не влияет.
static func stick_to_world(stick: Vector2, yaw_rad: float) -> Vector2:
	var fwd := Vector2(-sinf(yaw_rad), -cosf(yaw_rad))
	var right := Vector2(cosf(yaw_rad), -sinf(yaw_rad))
	return right * stick.x + fwd * stick.y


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
