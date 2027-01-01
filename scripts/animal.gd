class_name Animal
extends CharacterBody3D
## Животное: конечный автомат ИИ отдых/еда -> прогулка -> тревога -> бегство
## (или атака у агрессивных), реакция на игрока и на выстрелы.
## Параметры — из Resource AnimalData (data/animals/*.tres).
##
## ВНИМАНИЕ (заглушка): модели с анимациями в проекте пока нет, поэтому
## _build_placeholder_deer() собирает стилизованного оленя из примитивов
## с пивотами ног/шеи/головы/ушей. Когда положите настоящий .glb
## (см. ASSETS_TODO.txt), замените только эту функцию на загрузку модели,
## а ИИ и анимация положений пивотов останутся как есть.

signal died(animal: Animal, meat_added: int)

enum State { IDLE, GRAZE, WALK, ALERT, FLEE, ATTACK, DEAD }

var data: AnimalData
var health: int = 2
var state: State = State.WALK

var _player: Node3D
var _home := Vector3.ZERO
var _target := Vector3.ZERO
var _state_time: float = 0.0
var _far_t: float = 0.0 ## этап 2: троттлинг чувств дальних животных
var _track_acc: float = 0.0
var _drop_acc: float = 0.0
var _main_ref: Node = null
var _state_duration: float = 3.0
var _walk_phase: float = 0.0
var _flash_time: float = 0.0
var _dead_time: float = 0.0
var _far_anim_acc: float = 0.0 ## этап 3: редкое обновление анимации далёких
var _blood_burst: GPUParticles3D = null ## этап 3: переиспользуемая вспышка крови
var _now: float = 0.0
var _threat_pos := Vector3.ZERO
var _threat_time: float = 0.0
## --- блок 1 (ночь): чувства, ранение, атака с телеграфом
var _suspicion: float = 0.0 ## 0..1: зрение/слух/запах копят подозрение
var _leg_slow_time: float = 0.0 ## раненые ноги: скорость x0.6 на 3 с
var _attack_phase: int = 0 ## 0 — телеграф, 1 — рывок/удар, 2 — откат
var _attack_timer: float = 0.0
var _charge_dir := Vector3.ZERO
var _charge_hit_done: bool = false
var _blood_acc: float = 0.0
var _prev_pos := Vector3.ZERO
var golden: bool = false
var harvested: bool = false ## туша разделана игроком (этап 2)
var giant: bool = false      ## особо крупный зверь (этап 2, финал квестов)


## Особо крупный зверь (этап 2): больше, крепче, мяса в разы больше.
func apply_giant() -> void:
	giant = true
	scale = Vector3.ONE * 2.2
	health = data.health * 8


## Сколько мяса даст разделка этой туши.
func meat_total() -> int:
	var n := data.meat_amount
	if golden:
		n *= 2
	if giant:
		n *= 4
	return n ## редкий золотой зверь (ставит main до setup)
var _ear_flick_at: float = 2.0
var _ear_flick_time: float = 0.0
var _photo_hold: bool = false
var _rng := RandomNumberGenerator.new()

var _external: bool = false
var _anim_player: AnimationPlayer
var _rig: Node3D
var _neck: Node3D
var _head: Node3D
var _legs: Array[Node3D] = []
var _ear_l: Node3D
var _ear_r: Node3D
var _tail: Node3D
var _voice: AudioStreamPlayer3D
var _label3d: Label3D ## подпись-заглушка (видна только вблизи)
var _mats: Array[StandardMaterial3D] = []


func setup(p_data: AnimalData, player: Node3D, home_center: Vector3) -> void:
	_rng.randomize()
	data = p_data
	health = data.health
	_player = player
	_home = home_center
	collision_layer = 4
	collision_mask = 1
	floor_snap_length = 0.45
	var cs := CollisionShape3D.new()
	cs.name = "Body"
	var cap := CapsuleShape3D.new()
	match data.key:
		"rabbit":
			cap.radius = 0.22
			cap.height = 0.75
			cs.position = Vector3(0, 0.38, 0)
		"boar":
			cap.radius = 0.50
			cap.height = 1.7
			cs.position = Vector3(0, 0.85, 0)
		"bear":
			cap.radius = 0.62
			cap.height = 2.3
			cs.position = Vector3(0, 1.15, 0)
		_:
			cap.radius = 0.42
			cap.height = 1.9
			cs.position = Vector3(0, 0.95, 0)
	cs.shape = cap
	add_child(cs)
	_add_zone_shapes()
	_build_model_dispatch()
	_prev_pos = _home
	add_to_group("animals")
	_enter_state(State.GRAZE)


## Зоны попадания: порядок детей 0=Body, 1=Head, 2=Legs — weapon.gd
## читает индекс формы из результата raycast (см. get_hit_zone_name).
func _add_zone_shapes() -> void:
	var head := CollisionShape3D.new()
	head.name = "Head"
	var hs := SphereShape3D.new()
	var legs := CollisionShape3D.new()
	legs.name = "Legs"
	var ls := BoxShape3D.new()
	match data.key:
		"rabbit":
			hs.radius = 0.16
			head.position = Vector3(0, 0.52, -0.28)
			ls.size = Vector3(0.30, 0.35, 0.45)
			legs.position = Vector3(0, 0.18, 0)
		"boar":
			hs.radius = 0.30
			head.position = Vector3(0, 0.95, -0.85)
			ls.size = Vector3(0.70, 0.60, 1.10)
			legs.position = Vector3(0, 0.30, 0)
		"bear":
			hs.radius = 0.36
			head.position = Vector3(0, 1.45, -0.95)
			ls.size = Vector3(0.85, 0.70, 1.30)
			legs.position = Vector3(0, 0.35, 0)
		_:
			hs.radius = 0.27
			head.position = Vector3(0, 1.55, -0.80)
			ls.size = Vector3(0.55, 0.70, 1.00)
			legs.position = Vector3(0, 0.35, 0)
	head.shape = hs
	legs.shape = ls
	add_child(head)
	add_child(legs)


## Зона по индексу CollisionShape3D из raycast-результата оружия.
func get_hit_zone_name(shape_idx: int) -> String:
	match clampi(shape_idx, 0, 2):
		1:
			return "head"
		2:
			return "legs"
		_:
			return "body"


