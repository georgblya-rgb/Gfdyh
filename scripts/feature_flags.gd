class_name FeatureFlags
extends RefCounted
## Выключатели функций этапа 3 (аварийный фикс краша на телефоне).
## Значения: res://features.cfg (перезаписывается CI для bisect-прогонов
## на эмуляторе) + командная строка --no-<имя> + safe_mode после краша.
## Дефолт везде true: в финальной сборке всё включено, кроме доказанного
## виновника (если найдётся — его дефолт поменяют здесь и в features.cfg).

static var pbr: bool = true
static var terrain_noise: bool = true
static var glow: bool = true
static var volumetric: bool = true
static var light_shafts: bool = true
static var ambient_particles: bool = true
static var blood_burst: bool = true
static var color_moods: bool = true
static var animal_models: bool = true
static var audio: bool = true
static var clouds: bool = true ## шейдерное небо с облаками и луной (этап 2/3); false = ProceduralSkyMaterial
## Лесенка T1-T7: 0 = обычная игра, 5 = только меню, 6 = без деревни/зверей, 7 = +звери и деревня.
static var rung: int = 0
static var safe_mode: bool = false

const _BOOT_LOG := "user://boot.log"
const _BOOT_MARKER := "user://boot_marker.txt"
const _KEYS := ["pbr", "terrain_noise", "glow", "volumetric", "light_shafts",
	"ambient_particles", "blood_burst", "color_moods", "animal_models", "audio", "clouds"]
const _STAGE_FILE := "user://boot_stage.txt"


static func apply_all() -> void:
	# 1) Прошлый запуск не дошёл до меню -> безопасный режим.
	var prev := _read_marker()
	if prev == "starting":
		safe_mode = true
	# 2) Базовые значения из features.cfg (если файл в сборке есть).
	var cfg := ConfigFile.new()
	if cfg.load("res://features.cfg") == OK:
		for k in _KEYS:
			if cfg.has_section_key("features", k):
				_set_key(k, bool(cfg.get_value("features", k, true)))
		if cfg.has_section_key("features", "rung"):
			rung = int(cfg.get_value("features", "rung", 0))
	# 3) Командная строка: --no-pbr, --no-animals (животные) и т.п.
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rung="):
			rung = a.trim_prefix("--rung=").to_int()
		if a.begins_with("--no-"):
			var name := a.trim_prefix("--no-")
			if name == "animals":
				name = "animal_models"
			if _KEYS.has(name):
				_set_key(name, false)
	# 4) Безопасный режим глушит всё тяжёлое этапа 3.
	if safe_mode:
		for k in _KEYS:
			_set_key(k, false)
		pbr = false
		terrain_noise = false
		glow = false
		volumetric = false
		light_shafts = false
		ambient_particles = false
		blood_burst = false
		color_moods = false
		animal_models = false
		clouds = false
	# Террейн: статик TerrainMath читает этот флаг при каждой высоте.
	TerrainMath.use_detail_noise = terrain_noise
	boot_log("flags safe=%s pbr=%s noise=%s glow=%s vol=%s shafts=%s ambient=%s blood=%s moods=%s animals=%s clouds=%s prev=%s" % [
		safe_mode, pbr, terrain_noise, glow, volumetric, light_shafts,
		ambient_particles, blood_burst, color_moods, animal_models, clouds, prev])


## Хоть один тяжёлый флаг выключен — показываем boot_tail на старте
## (диагностические сборки: лог должен быть виден без проводника).
static func any_off() -> bool:
	return not (pbr and terrain_noise and glow and volumetric and light_shafts
		and ambient_particles and blood_burst and color_moods and animal_models and audio and clouds)


static func _set_key(k: String, v: bool) -> void:
	match k:
		"pbr":
			pbr = v
		"terrain_noise":
			terrain_noise = v
		"glow":
			glow = v
		"volumetric":
			volumetric = v
		"light_shafts":
			light_shafts = v
		"ambient_particles":
			ambient_particles = v
		"blood_burst":
			blood_burst = v
		"color_moods":
			color_moods = v
		"animal_models":
			animal_models = v
		"audio":
			audio = v


## Старт запуска: маркер "starting" + свежий boot.log. Если процесс
## умрёт до mark_boot_ok(), следующий запуск включит safe_mode.
static func mark_boot_start() -> void:
	_write_marker("starting")
	var f := FileAccess.open(_BOOT_LOG, FileAccess.WRITE)
	if f != null:
		f.store_line("[%d] boot start safe=%s prev_crashed=%s" % [Time.get_ticks_msec(), safe_mode, safe_mode])
		f.flush()
		f.close()
	print("BOOT: start safe=%s" % safe_mode)


static func mark_boot_ok() -> void:
	_write_marker("ok")


static func boot_log(msg: String) -> void:
	print("BOOT: " + msg)
	var f := FileAccess.open(_BOOT_LOG, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(_BOOT_LOG, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("[%d] %s" % [Time.get_ticks_msec(), msg])
	f.flush()
	f.close()


## Последние N строк boot.log — для экрана в safe mode (диагностика с телефона).
static func boot_tail(n: int) -> String:
	var f := FileAccess.open(_BOOT_LOG, FileAccess.READ)
	if f == null:
		return ""
	var lines := f.get_as_text().split("\n")
	f.close()
	var out: Array[String] = []
	for i in range(maxi(0, lines.size() - n), lines.size()):
		if lines[i] != "":
			out.append(lines[i])
	return "\n".join(out)


## Этап загрузки для экрана: переживает краш, следующий запуск показывает,
## на каком этапе умер прошлый (без доступа к файлам Android/data).
static func write_last_stage(t: String) -> void:
	var f := FileAccess.open(_STAGE_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(t)
		f.flush()
		f.close()


static func read_last_stage() -> String:
	var f := FileAccess.open(_STAGE_FILE, FileAccess.READ)
	if f == null:
		return ""
	var s := f.get_as_text().strip_edges()
	f.close()
	return s


static func _read_marker() -> String:
	var f := FileAccess.open(_BOOT_MARKER, FileAccess.READ)
	if f == null:
		return ""
	var s := f.get_as_text().strip_edges()
	f.close()
	return s


static func _write_marker(v: String) -> void:
	var f := FileAccess.open(_BOOT_MARKER, FileAccess.WRITE)
	if f != null:
		f.store_string(v)
		f.flush()
		f.close()
