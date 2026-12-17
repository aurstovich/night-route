class_name RouteData
extends RefCounted
## Геометрия трассы: сглаженная осевая линия (Catmull-Rom), равномерный кэш
## точек через ~2 м, высоты, рамки и поиск ближайшей позиции.

const DENSE_SAMPLES_PER_SEGMENT := 12

var total_length: float = RouteProfile.TARGET_LENGTH
var cache_step: float = 2.0
var cache_count: int = 0
var cache_s: PackedFloat32Array = PackedFloat32Array()
var cache_pos: PackedVector3Array = PackedVector3Array()
var cache_fwd: PackedVector3Array = PackedVector3Array()


func _init() -> void:
	_build()


func _build() -> void:
	var pts: Array[Vector2] = RouteProfile.centerline()
	var dense := _dense_points(pts)
	for _attempt in 5:
		var length := _polyline_length(dense)
		var factor := RouteProfile.TARGET_LENGTH / length
		if absf(factor - 1.0) < 0.0006:
			break
		for i in pts.size():
			pts[i] = pts[i] * factor
		dense = _dense_points(pts)
	var final_len := _polyline_length(dense)
	total_length = final_len

	# Равномерная выборка по длине дуги с шагом ~2 м.
	cache_count = int(round(total_length / 2.0)) + 1
	cache_step = total_length / float(cache_count - 1)
	cache_s.resize(cache_count)
	cache_pos.resize(cache_count)
	cache_fwd.resize(cache_count)

	# Накопленные длины плотной ломаной.
	var dense_len: PackedFloat32Array = PackedFloat32Array()
	dense_len.resize(dense.size())
	dense_len[0] = 0.0
	for i in range(1, dense.size()):
		dense_len[i] = dense_len[i - 1] + dense[i].distance_to(dense[i - 1])

	var j := 0
	for i in cache_count:
		var s := float(i) * cache_step
		cache_s[i] = s
		while j < dense.size() - 2 and dense_len[j + 1] < s:
			j += 1
		var seg_len := dense_len[j + 1] - dense_len[j]
		var f := 0.0 if seg_len < 0.0001 else clampf((s - dense_len[j]) / seg_len, 0.0, 1.0)
		var p2 := dense[j].lerp(dense[j + 1], f)
		cache_pos[i] = Vector3(p2.x, height_at(s), p2.y)

	for i in cache_count:
		var i0 := maxi(i - 1, 0)
		var i1 := mini(i + 1, cache_count - 1)
		var d := cache_pos[i1] - cache_pos[i0]
		d.y = 0.0
		if d.length() < 0.0001:
			d = Vector3(0, 0, -1)
		cache_fwd[i] = d.normalized()


func _dense_points(pts: Array[Vector2]) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	out.append(pts[0])
	for i in n - 1:
		var p0: Vector2 = pts[maxi(i - 1, 0)]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		var p3: Vector2 = pts[mini(i + 2, n - 1)]
		for k in range(1, DENSE_SAMPLES_PER_SEGMENT + 1):
			var t := float(k) / float(DENSE_SAMPLES_PER_SEGMENT)
			var t2 := t * t
			var t3 := t2 * t
			var q: Vector2 = 0.5 * (
				2.0 * p1
				+ (p2 - p0) * t
				+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
			)
			out.append(q)
	return out


func _polyline_length(poly: PackedVector2Array) -> float:
	var l := 0.0
	for i in range(1, poly.size()):
		l += poly[i].distance_to(poly[i - 1])
	return l


func height_at(s: float) -> float:
	## Плавный профиль высоты: лёгкие подъёмы/спуски и спуск к деревне.
	var h := 0.75 * sin(s * TAU / 1150.0) + 0.35 * sin(s * TAU / 431.0 + 1.3)
	var village_k := smoothstep(RouteProfile.F_VILLAGE * total_length, total_length, s)
	h -= 1.8 * village_k
	return h


func sample_frame(s: float) -> Dictionary:
	## Позиция и горизонтальные оси на расстоянии s от старта.
	var ss := clampf(s, 0.0, total_length)
	var f := ss / cache_step
	var i0 := clampi(int(floor(f)), 0, cache_count - 1)
	var i1 := clampi(i0 + 1, 0, cache_count - 1)
	var t := clampf(f - float(i0), 0.0, 1.0)
	var pos := cache_pos[i0].lerp(cache_pos[i1], t)
	var fwd := cache_fwd[i0].lerp(cache_fwd[i1], t)
	if fwd.length() < 0.0001:
		fwd = cache_fwd[i0]
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	return {
		"pos": pos,
		"s": ss,
		"forward": fwd,
		"right": right,
		"width": RouteProfile.road_half_width(ss, total_length),
	}


func sample_pos(s: float) -> Vector3:
	return sample_frame(s)["pos"]


func sample_point_at(s: float, lateral: float, up: float = 0.0) -> Vector3:
	## Точка на маршруте: s вдоль, lateral вправо (+), up вверх.
	var fr := sample_frame(s)
	return (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lateral + Vector3.UP * up


func ground_basis(s: float) -> Basis:
	## Базис, у которого локальная -Z смотрит вперёд по маршруту, +X — вправо.
	var fr := sample_frame(s)
	var fwd: Vector3 = fr["forward"]
	var right: Vector3 = fr["right"]
	return Basis(right, Vector3.UP, -fwd).orthonormalized()


func yaw_at(s: float) -> float:
	var fwd: Vector3 = sample_frame(s)["forward"]
	return atan2(-fwd.x, -fwd.z)


func nearest_s(pos: Vector3, hint_s: float = -1.0, window: float = 60.0) -> float:
	## Ближайшая позиция на осевой (в метрах от старта). При заданном hint_s
	## ищет только рядом, иначе — по всей трассе.
	var best_i := 0
	var best_d := INF
	var from_i := 0
	var to_i := cache_count - 1
	if hint_s >= 0.0:
		var half := int(ceil(window / cache_step))
		var c := clampi(int(round(hint_s / cache_step)), 0, cache_count - 1)
		from_i = maxi(0, c - half)
		to_i = mini(cache_count - 1, c + half)
	for i in range(from_i, to_i + 1):
		var p := cache_pos[i]
		var dx := pos.x - p.x
		var dz := pos.z - p.z
		var d := dx * dx + dz * dz
		if d < best_d:
			best_d = d
			best_i = i
	var p := cache_pos[best_i]
	var fwd := cache_fwd[best_i]
	var along := (pos.x - p.x) * fwd.x + (pos.z - p.z) * fwd.z
	return clampf(cache_s[best_i] + along, 0.0, total_length)


func lateral_offset(pos: Vector3, s: float) -> float:
	## Смещение точки вправо (+) или влево (-) от осевой на позиции s.
	var fr := sample_frame(s)
	var rel: Vector3 = pos - (fr["pos"] as Vector3)
	return rel.dot(fr["right"] as Vector3)


func transform_at(s: float, lateral: float = 0.0, up: float = 0.0) -> Transform3D:
	## Готовый Transform3D: позиция на дороге, локальная -Z — вперёд по маршруту.
	var b := ground_basis(s)
	var origin := sample_point_at(s, lateral, up)
	return Transform3D(b, origin)