func set_photo_hold(value: bool) -> void:
	_photo_hold = value


func _enter_state(s: State) -> void:
	state = s
	_state_time = 0.0
	match s:
		State.IDLE:
			_state_duration = _rng.randf_range(2.0, 4.5)
		State.GRAZE:
			_state_duration = _rng.randf_range(3.0, 6.0)
		State.WALK:
			_state_duration = 14.0
			_pick_target()
		State.ALERT:
			_state_duration = 0.35
		State.FLEE:
			_state_duration = 2.0
		State.ATTACK:
			_state_duration = 30.0
		State.DEAD:
			_state_duration = 0.0
	if s == State.ATTACK:
		_attack_phase = 0
		_attack_timer = _telegraph_time()
		_charge_hit_done = false
		_charge_dir = Vector3.ZERO
	if s == State.FLEE:
		_alert_neighbors()
	_play_state_animation()


func _physics_process(delta: float) -> void:
	# Подпись-заглушка видна только вблизи (этап 1): не светится сквозь лес.
	if _label3d != null and is_instance_valid(_label3d):
		var cam := get_viewport().get_camera_3d()
		_label3d.visible = cam != null and cam.global_position.distance_squared_to(_label3d.global_position) < 484.0
	_now += delta
	if state == State.DEAD:
		_dead_time += delta
		if _rig != null:
			if not _external:
				_rig.rotation.z = lerpf(_rig.rotation.z, 1.25, minf(1.0, delta * 4.0))
			elif _find_animation(["death", "die", "dead"]) == "":
				# Клипа смерти нет (гризли/барс/выдра): туша ложится на бок
				# и выравнивается по уклону местности (этап 3).
				_rig.rotation.z = lerpf(_rig.rotation.z, 1.35, minf(1.0, delta * 3.0))
				var fwd := -global_transform.basis.z
				fwd.y = 0.0
				var fl := fwd.length()
				if fl > 0.01:
					fwd /= fl
					var p1: Vector3 = global_position + fwd * 0.8
					var p2: Vector3 = global_position - fwd * 0.8
					var slope := atan2(TerrainMath.height_at(p1.x, p1.z) - TerrainMath.height_at(p2.x, p2.z), 1.6)
					_rig.rotation.x = lerpf(_rig.rotation.x, slope, minf(1.0, delta * 3.0))
			if harvested or _dead_time > 148.0:
				_rig.position.y -= delta * 0.5
		# Туша лежит до разделки (этап 2): разделанную убираем сразу,
		# неразделанную — через 150 с (main следит за списком туш).
		if harvested:
			if _dead_time > 0.9:
				queue_free()
		elif _dead_time > 150.0:
			queue_free()
		return
	if _photo_hold:
		velocity = Vector3.ZERO
		_animate(delta, 0.0)
		_decay_flash(delta)
		return

	_state_time += delta
	if _threat_time > 0.0:
		_threat_time -= delta
	var player_pos: Vector3 = _player.global_position if is_instance_valid(_player) else global_position
	var to_player := player_pos - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	var threat_pos := _threat_pos if _threat_time > 0.0 else player_pos

	# Чувства -> подозрение -> тревога -> бегство/атака.
	var far_calm := dist > 85.0 and state != State.ALERT and state != State.FLEE and state != State.ATTACK
	if far_calm:
		_far_t += delta
		if _far_t >= 0.4:
			_far_t = 0.0
			_sense_update(player_pos, to_player, dist, 0.4)
	else:
		_far_t = 0.0
		_sense_update(player_pos, to_player, dist, delta)
	if state != State.ALERT and state != State.FLEE and state != State.ATTACK:
		if _suspicion >= 1.0:
			_threat_pos = player_pos
			_threat_time = 3.0
			_enter_state(State.ATTACK if data.aggressive else State.FLEE)
		elif _suspicion > 0.35:
			_threat_pos = player_pos
			_threat_time = maxf(_threat_time, 1.5)
			_enter_state(State.ALERT)

	var desired := Vector3.ZERO
	match state:
		State.IDLE, State.GRAZE:
			if _state_time >= _state_duration:
				_enter_state(State.GRAZE if state == State.IDLE else State.WALK)
		State.WALK:
			desired = _steer(_target, data.speed * 0.35)
			if _dist_xz(global_position, _target) < 1.3 or _state_time >= _state_duration:
				_enter_state(State.IDLE)
		State.ALERT:
			_face(to_player, delta, 8.0)
			if _state_time >= _state_duration:
				if dist < data.reaction_distance * 1.6 or _suspicion > 0.65:
					_enter_state(State.ATTACK if data.aggressive else State.FLEE)
				else:
					_enter_state(State.WALK)
		State.FLEE:
			var away := global_position - threat_pos
			away.y = 0.0
			if away.length() < 0.01:
				away = Vector3(_rng.randf_range(-1.0, 1.0), 0, _rng.randf_range(-1.0, 1.0))
			desired = away.normalized() * data.speed
			var home_dist := _dist_xz(global_position, _home)
			if home_dist > 55.0:
				desired += (_home - global_position).normalized() * data.speed * 0.4
			if _state_time > 1.4 and dist > data.reaction_distance * 2.4 and _threat_time <= 0.0:
				_enter_state(State.WALK)
		State.ATTACK:
			desired = _attack_update(player_pos, dist, delta)

	# Приманка (main): спокойный зверь идёт к ней и пасётся рядом (этап 2).
	if state != State.ALERT and state != State.FLEE and state != State.ATTACK:
		var bp := _bait_position()
		if is_finite(bp.x):
			var bd := _dist_xz(global_position, bp)
			if bd > 5.0 and bd < 38.0:
				desired = _steer(bp, data.speed * 0.42)

	_leg_slow_time = maxf(0.0, _leg_slow_time - delta)
	desired *= _speed_factor()
	var accel := 1.0 - exp(-delta * 4.0)
	velocity.x = lerpf(velocity.x, desired.x, accel)
	velocity.z = lerpf(velocity.z, desired.z, accel)
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y -= 9.8 * delta
	move_and_slide()
	global_position = TerrainMath.clamp_to_map(global_position, 6.0)
	_blood_moved()

	var hspeed := Vector2(velocity.x, velocity.z).length()
	if hspeed > 0.25:
		_face(Vector3(velocity.x, 0, velocity.z), delta, 5.0)
	_animate(delta, hspeed)
	_decay_flash(delta)


