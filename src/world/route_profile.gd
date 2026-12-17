class_name RouteProfile
extends RefCounted
## Данные маршрута «Ночного рейса»: осевая линия, ширина дороги, привязка событий.
## Все события заданы долями общей длины, поэтому хронометраж не разъезжается
## при правке формы трассы.

const TARGET_LENGTH := 3400.0
const ROAD_HALF_BASE := 4.2
const ROAD_HALF_START := 6.4
const ROAD_HALF_STALLED_EXTRA := 2.7
const ROAD_HALF_DEST := 8.2

const START_S := 15.0
const F_ELK := 0.360
const F_STALLED := 0.560
const F_CROSSING := 0.775
const F_VILLAGE := 0.800
const F_DEST := 0.962

const START_YARD_END := 64.0


static func s_elk(total: float) -> float:
	return total * F_ELK


static func s_stalled(total: float) -> float:
	return total * F_STALLED


static func s_crossing(total: float) -> float:
	return total * F_CROSSING


static func s_village(total: float) -> float:
	return total * F_VILLAGE


static func s_dest(total: float) -> float:
	return total * F_DEST


static func centerline() -> Array[Vector2]:
	## Контрольные точки осевой линии (x, z). Дорога уходит на юг (-Z).
	return [
		Vector2(0, 0), Vector2(0, -50), Vector2(3, -105), Vector2(10, -160),
		Vector2(20, -215), Vector2(28, -270), Vector2(32, -330), Vector2(30, -390),
		Vector2(22, -450), Vector2(10, -505), Vector2(-4, -560), Vector2(-18, -615),
		Vector2(-28, -675), Vector2(-30, -740), Vector2(-24, -800), Vector2(-12, -860),
		Vector2(2, -915), Vector2(18, -970), Vector2(34, -1025), Vector2(46, -1085),
		Vector2(50, -1150), Vector2(44, -1215), Vector2(30, -1270), Vector2(12, -1325),
		Vector2(-8, -1380), Vector2(-26, -1440), Vector2(-36, -1505), Vector2(-34, -1575),
		Vector2(-22, -1640), Vector2(-4, -1700), Vector2(16, -1755), Vector2(34, -1815),
		Vector2(44, -1880), Vector2(44, -1950), Vector2(36, -2015), Vector2(24, -2080),
		Vector2(16, -2145), Vector2(14, -2215), Vector2(20, -2285), Vector2(32, -2350),
		Vector2(48, -2415), Vector2(64, -2480), Vector2(78, -2550), Vector2(84, -2625),
		Vector2(80, -2700), Vector2(68, -2770), Vector2(52, -2835), Vector2(36, -2900),
		Vector2(22, -2970), Vector2(14, -3045), Vector2(12, -3120), Vector2(16, -3195),
		Vector2(22, -3265), Vector2(26, -3340), Vector2(26, -3410), Vector2(24, -3470),
	]


static func road_half_width(s: float, total: float) -> float:
	## Половина ширины проезжей части в метрах на позиции s.
	var w := ROAD_HALF_BASE
	# Стартовая площадка у гаражей.
	var start_k := 1.0 - smoothstep(34.0, RouteProfile.START_YARD_END, s)
	w = lerpf(w, ROAD_HALF_START, start_k)
	# Локальное расширение у машины в кювете (съезд/обочина).
	var st := s_stalled(total)
	var stall_k := smoothstep(st - 26.0, st - 10.0, s) * (1.0 - smoothstep(st + 10.0, st + 28.0, s))
	w = maxf(w, ROAD_HALF_BASE + ROAD_HALF_STALLED_EXTRA * stall_k)
	# Площадка для разгрузки у магазина в конце маршрута.
	var dst := s_dest(total)
	var dest_k := smoothstep(dst - 68.0, dst - 36.0, s) * (1.0 - smoothstep(dst + 34.0, total - 3.0, s))
	w = maxf(w, lerpf(ROAD_HALF_BASE, ROAD_HALF_DEST, dest_k))
	return w
