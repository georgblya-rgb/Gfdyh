class_name TerrainMath
extends RefCounted
## Аналитическая высота террейна. ОДНА функция используется везде:
## построение меша земли, HeightMap-коллизия и расстановка объектов —
## поэтому картинка и физика никогда не разойдутся.
## Карта 400x400 м (half = 200), как в старом коде (bt.half).

const MAP_HALF := 200.0
const VILLAGE_CENTER := Vector2(0.0, -55.0)
const CAMP_CENTER := Vector2(0.0, 30.0)
## Завод (ln.pos из старого кода) и склад — ровные площадки под здания.
const FACTORY_POS := Vector2(-14.0, -84.0)
const WAREHOUSE_POS := Vector2(15.0, -68.0)
## Куда дует ветер (единичный вектор в XZ, |v| = 1): запах игрока сносится
## по ветру — звери чуют игрока с подветренной стороны (Animal._sense_update).
const WIND_DIR := Vector2(0.8, 0.6)
## Озеро (блок 2): котловина у (75, 55), уровень воды WATER_Y.
## Зоны (этап 2): 0 луг, 1 болото, 2 густой лес, 3 горы.
const ZONES := ["Луг", "Болото", "Густой лес", "Горы"]


static func zone_at(x: float, z: float) -> int:
	# Горы: северо-запад.
	if x < -45.0 and z < -45.0 and (x + z) < -110.0:
		return 3
	# Болото: вокруг озера (вода — тоже болото по смыслу).
	if Vector2(x, z).distance_to(LAKE_CENTER) < 42.0:
		return 1
	# Густой лес: северная полоса вне деревни.
	if z < -25.0 and x > -50.0 and Vector2(x, z).distance_to(VILLAGE_CENTER) >= 27.0:
		return 2
	return 0
const LAKE_CENTER := Vector2(75.0, 55.0)
const WATER_Y := -0.55

## Тропинка от лагеря (0, 30) к деревне (0, -55): лёгкое виляние по z.
static func path_x(z: float) -> float:
	return 3.0 * sin(z * 0.02)


## Флаг краш-фикса (FeatureFlags): детальный шум и овраг этапа 3.
static var use_detail_noise: bool = true


static func height_at(x: float, z: float) -> float:
	var h: float = 1.7 * sin(x * 0.021 + 1.7) * cos(z * 0.017 - 0.6)
	h += 1.05 * sin(x * 0.043 - 0.8) * sin(z * 0.038 + 2.1)
	h += 0.4 * sin(x * 0.11 + 0.5) * cos(z * 0.093 - 1.3)
	h += 0.16 * sin(x * 0.31) * sin(z * 0.27 + 1.0)
	# Холмы по краям карты замыкают долину.
	var edge: float = smoothstep(95.0, 196.0, maxf(absf(x), absf(z)))
	h += edge * (4.5 + 2.5 * sin(x * 0.03 + 2.0) * cos(z * 0.026 - 1.0) + 1.5 * sin((x + z) * 0.045))
	# Озеро: гауссова котловина, дно уходит ниже уровня воды.
	var ld := Vector2(x, z).distance_to(LAKE_CENTER)
	var lake_k := exp(-(ld * ld) / 110.0)
	h = lerpf(h, -1.35, lake_k * 0.92)
	# Горы северо-запада (этап 2): подъём с каменистой рябью.
	var mdd := Vector2(x, z).distance_to(Vector2(-135.0, -135.0))
	h += exp(-(mdd * mdd) / 4200.0) * 9.0
	h += exp(-(mdd * mdd) / 900.0) * 2.5 * sin(x * 0.05) * cos(z * 0.05)
	# Болото у озера: низко и плоско (кочки добавит декор).
	var sdd := Vector2(x, z).distance_to(LAKE_CENTER)
	h = lerpf(h, -0.12, (1.0 - smoothstep(20.0, 62.0, sdd)) * 0.75)
	# Ровные площадки: деревня, лагерь и коридор тропинки.
	var flat := 0.0
	flat = maxf(flat, _flatten_factor(Vector2(x, z), VILLAGE_CENTER, 20.0, 34.0))
	flat = maxf(flat, _flatten_factor(Vector2(x, z), CAMP_CENTER, 9.0, 17.0))
	flat = maxf(flat, _flatten_factor(Vector2(x, z), FACTORY_POS, 11.0, 19.0))
	flat = maxf(flat, _flatten_factor(Vector2(x, z), WAREHOUSE_POS, 8.0, 15.0))
	if z > -62.0 and z < 38.0:
		var pd: float = absf(x - path_x(z))
		flat = maxf(flat, (1.0 - smoothstep(2.5, 7.0, pd)) * 0.8)
	# Этап 3 (2.1): мелкий детальный шум с фиксированным seed — кочки;
	# глушится на площадках/тропинке/озере. Овраг-плавная ложбина на севере.
	var detail: float = (_noise2(x * 0.09, z * 0.09) * 0.55 + _noise2(x * 0.33 + 40.0, z * 0.33) * 0.22) * (1.0 - lake_k) if use_detail_noise else 0.0
	var gully: float = (exp(-pow((z + 85.0 - 14.0 * sin(x * 0.018 + 1.2)) / 9.0, 2.0)) * 1.1) if use_detail_noise else 0.0
	h = h * (1.0 - flat) + (detail - gully) * (1.0 - flat)
	return h


## Детерминированный value-noise (seed зашит в хеш): одна карта на seed,
## чистый от x,z — HeightMap и меш совпадают автоматически.
static func _noise2(x: float, z: float) -> float:
	var xi := floori(x)
	var zi := floori(z)
	var xf := x - float(xi)
	var zf := z - float(zi)
	var sx := xf * xf * (3.0 - 2.0 * xf)
	var sz := zf * zf * (3.0 - 2.0 * zf)
	var a := _hash2(xi, zi)
	var b := _hash2(xi + 1, zi)
	var c := _hash2(xi, zi + 1)
	var d := _hash2(xi + 1, zi + 1)
	return lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sz) * 2.0 - 1.0


static func _hash2(x: int, z: int) -> float:
	var n := x * 374761393 + z * 668265263 + 1442695041
	n = (n ^ (n >> 13)) * 1274126177
	return float(n & 0xFFFFFF) / float(0xFFFFFF)


static func _flatten_factor(p: Vector2, c: Vector2, inner: float, outer: float) -> float:
	return 1.0 - smoothstep(inner, outer, p.distance_to(c))


static func ground_pos(x: float, z: float, y_offset: float = 0.0) -> Vector3:
	return Vector3(x, height_at(x, z) + y_offset, z)


## Ограничивает позицию картой (±200 минус запас), высоту не трогает.
static func clamp_to_map(p: Vector3, margin: float = 2.0) -> Vector3:
	var lim := MAP_HALF - margin
	return Vector3(clampf(p.x, -lim, lim), p.y, clampf(p.z, -lim, lim))


## Расстояние от точки (x,z) до тропинки лагерь–деревня (для цвета/расстановки).
static func path_distance(x: float, z: float) -> float:
	if z < -62.0 or z > 38.0:
		return 999.0
	return absf(x - path_x(z))