func _decay_flash(delta: float) -> void:
	if _flash_time > 0.0:
		_flash_time -= delta
		var k := clampf(_flash_time / 0.18, 0.0, 1.0)
		for m in _mats:
			m.emission_energy_multiplier = k * 0.85


func _steer(target: Vector3, speed: float) -> Vector3:
	var d := target - global_position
	d.y = 0.0
	if d.length() < 0.01:
		return Vector3.ZERO
	return d.normalized() * speed


func _face(dir: Vector3, delta: float, rate: float) -> void:
	if dir.length() < 0.01:
		return
	# Модель смотрит в -Z: yaw из направления движения.
	var target_yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-delta * rate))


func _dist_xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _pick_target() -> void:
	var ang := _rng.randf_range(0.0, TAU)
	var rad := _rng.randf_range(8.0, 38.0)
	var x := clampf(_home.x + cos(ang) * rad, -190.0, 190.0)
	var z := clampf(_home.z + sin(ang) * rad, -190.0, 190.0)
	_target = TerrainMath.ground_pos(x, z)


## Выстрел рядом: мирные убегают от стрелка, агрессивные — в тревогу/атаку.
func alert_to_shot(from_pos: Vector3) -> void:
	if state == State.DEAD or _photo_hold:
		return
	if _dist_xz(global_position, from_pos) > 70.0:
		return
	_threat_pos = from_pos
	_threat_time = 3.0
	if data != null and data.aggressive:
		if state != State.ATTACK:
			_enter_state(State.ALERT)
	else:
		_enter_state(State.FLEE)


## Урон от оружия (zone: head/legs/body из weapon.gd; по умолчанию body —
## так дёргают тесты и бот). Возвращает true, если животное только что погибло.
func take_damage(amount: int, zone: String = "body") -> bool:
	if state == State.DEAD or _photo_hold:
		return false
	var dmg := amount
	match zone:
		"head":
			dmg = int(round(float(amount) * (1.5 if data.key == "boar" or data.key == "bear" else 2.0)))
		"legs":
			dmg = maxi(1, int(round(float(amount) * 0.5)))
			_leg_slow_time = 3.0
	health -= dmg
	_drop_blood(true)
	_burst_blood()
	_flash_time = 0.18
	for m in _mats:
		m.emission_energy_multiplier = 0.85
	if is_instance_valid(_player):
		_threat_pos = _player.global_position
		_threat_time = 3.0
	if health <= 0:
		state = State.DEAD
		_state_time = 0.0
		_dead_time = 0.0
		velocity = Vector3.ZERO
		_play_state_animation()
		# Мясо теперь добывается РАЗДЕЛКОЙ туши игроком (этап 2, main) —
		# здесь только помечаем тушу готовой.
		var added := 0
		if _voice != null and Sfx.enabled:
			_voice.stream = Sfx.kill_stream
			_voice.pitch_scale = randf_range(0.95, 1.05)
			_voice.play()
		died.emit(self, added)
		return true
	if _voice != null and Sfx.enabled:
		_voice.stream = Sfx.hit_stream
		_voice.play()
	_enter_state(State.FLEE)
	return false


## --- блок 1: чувства, атака, ранение, стадо ---

## Чувства зверя: зрение (конус+дистанция, присед режет), слух (шум игрока),
## запах по ветру (WIND_DIR — куда дует ветер). Копит _suspicion 0..1.
func _sense_update(player_pos: Vector3, to_player: Vector3, dist: float, delta: float) -> void:
	var pressure := 0.0
	var crouch := false
	var noise := 0.0
	if is_instance_valid(_player):
		var cv = _player.get("crouching")
		if cv is bool:
			crouch = cv
		var nv = _player.get("noise_level")
		if nv is float or nv is int:
			noise = float(nv)
	var react := data.reaction_distance
	# Среда (этап 2): ночью мирные видят чуть хуже, хищники чуют активнее;
	# дождь глушит зрение и слух. Засидка (main.player_concealed) режет давление.
	var sight_mod := 1.0
	var hear_mod := 1.0
	var pred_mod := 1.0
	var concealed := false
	var mm := _main()
	if mm != null:
		if mm.has_method("env_day_factor"):
			var df := float(mm.call("env_day_factor"))
			if df < 0.35:
				sight_mod = 0.85
				if data.aggressive:
					pred_mod = 1.3
		if mm.has_method("env_rain"):
			if float(mm.call("env_rain")) > 0.4:
				sight_mod *= 0.7
				hear_mod = 0.75
		if mm.has_method("player_concealed"):
			concealed = bool(mm.call("player_concealed"))
	# Зрение: спереди замечает быстрее; периферия слабая, но не нулевая.
	var vis_range := react * 1.5 * pred_mod * sight_mod * (0.55 if crouch else 1.0)
	if dist < vis_range and dist > 0.01:
		var fwd := -global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var dot := fwd.dot(to_player.normalized())
		var cone := clampf((dot - 0.05) / 0.75, 0.12, 1.0)
		pressure = maxf(pressure, (1.0 - dist / vis_range) * (0.35 + 0.75 * cone))
	# Слух: бег слышно за ~35 м, присед почти нет.
	var hear_range := (5.0 + noise * 30.0) * hear_mod
	if noise > 0.03 and dist < hear_range:
		pressure = maxf(pressure, (1.0 - dist / hear_range) * noise * 1.15)
	# Запах: если ветер несёт запах игрока на зверя (игрок с подветренной стороны).
	var smell_range := react * 1.15 * pred_mod * (0.65 if crouch else 1.0)
	if dist < smell_range and dist > 0.01:
		var from_player := (-to_player).normalized()
		var fp := Vector2(from_player.x, from_player.z)
		if fp.dot(TerrainMath.WIND_DIR) > 0.35:
			pressure = maxf(pressure, (1.0 - dist / smell_range) * 0.8)
	if concealed:
		pressure *= 0.35
	if pressure > 0.0:
		_suspicion = clampf(_suspicion + pressure * delta * 1.6, 0.0, 1.0)
	else:
		_suspicion = clampf(_suspicion - delta * 0.22, 0.0, 1.0)


func _speed_factor() -> float:
	if _leg_slow_time > 0.0:
		return 0.6
	if data != null and health < data.health:
		return 0.88 ## раненое тело бежит медленнее
	return 1.0


func _telegraph_time() -> float:
	if data == null:
		return 0.0
	match data.key:
		"boar":
			return 0.75
		"bear":
			return 0.9
		_:
			return 0.0


## Атака по фазам. Кабан: топчет (телеграф) -> рывок по прямой (увернуться
## можно вбок) -> откат. Медведь: дыбы (телеграф) -> удар с разлёта -> откат.
func _attack_update(player_pos: Vector3, dist: float, delta: float) -> Vector3:
	_attack_timer -= delta
	var to_p := player_pos - global_position
	to_p.y = 0.0
	match data.key:
		"boar":
			if _attack_phase == 0:
				_face(to_p, delta, 10.0)
				if _attack_timer <= 0.0:
					_attack_phase = 1
					_attack_timer = 1.1
					_charge_hit_done = false
					_charge_dir = to_p.normalized() if to_p.length() > 0.01 else -global_transform.basis.z
				return Vector3.ZERO
			if _attack_phase == 1:
				if dist < 1.7 and not _charge_hit_done and is_instance_valid(_player) and _player.has_method("take_damage"):
					_charge_hit_done = true
					_player.call("take_damage", data.contact_damage * 1.5)
				if _attack_timer <= 0.0:
					_attack_phase = 2
					_attack_timer = 1.2
				return _charge_dir * data.speed * 2.1
			if _attack_timer <= 0.0:
				if dist > data.reaction_distance * 2.5:
					_enter_state(State.WALK)
					return Vector3.ZERO
				_attack_phase = 0
				_attack_timer = _telegraph_time()
			return _steer(player_pos, data.speed * 0.55)
		"bear":
			if _attack_phase == 0:
				_face(to_p, delta, 8.0)
				if _attack_timer <= 0.0:
					_attack_phase = 1
					_attack_timer = 0.45
					_charge_hit_done = false
					_charge_dir = to_p.normalized() if to_p.length() > 0.01 else -global_transform.basis.z
				return Vector3.ZERO
			if _attack_phase == 1:
				if dist < 2.3 and not _charge_hit_done and is_instance_valid(_player) and _player.has_method("take_damage"):
					_charge_hit_done = true
					_player.call("take_damage", data.contact_damage)
				if _attack_timer <= 0.0:
					_attack_phase = 2
					_attack_timer = 1.4
				return _charge_dir * data.speed * 1.9
			if _attack_timer <= 0.0:
				if dist > data.reaction_distance * 2.5:
					_enter_state(State.WALK)
					return Vector3.ZERO
				_attack_phase = 0
				_attack_timer = _telegraph_time()
			return _steer(player_pos, data.speed * 0.5)
		_:
			if dist < 1.7 and is_instance_valid(_player) and _player.has_method("take_damage"):
				_player.call("take_damage", data.contact_damage * delta)
			if dist > data.reaction_distance * 3.0:
				_enter_state(State.WALK)
				return Vector3.ZERO
			return _steer(player_pos, data.speed * 0.92)


## Следы (этап 2): копыта каждые ~1.3 м у живого зверя; кровь раненого —
## капля каждые ~1.4 м; помёт редко. Животный след читает игрок, а не ИИ.
func _blood_moved() -> void:
	var d := Vector2(global_position.x - _prev_pos.x, global_position.z - _prev_pos.z).length()
	_prev_pos = global_position
	if data == null or state == State.DEAD:
		_blood_acc = 0.0
		_track_acc = 0.0
		return
	if d > 0.01:
		_track_acc += d
		_drop_acc += d
		if _track_acc >= 1.3:
			_track_acc = 0.0
			_main_call("spawn_track", [global_position])
		if _drop_acc >= 18.0:
			_drop_acc = 0.0
			if randf() < 0.3:
				_main_call("spawn_dropping", [global_position])
	if health >= data.health:
		_blood_acc = 0.0
		return
	_blood_acc += d
	if _blood_acc >= 1.4:
		_blood_acc = 0.0
		_drop_blood()


func _main() -> Node:
	if _main_ref == null or not is_instance_valid(_main_ref):
		_main_ref = get_tree().get_first_node_in_group("main")
	return _main_ref


## Позиция активной приманки из main; INF — приманки нет.
func _bait_position() -> Vector3:
	var m := _main()
	if m != null and m.has_method("bait_position"):
		return m.call("bait_position")
	return Vector3.INF


func _main_call(method: String, args: Array) -> void:
	if _main_ref == null or not is_instance_valid(_main_ref):
		_main_ref = get_tree().get_first_node_in_group("main")
	if _main_ref != null and _main_ref.has_method(method):
		_main_ref.callv(method, args)


## Этап 3 (2.5): вспышка крови при попадании — один переиспользуемый
## one-shot эмиттер на зверя (пул из одного), без аллокаций в бою.
func _burst_blood() -> void:
	if not FeatureFlags.blood_burst:
		return
	var p := _blood_burst
	if p == null:
		p = GPUParticles3D.new()
		p.name = "BloodBurst"
		p.amount = 16
		p.lifetime = 0.45
		p.one_shot = true
		p.explosiveness = 0.9
		p.emitting = false
		p.visibility_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.25
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 60.0
		pm.gravity = Vector3(0.0, -6.0, 0.0)
		pm.initial_velocity_min = 1.2
		pm.initial_velocity_max = 3.0
		pm.scale_min = 0.6
		pm.scale_max = 1.2
		p.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.07)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.75, 0.08, 0.06, 0.95)
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		q.material = m
		p.draw_pass_1 = q
		p.position = Vector3(0.0, 1.0, 0.0)
		add_child(p)
		_blood_burst = p
	p.restart()


func _drop_blood(force: bool = false) -> void:
	if state == State.DEAD or data == null or health >= data.health:
		return
	var parent := get_parent()
	if parent == null:
		return
	if not force and _blood_acc < 0.0:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.38, 0.03, 0.03, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.6
	var mesh := SphereMesh.new()
	mesh.radius = 0.16
	mesh.height = 0.32
	mesh.radial_segments = 8
	mesh.rings = 4
	var mi := MeshInstance3D.new()
	mi.name = "BloodDrop"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3(randf_range(0.8, 1.5), 0.12, randf_range(0.8, 1.5))
	var gx := global_position.x + randf_range(-0.3, 0.3)
	var gz := global_position.z + randf_range(-0.3, 0.3)
	parent.add_child(mi)
	mi.position = Vector3(gx, TerrainMath.height_at(gx, gz) + 0.03, gz)
	mi.rotation.y = randf() * TAU
	var tw := mi.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 50.0)
	tw.tween_callback(mi.queue_free)


## Сосед убежал — спокойный зверь рядом делает то же (стадо/стая).
func alert_to_flee(from_pos: Vector3) -> void:
	if state == State.DEAD or _photo_hold:
		return
	if state == State.FLEE or state == State.ATTACK:
		return
	_threat_pos = from_pos
	_threat_time = 3.0
	_suspicion = 1.0
	_enter_state(State.FLEE)


func _alert_neighbors() -> void:
	for a in get_tree().get_nodes_in_group("animals"):
		if a == self or not is_instance_valid(a):
			continue
		if a.has_method("alert_to_flee") and _dist_xz(global_position, (a as Node3D).global_position) < 16.0:
			a.call("alert_to_flee", _threat_pos)


## Редкий золотой зверь: тёплый отлив шерсти (механика золота — в main/журнале).
func _apply_golden_tint() -> void:
	for m in _mats:
		if m != null:
			m.albedo_color = m.albedo_color.lerp(Color(1.0, 0.8, 0.3), 0.55)
			m.metallic = 0.55


# ------------------------------------------------------------- анимация

func _animate(delta: float, hspeed: float) -> void:
	if _external:
		_sync_external_anim(delta, hspeed)
		return
	var speed_frac := 0.0
	if data != null:
		speed_frac = clampf(hspeed / maxf(data.speed, 0.01), 0.0, 1.0)
	if hspeed > 0.2:
		_walk_phase += delta * (3.0 + hspeed * 1.35)
	var amp := 0.55 * speed_frac
	var offsets := [0.0, PI, PI, 0.0] # FL, FR, HL, HR — диагональная поступь
	for i in _legs.size():
		_legs[i].rotation.x = sin(_walk_phase + offsets[i]) * amp
	if _rig != null:
		_rig.position.y = sin(_walk_phase * 2.0) * 0.03 * speed_frac
		_rig.rotation.x = sin(_walk_phase * 2.0 + 0.6) * 0.02 * speed_frac
	# Телеграфы атаки: кабан топчет землю, медведь встаёт на дыбы.
	if state == State.ATTACK and _attack_phase == 0 and data != null:
		if data.key == "boar" and _legs.size() >= 2:
			var paw := sin(_now * 16.0) * 0.5
			_legs[0].rotation.x = paw
			_legs[1].rotation.x = -paw
		if data.key == "bear" and _rig != null:
			_rig.rotation.x = lerpf(_rig.rotation.x, -0.55, 1.0 - exp(-delta * 6.0))

	# Шея/голова по состояниям: еда — вниз, тревога — вверх, бег — вперёд.
	var neck_t := -0.10
	var head_t := 0.0
	var ear_t := -0.10
	match state:
		State.GRAZE:
			neck_t = -1.15
			head_t = -0.50
			ear_t = -0.05
		State.WALK:
			neck_t = -0.25
			head_t = 0.05
		State.ALERT:
			neck_t = 0.22
			head_t = 0.10
			ear_t = -0.45
		State.FLEE:
			neck_t = -0.50
			head_t = 0.15
			ear_t = 0.50
		State.ATTACK:
			neck_t = -0.35
			head_t = 0.10
			ear_t = 0.30
	var w_neck := 1.0 - exp(-delta * 3.5)
	var w_head := 1.0 - exp(-delta * 4.5)
	if _neck != null:
		_neck.rotation.x = lerpf(_neck.rotation.x, neck_t, w_neck)
	if _head != null:
		_head.rotation.x = lerpf(_head.rotation.x, head_t, w_head)
		if state == State.IDLE or state == State.GRAZE:
			_head.rotation.y = sin(_now * 0.4) * 0.12
		else:
			_head.rotation.y = lerpf(_head.rotation.y, 0.0, w_head)

	# Уши: спокойное подёргивание от времени до времени.
	if _now >= _ear_flick_at:
		_ear_flick_time = 0.16
		_ear_flick_at = _now + _rng.randf_range(1.5, 5.0)
	var flick := 0.0
	if _ear_flick_time > 0.0:
		_ear_flick_time -= delta
		flick = sin(clampf(1.0 - _ear_flick_time / 0.16, 0.0, 1.0) * PI) * 0.6
	if _ear_l != null:
		_ear_l.rotation.x = lerpf(_ear_l.rotation.x, ear_t - flick, w_head)
	if _ear_r != null:
		_ear_r.rotation.x = lerpf(_ear_r.rotation.x, ear_t - flick * 0.7, w_head)

	if _tail != null:
		var wag_speed := 9.0 if state == State.FLEE else 2.5
		var wag_amp := 0.5 if state == State.FLEE else 0.15
		_tail.rotation.y = sin(_now * wag_speed) * wag_amp


# --------------------------------- настоящая модель (.glb) или заглушка

func _build_model_dispatch() -> void:
	# Этап 3: сначала .gltf (Quaternius), затем .glb (Sabertoothlyon).
	# Краш-фикс: флаг animal_models=false -> все идут в заглушки.
	if FeatureFlags.animal_models:
		for ext in ["gltf", "glb"]:
			var path := "res://assets/models/animals/%s.%s" % [data.key, ext]
			if ResourceLoader.exists(path) and _build_external(path):
				return
	_external = false
	match data.key:
		"rabbit":
			_build_rabbit()
		"boar":
			_build_placeholder_boar()
		"bear":
			_build_placeholder_bear()
		_:
			_build_placeholder_deer()
	if golden:
		_apply_golden_tint()


## Настоящая модель: клипы крутит AnimationPlayer с кроссфейдом 0.25 с
## (см. _play_state_animation), здесь — скорость шагов под фактическую
## скорость тела, чтобы ноги не скользили. AnimationTree не используем:
## без известного рига он хрупок (решение в DECISIONS.md).
func _sync_external_anim(delta: float, hspeed: float) -> void:
	if _anim_player == null or _anim_player.current_animation == "":
		return
	# Этап 3, LOD-анимация: далёких зверей (>65 м) крутим реже — кости
	# дальнего клипа никто не рассматривает, а CPU экономится.
	if is_instance_valid(_player) and global_position.distance_squared_to(_player.global_position) > 4225.0:
		_far_anim_acc += delta
		if _far_anim_acc < 0.22:
			return
		_far_anim_acc = 0.0
		_anim_player.advance(0.22)
	var target := 1.0
	if state == State.WALK or state == State.FLEE or state == State.ATTACK:
		target = clampf(hspeed / maxf(data.speed * 0.8, 0.1), 0.6, 1.7)
	_anim_player.speed_scale = lerpf(_anim_player.speed_scale, target, 1.0 - exp(-delta * 4.0))


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_anim_player(child)
		if found != null:
			return found
	return null


func _build_external(path: String) -> bool:
	var res := ResourceLoader.load(path) as PackedScene
	if res == null:
		return false
	var inst := res.instantiate()
	if not (inst is Node3D):
		inst.queue_free()
		return false
	_rig = inst as Node3D
	_rig.name = "Rig_GLB"
	add_child(_rig)
	_anim_player = _find_anim_player(_rig)
	_external = true
	_voice = AudioStreamPlayer3D.new()
	_voice.name = "Voice"
	_voice.position = Vector3(0, 1.2, 0)
	_voice.max_distance = 55.0
	_voice.bus = "SfxBus"
	_voice.volume_db = -5.0
	add_child(_voice)
	return true


func _find_animation(keywords: Array) -> String:
	if _anim_player == null:
		return ""
	for a in _anim_player.get_animation_list():
		var s := String(a).to_lower()
		for kw in keywords:
			if s.contains(kw):
				return String(a)
	return ""


func _play_state_animation() -> void:
	if not _external or _anim_player == null:
		return
	var keywords: Array = ["idle"]
	match state:
		State.GRAZE:
			keywords = ["eat", "graze", "feed", "idle"]
		State.WALK:
			keywords = ["walk"]
		State.ALERT:
			keywords = ["alert", "watch", "howl", "sniff", "sit", "idle"]
		State.FLEE:
			keywords = ["gallop", "run", "sprint", "walk"]
		State.ATTACK:
			keywords = ["attack", "pounce", "roar", "gallop", "run", "walk"]
		State.DEAD:
			keywords = ["death", "die", "dead"]
	var anim_name := _find_animation(keywords)
	if anim_name != "" and _anim_player.current_animation != anim_name:
		_anim_player.play(anim_name, 0.25)


func _add_voice_and_label(text: String, label_y: float) -> void:
	var label := Label3D.new()
	label.name = "PlaceholderLabel"
	_label3d = label
	label.text = text
	label.font_size = 80
	label.pixel_size = 0.0028
	label.modulate = Color(1.0, 0.82, 0.35)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.position = Vector3(0, label_y, 0)
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(label)
	_add_voice_only()


## Только голос (модели без подписи-заглушки: заяц этапа 2/3).
func _add_voice_only() -> void:
	_voice = AudioStreamPlayer3D.new()
	_voice.name = "Voice"
	_voice.position = Vector3(0, 0.6, 0)
	_voice.max_distance = 55.0
	_voice.bus = "SfxBus"
	_voice.volume_db = -5.0
	add_child(_voice)


## Общий четвероногий каркас заглушек: пивоты ног/шеи/головы/ушей/хвоста
## те же, что у оленя, поэтому _animate() работает для всех видов.
func _build_quadruped(cfg: Dictionary) -> void:
	var coat := _mat(cfg["coat"])
	var coat_dark := _mat(cfg["coat_dark"])
	var face := _mat(cfg["face"])
	var tan: Color = cfg["tan"]
	var tan_mat := _mat(tan)
	var dark := _mat(Color(0.16, 0.12, 0.09), 0.6)
	var eye_mat := _mat(Color(0.07, 0.06, 0.05), 0.25)
	var body_size: Vector3 = cfg["body_size"]
	var body_y: float = cfg["body_y"]
	var head_size: Vector3 = cfg["head_size"]
	var snout_size: Vector3 = cfg["snout_size"]
	var ear_size: Vector3 = cfg["ear_size"]
	var leg_r: float = cfg["leg_r"]
	var leg_len: float = cfg["leg_len"]

	_rig = Node3D.new()
	_rig.name = "Rig_PLACEHOLDER"
	add_child(_rig)

	_box(_rig, body_size, Vector3(0, body_y, 0), coat)
	_sphere(_rig, body_size.y * 0.55, Vector3(0, body_y, -body_size.z * 0.36), coat, Vector3(body_size.x / body_size.y, 1.0, 1.0))
	_sphere(_rig, body_size.y * 0.55, Vector3(0, body_y + 0.04, body_size.z * 0.38), coat, Vector3(body_size.x / body_size.y, 1.05, 1.0))
	if cfg.has("hump"):
		_sphere(_rig, body_size.y * 0.42, Vector3(0, body_y + body_size.y * 0.42, -body_size.z * 0.26), coat_dark, Vector3(0.9, 0.8, 1.1))
	if cfg.has("mane"):
		_box(_rig, Vector3(0.10, 0.20, body_size.z * 0.75), Vector3(0, body_y + body_size.y * 0.55, body_size.z * 0.05), coat_dark)

	_neck = Node3D.new()
	_neck.name = "NeckPivot"
	_neck.position = Vector3(0, body_y + body_size.y * 0.12, -body_size.z * 0.42)
	_rig.add_child(_neck)
	var neck_h: float = cfg["neck_h"]
	_box(_neck, Vector3(body_size.x * 0.45, neck_h, body_size.z * 0.24), Vector3(0, neck_h * 0.26, -body_size.z * 0.07), coat, Vector3(-0.35, 0, 0))

	_head = Node3D.new()
	_head.name = "HeadPivot"
	_head.position = Vector3(0, neck_h * 0.56, -body_size.z * 0.22)
	_neck.add_child(_head)
	_box(_head, head_size, Vector3(0, 0.03, -0.04), face)
	_box(_head, snout_size, Vector3(0, -0.04, -head_size.z * 0.5 - snout_size.z * 0.32), tan_mat)
	_box(_head, Vector3(snout_size.x * 0.55, snout_size.y * 0.4, 0.05), Vector3(0, -0.02, -head_size.z * 0.5 - snout_size.z * 0.66), dark)
	var eye_r := head_size.y * 0.11
	_sphere(_head, eye_r, Vector3(-head_size.x * 0.52, head_size.y * 0.18, -head_size.z * 0.38), eye_mat)
	_sphere(_head, eye_r, Vector3(head_size.x * 0.52, head_size.y * 0.18, -head_size.z * 0.38), eye_mat)
	if cfg.has("tusks"):
		var tusk_mat := _mat(Color(0.92, 0.88, 0.78), 0.5)
		for side in [-1.0, 1.0]:
			_cyl(_head, 0.012, 0.030, 0.20, Vector3(side * snout_size.x * 0.42, -snout_size.y * 0.30, -head_size.z * 0.5 - snout_size.z * 0.62), tusk_mat, Vector3(-1.1, 0, side * 0.35))

	_ear_l = Node3D.new()
	_ear_l.name = "EarPivotL"
	_ear_l.position = Vector3(-head_size.x * 0.55, head_size.y * 0.48, 0.02)
	_ear_l.rotation.z = 0.55 if not cfg.has("long_ears") else 0.12
	_head.add_child(_ear_l)
	_box(_ear_l, ear_size, Vector3(-ear_size.x * 0.3, ear_size.y * 0.5, 0), tan_mat)
	_ear_r = Node3D.new()
	_ear_r.name = "EarPivotR"
	_ear_r.position = Vector3(head_size.x * 0.55, head_size.y * 0.48, 0.02)
	_ear_r.rotation.z = -0.55 if not cfg.has("long_ears") else -0.12
	_head.add_child(_ear_r)
	_box(_ear_r, ear_size, Vector3(ear_size.x * 0.3, ear_size.y * 0.5, 0), tan_mat)

	_legs.clear()
	var leg_y := body_y - body_size.y * 0.20
	var leg_positions := [
		Vector3(-body_size.x * 0.36, leg_y, -body_size.z * 0.36),
		Vector3(body_size.x * 0.36, leg_y, -body_size.z * 0.36),
		Vector3(-body_size.x * 0.37, leg_y, body_size.z * 0.37),
		Vector3(body_size.x * 0.37, leg_y, body_size.z * 0.37),
	]
	for lp in leg_positions:
		var pivot := Node3D.new()
		pivot.name = "LegPivot"
		pivot.position = lp
		_rig.add_child(pivot)
		_cyl(pivot, leg_r * 0.85, leg_r * 0.6, leg_len, Vector3(0, -leg_len * 0.5 + 0.03, 0), coat_dark)
		_cyl(pivot, leg_r * 0.65, leg_r * 0.7, 0.09, Vector3(0, -leg_len + 0.04, -0.01), dark)
		_legs.append(pivot)

	_tail = Node3D.new()
	_tail.name = "TailPivot"
	_tail.position = Vector3(0, body_y + body_size.y * 0.28, body_size.z * 0.52)
	_tail.rotation.x = float(cfg.get("tail_rot", 0.5))
	_rig.add_child(_tail)
	_cyl(_tail, 0.015, float(cfg.get("tail_r", 0.06)), float(cfg.get("tail_len", 0.30)), Vector3(0, -float(cfg.get("tail_len", 0.30)) * 0.4, 0.03), tan_mat)


func _build_rabbit() -> void:
	## Заяц: полноценная процедурная модель (этап 2/3, zadanie: «заглушку
	## зайца заменить») — без Label3D-подписи, как виды с .glb.
	_build_quadruped({
		"coat": Color(0.55, 0.50, 0.44), "coat_dark": Color(0.46, 0.42, 0.37),
		"face": Color(0.62, 0.57, 0.50), "tan": Color(0.78, 0.74, 0.68),
		"body_size": Vector3(0.34, 0.36, 0.58), "body_y": 0.42,
		"head_size": Vector3(0.20, 0.20, 0.24), "snout_size": Vector3(0.12, 0.10, 0.12),
		"ear_size": Vector3(0.07, 0.30, 0.04), "leg_r": 0.035, "leg_len": 0.34,
		"neck_h": 0.16, "tail_len": 0.10, "tail_r": 0.05, "long_ears": true,
	})
	_add_voice_only()


func _build_placeholder_boar() -> void:
	_build_quadruped({
		"coat": Color(0.32, 0.25, 0.19), "coat_dark": Color(0.22, 0.17, 0.13),
		"face": Color(0.38, 0.30, 0.23), "tan": Color(0.48, 0.38, 0.29),
		"body_size": Vector3(0.68, 0.70, 1.24), "body_y": 0.98,
		"head_size": Vector3(0.40, 0.40, 0.42), "snout_size": Vector3(0.26, 0.22, 0.24),
		"ear_size": Vector3(0.10, 0.16, 0.05), "leg_r": 0.085, "leg_len": 0.72,
		"neck_h": 0.34, "tail_len": 0.34, "tail_r": 0.03, "tusks": true, "mane": true,
	})
	_add_voice_and_label("ЗАГЛУШКА · КАБАН", 2.1)


func _build_placeholder_bear() -> void:
	_build_quadruped({
		"coat": Color(0.38, 0.27, 0.18), "coat_dark": Color(0.30, 0.21, 0.14),
		"face": Color(0.45, 0.33, 0.22), "tan": Color(0.58, 0.44, 0.30),
		"body_size": Vector3(0.92, 0.95, 1.65), "body_y": 1.22,
		"head_size": Vector3(0.52, 0.48, 0.52), "snout_size": Vector3(0.30, 0.26, 0.30),
		"ear_size": Vector3(0.13, 0.13, 0.06), "leg_r": 0.13, "leg_len": 0.85,
		"neck_h": 0.42, "tail_len": 0.16, "tail_r": 0.07, "hump": true,
	})
	_add_voice_and_label("ЗАГЛУШКА · МЕДВЕДЬ", 2.7)


# ------------------------------------------- заглушка: олень из примитивов

func _mat(color: Color, rough: float = 0.95) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.emission_enabled = true
	m.emission = Color(0.72, 0.14, 0.08)
	m.emission_energy_multiplier = 0.0
	_mats.append(m)
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _part(parent, mesh, pos, mat, rot)


func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bot
	mesh.height = h
	mesh.radial_segments = 10
	return _part(parent, mesh, pos, mat, rot)


func _sphere(parent: Node3D, r: float, pos: Vector3, mat: Material, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 12
	mesh.rings = 8
	var mi := _part(parent, mesh, pos, mat)
	mi.scale = scl
	return mi


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _build_placeholder_deer() -> void:
	var coat := _mat(Color(0.50, 0.38, 0.25))
	var coat_dark := _mat(Color(0.41, 0.30, 0.20))
	var face := _mat(Color(0.58, 0.45, 0.32))
	var tan := _mat(Color(0.72, 0.60, 0.45))
	var antler := _mat(Color(0.78, 0.70, 0.58), 0.8)
	var dark := _mat(Color(0.16, 0.12, 0.09), 0.6)
	var eye_mat := _mat(Color(0.07, 0.06, 0.05), 0.25)

	_rig = Node3D.new()
	_rig.name = "Rig_PLACEHOLDER_Deer"
	add_child(_rig)

	# Туловище (модель смотрит в -Z).
	_box(_rig, Vector3(0.56, 0.60, 1.24), Vector3(0, 1.14, 0.02), coat)
	_sphere(_rig, 0.34, Vector3(0, 1.12, -0.46), coat, Vector3(0.92, 1.0, 1.05))
	_sphere(_rig, 0.33, Vector3(0, 1.16, 0.48), coat, Vector3(0.95, 1.05, 1.0))

	# Шея и голова на пивотах.
	_neck = Node3D.new()
	_neck.name = "NeckPivot"
	_neck.position = Vector3(0, 1.22, -0.52)
	_rig.add_child(_neck)
	_box(_neck, Vector3(0.24, 0.52, 0.30), Vector3(0, 0.14, -0.10), coat, Vector3(-0.35, 0, 0))

	_head = Node3D.new()
	_head.name = "HeadPivot"
	_head.position = Vector3(0, 0.30, -0.30)
	_neck.add_child(_head)
	_box(_head, Vector3(0.28, 0.32, 0.40), Vector3(0, 0.03, -0.06), face)
	_box(_head, Vector3(0.19, 0.19, 0.28), Vector3(0, -0.04, -0.34), tan)
	_box(_head, Vector3(0.10, 0.07, 0.05), Vector3(0, -0.01, -0.49), dark)
	_sphere(_head, 0.034, Vector3(-0.145, 0.09, -0.20), eye_mat)
	_sphere(_head, 0.034, Vector3(0.145, 0.09, -0.20), eye_mat)

	_ear_l = Node3D.new()
	_ear_l.name = "EarPivotL"
	_ear_l.position = Vector3(-0.19, 0.17, 0.03)
	_ear_l.rotation.z = 0.55
	_head.add_child(_ear_l)
	_box(_ear_l, Vector3(0.09, 0.24, 0.05), Vector3(-0.05, 0.11, 0), tan)

	_ear_r = Node3D.new()
	_ear_r.name = "EarPivotR"
	_ear_r.position = Vector3(0.19, 0.17, 0.03)
	_ear_r.rotation.z = -0.55
	_head.add_child(_ear_r)
	_box(_ear_r, Vector3(0.09, 0.24, 0.05), Vector3(0.05, 0.11, 0), tan)

	for side in [-1.0, 1.0]:
		var base := Node3D.new()
		base.name = "Antler"
		base.position = Vector3(0.10 * side, 0.20, 0.05)
		base.rotation = Vector3(-0.30, 0, -0.55 * side)
		_head.add_child(base)
		_cyl(base, 0.020, 0.026, 0.52, Vector3(0, 0.24, 0), antler)
		_cyl(base, 0.008, 0.014, 0.20, Vector3(0, 0.16, -0.03), antler, Vector3(-0.8, 0, 0))
		_cyl(base, 0.008, 0.014, 0.22, Vector3(0, 0.31, -0.03), antler, Vector3(-0.8, 0, 0))
		_cyl(base, 0.007, 0.012, 0.18, Vector3(0, 0.43, -0.02), antler, Vector3(-0.7, 0, 0))

	# Ноги на пивотах в плечах/тазу.
	_legs.clear()
	var leg_positions := [
		Vector3(-0.19, 1.00, -0.42),
		Vector3(0.19, 1.00, -0.42),
		Vector3(-0.20, 1.02, 0.44),
		Vector3(0.20, 1.02, 0.44),
	]
	for lp in leg_positions:
		var pivot := Node3D.new()
		pivot.name = "LegPivot"
		pivot.position = lp
		_rig.add_child(pivot)
		_cyl(pivot, 0.075, 0.050, 1.0, Vector3(0, -0.50, 0), coat_dark)
		_cyl(pivot, 0.050, 0.055, 0.10, Vector3(0, -0.98, -0.01), dark)
		_legs.append(pivot)

	_tail = Node3D.new()
	_tail.name = "TailPivot"
	_tail.position = Vector3(0, 1.30, 0.60)
	_tail.rotation.x = 0.5
	_rig.add_child(_tail)
	_cyl(_tail, 0.015, 0.060, 0.30, Vector3(0, -0.12, 0.03), tan)

	# Явная метка заглушки — убрать, когда ляжет настоящий .glb.
	var label := Label3D.new()
	label.name = "PlaceholderLabel"
	_label3d = label
	label.text = "ЗАГЛУШКА · ОЛЕНЬ"
	label.font_size = 80
	label.pixel_size = 0.0028
	label.modulate = Color(1.0, 0.82, 0.35)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.position = Vector3(0, 2.3, 0)
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(label)

	_voice = AudioStreamPlayer3D.new()
	_voice.name = "Voice"
	_voice.position = Vector3(0, 1.3, 0)
	_voice.max_distance = 55.0
	_voice.bus = "SfxBus"
	_voice.volume_db = -5.0
	add_child(_voice)
