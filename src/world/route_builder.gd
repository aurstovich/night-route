class_name RouteBuilder
extends Node3D
## Процедурная сборка всего мира вдоль маршрута: дорога, рельеф, сугробы,
## столбы с проводами и фонарями, ели, гаражи, деревня, магазин, знаки, коллизии.

const ROAD_ROW_STEP := 3.0
const TERRAIN_ROW_STEP := 4.0
const SNOWBANK_ROW_STEP := 4.0
const GROUND_OFFSETS: Array[float] = [0.0, 1.4, 3.6, 7.0, 12.0, 19.0, 28.0, 40.0, 56.0]
const SNOWBANK_PROFILE: Array[Vector2] = [
	Vector2(-0.05, 0.0), Vector2(0.32, 0.36), Vector2(0.78, 0.68),
	Vector2(1.30, 0.82), Vector2(1.90, 0.60), Vector2(2.50, 0.05),
]
const POLE_START_S := 8.5
const POLE_SPACING := 46.0
const LAMP_DEAD: Array[int] = [3, 11, 18, 27, 36, 41, 50, 58, 66]
const LAMP_FLICKER: Array[int] = [5, 15, 25, 33, 47, 55, 64]
const COLLIDER_SEG := 5.0
# Расчищенная полоса отвода вдоль ж/д пути у переезда (по дуге s от переезда)
const CROSS_CORRIDOR_HALF := 7.0
const CROSS_CORRIDOR_BLEND := 14.0
const CROSS_CORRIDOR_Y := -0.26

var route: RouteData
var lamps: Array[Dictionary] = []
var shop_light: OmniLight3D


func build(route_data: RouteData) -> void:
	route = route_data
	name = "RouteBuilder"
	_build_road()
	_build_terrain()
	_build_snowbanks()
	_build_poles_and_wires()
	_build_trees()
	_build_yard()
	_build_village()
	_build_shop()
	_build_signs()
	_build_colliders()


# ================================================================ РЕЛЬЕФ
func _hill_factor(s: float) -> float:
	var total := route.total_length
	var s_v := RouteProfile.s_village(total)
	var s_c := RouteProfile.s_crossing(total)
	var k := smoothstep(52.0, 92.0, s)
	k *= 1.0 - 0.88 * smoothstep(s_v - 35.0, s_v + 45.0, s)
	var ck := smoothstep(s_c - 24.0, s_c - 10.0, s) * (1.0 - smoothstep(s_c + 10.0, s_c + 24.0, s))
	k *= 1.0 - 0.92 * ck
	return clampf(k, 0.06, 1.0)


func terrain_rise(s: float, lateral: float) -> float:
	## Превышение рельефа над уровнем дороги на позиции s в стороне lateral.
	var total := route.total_length
	var w := RouteProfile.road_half_width(s, total)
	var d := absf(lateral)
	if d <= w:
		return -0.04
	var x := d - w
	var k := _hill_factor(s)
	var side_slope := 0.15 if lateral > 0.0 else 0.08
	var rise := 0.07 * minf(x, 1.8) + side_slope * k * maxf(x - 1.8, 0.0)
	rise = minf(rise, 17.0)
	var bump := (
		sin(s * 0.105 + x * 0.22 + (1.3 if lateral > 0.0 else 4.1)) * 0.5
		+ sin(s * 0.047 + x * 0.09 + 2.0) * 0.7
		+ sin(s * 0.29 + lateral * 0.45) * 0.16
	)
	rise += bump * (0.25 + 0.75 * k) * clampf((x - 1.0) / 7.0, 0.0, 1.0) * 0.9
	rise += 0.32 * exp(-pow((x - 1.3) / 1.1, 2.0)) * (0.35 + 0.65 * k)
	return maxf(rise, -0.02)


func _snowbank_factor(s: float, side: float) -> float:
	var total := route.total_length
	var f := 1.0
	f *= smoothstep(30.0, 42.0, s)
	var sc := RouteProfile.s_crossing(total)
	var ca := smoothstep(sc - 17.0, sc - 10.0, s)
	var cb := 1.0 - smoothstep(sc + 10.0, sc + 17.0, s)
	f *= 1.0 - ca * cb
	if side > 0.0:
		var sd := RouteProfile.s_dest(total)
		var da := smoothstep(sd - 78.0, sd - 60.0, s)
		var db := 1.0 - smoothstep(sd + 27.0, sd + 40.0, s)
		f *= 1.0 - da * db
		# разрыв сугроба у ряда гаражей на въезде в деревню (как на фото-референсе)
		var sv := RouteProfile.s_village(total)
		var ga := smoothstep(sv - 6.0, sv + 0.5, s)
		var gb := 1.0 - smoothstep(sv + 25.0, sv + 33.0, s)
		f *= 1.0 - ga * gb
	return clampf(f, 0.0, 1.0)


func _corridor_factor(s: float) -> float:
	## 1 — на оси ж/д полосы отвода у переезда (снег расчищен), 0 — обычный рельеф.
	var sc := RouteProfile.s_crossing(route.total_length)
	return 1.0 - smoothstep(CROSS_CORRIDOR_HALF, CROSS_CORRIDOR_BLEND, absf(s - sc))


# ================================================================ ДОРОГА
func _build_road() -> void:
	var st := MeshKit.new_st()
	var cols := 6
	var rows := int(ceil(route.total_length / ROAD_ROW_STEP)) + 1
	var grid: Array = []
	var row_s: Array[float] = []
	for i in rows:
		var s := minf(float(i) * ROAD_ROW_STEP, route.total_length)
		row_s.append(s)
		var fr := route.sample_frame(s)
		var pos: Vector3 = fr["pos"]
		var right: Vector3 = fr["right"]
		var w: float = fr["width"]
		var row: Array = []
		for c in cols:
			var t := float(c) / float(cols - 1)
			var lat := lerpf(-w, w, t)
			var crown := 0.05 * (1.0 - pow(2.0 * t - 1.0, 2.0))
			row.append(pos + right * lat + Vector3.UP * crown)
		grid.append(row)

	for i in rows - 1:
		for c in cols - 1:
			var a: Vector3 = grid[i][c]
			var b: Vector3 = grid[i][c + 1]
			var c2: Vector3 = grid[i + 1][c + 1]
			var d: Vector3 = grid[i + 1][c]
			var u0 := float(c) / float(cols - 1)
			var u1 := float(c + 1) / float(cols - 1)
			var v0 := row_s[i] / 9.0
			var v1 := row_s[i + 1] / 9.0
			_emit_quad_uv(st, a, b, c2, d, u0, u1, v0, v1, Vector3.UP, Color.WHITE)

	var mesh := MeshKit.commit(st)
	var mi := MeshInstance3D.new()
	mi.name = "Road"
	mi.mesh = mesh
	mi.material_override = MatLib.vertex_lit_tex("snow_road.png", {"color": Color(1.0, 1.0, 1.03)})
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _emit_quad_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0: float, u1: float, v0: float, v1: float, normal: Vector3, color: Color, col_b: Color = Color(-1, 0, 0), col_c: Color = Color(-1, 0, 0), col_d: Color = Color(-1, 0, 0)) -> void:
	var cb := color if col_b.r < 0.0 else col_b
	var cc := color if col_c.r < 0.0 else col_c
	var cd := color if col_d.r < 0.0 else col_d
	MeshKit.st_vertex(st, a, normal, color, Vector2(u0, v0))
	MeshKit.st_vertex(st, b, normal, cb, Vector2(u1, v0))
	MeshKit.st_vertex(st, c, normal, cc, Vector2(u1, v1))
	MeshKit.st_vertex(st, a, normal, color, Vector2(u0, v0))
	MeshKit.st_vertex(st, c, normal, cc, Vector2(u1, v1))
	MeshKit.st_vertex(st, d, normal, cd, Vector2(u0, v1))


# ================================================================ РЕЛЬЕФ ПО СТОРОНАМ
func _build_terrain() -> void:
	var st := MeshKit.new_st()
	var rows := int(ceil(route.total_length / TERRAIN_ROW_STEP)) + 1
	var ncol := GROUND_OFFSETS.size()
	for side in [-1.0, 1.0]:
		var grid: Array = []
		for i in rows:
			var s := minf(float(i) * TERRAIN_ROW_STEP, route.total_length)
			var fr := route.sample_frame(s)
			var pos: Vector3 = fr["pos"]
			var right: Vector3 = fr["right"]
			var w: float = fr["width"]
			var row: Array = []
			for k in ncol:
				var off: float = GROUND_OFFSETS[k]
				var lat: float = side * (w + off)
				var y: float = pos.y + terrain_rise(s, lat)
				if k == 0:
					y = pos.y - 0.06
				else:
					var cf := _corridor_factor(s)
					if cf > 0.0:
						y = lerpf(y, pos.y + CROSS_CORRIDOR_Y, cf)
				row.append({
					"p": Vector3(pos.x, y, pos.z) + right * lat,
					"uv": Vector2(lat * 0.17, s * 0.17),
					"col": Color(1.0, 1.0, 1.05) * (0.90 + 0.10 * (1.0 - float(k) / float(ncol - 1))),
				})
			grid.append(row)
		for i in rows - 1:
			for k in ncol - 1:
				var qa: Dictionary = grid[i][k]
				var qb: Dictionary = grid[i][k + 1]
				var qc: Dictionary = grid[i + 1][k + 1]
				var qd: Dictionary = grid[i + 1][k]
				# два треугольника, UV из мировых координат
				var tri := [[qa, qb, qc], [qa, qc, qd]]
				if side < 0.0:
					tri = [[qa, qc, qb], [qa, qd, qc]]
				for t3 in tri:
					for v in t3:
						MeshKit.st_vertex(st, v["p"], Vector3.UP, v["col"], v["uv"])
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = MeshKit.commit(st)
	mi.material_override = MatLib.vertex_lit_tex("terrain_snow.png", {"color": Color(1.05, 1.07, 1.12)})
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ================================================================ СУГРОБЫ
func _build_snowbanks() -> void:
	var st := MeshKit.new_st()
	var rows := int(ceil(route.total_length / SNOWBANK_ROW_STEP)) + 1
	var ncol := SNOWBANK_PROFILE.size()
	for side in [-1.0, 1.0]:
		var grid: Array = []
		for i in rows:
			var s := minf(float(i) * SNOWBANK_ROW_STEP, route.total_length)
			var fr := route.sample_frame(s)
			var pos: Vector3 = fr["pos"]
			var right: Vector3 = fr["right"]
			var w: float = fr["width"]
			var fac := _snowbank_factor(s, side)
			var wobble := 0.84 + 0.20 * sin(s * 0.21 + side * 1.7) + 0.12 * sin(s * 0.083 + side * 2.3)
			var row: Array = []
			for k in ncol:
				var prof: Vector2 = SNOWBANK_PROFILE[k]
				var lat: float = side * (w + prof.x)
				var h: float = prof.y * fac * maxf(wobble, 0.6)
				# при fac = 0 (разрывы у дворов/переезда) полоса целиком уходит под снег,
				# чтобы не было z-fighting с дорогой и рельефом
				var y := pos.y + h + 0.015 - 0.45 * (1.0 - fac)
				var p := Vector3(pos.x, y, pos.z) + right * lat
				var shade := 0.86 + 0.06 * (prof.y / 0.82) + 0.03 * sin(s * 0.37 + k)
				row.append({
					"p": p,
					"uv": Vector2(prof.x / 1.6 + side * 0.13, s / 3.4),
					"col": Color(1.0, 1.0, 1.03) * clampf(shade, 0.74, 1.0),
				})
			grid.append(row)
		for i in rows - 1:
			for k in ncol - 1:
				var qa: Dictionary = grid[i][k]
				var qb: Dictionary = grid[i][k + 1]
				var qc: Dictionary = grid[i + 1][k + 1]
				var qd: Dictionary = grid[i + 1][k]
				var tri := [[qa, qb, qc], [qa, qc, qd]]
				if side < 0.0:
					tri = [[qa, qc, qb], [qa, qd, qc]]
				for t3 in tri:
					for v in t3:
						MeshKit.st_vertex(st, v["p"], Vector3.UP, v["col"], v["uv"])
	var mi := MeshInstance3D.new()
	mi.name = "Snowbanks"
	mi.mesh = MeshKit.commit(st)
	mi.material_override = MatLib.vertex_lit_tex("snowbank.png", {"color": Color(1.02, 1.04, 1.08)})
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ================================================================ СТОЛБЫ, ПРОВОДА, ФОНАРИ
func _build_poles_and_wires() -> void:
	var mesh_lamp := Models.pole_mesh(true)
	var mesh_plain := Models.pole_mesh(false)
	var pole_mat := MatLib.vertex_lit()
	var wire_st := MeshKit.new_st()
	var prev_attach: Array = []
	var idx := 0
	var s := POLE_START_S
	while s < route.total_length - 12.0:
		var fr := route.sample_frame(s)
		var w: float = fr["width"]
		var lat := w + 1.75
		var base: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
		var pole_gy := terrain_rise(s, lat) * 0.25 + 0.03
		var pole_cf := _corridor_factor(s)
		if pole_cf > 0.0:
			pole_gy = lerpf(pole_gy, CROSS_CORRIDOR_Y - 0.07, pole_cf)
		base.y += pole_gy
		var has_arm := true
		var is_dead := idx in LAMP_DEAD
		var is_flicker := idx in LAMP_FLICKER
		var node := Node3D.new()
		node.name = "Pole_%d" % idx
		node.transform = Transform3D(route.ground_basis(s), base)
		add_child(node)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh_lamp if has_arm else mesh_plain
		mi.material_override = pole_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)

		var attach_world: Array = []
		for ax in Models.WIRE_ATTACH_X:
			attach_world.append(node.transform * Vector3(ax, Models.WIRE_ATTACH_Y, 0.0))
		if not prev_attach.is_empty():
			for wi in 3:
				_add_wire(wire_st, prev_attach[wi], attach_world[wi], idx * 3 + wi)
		prev_attach = attach_world

		if has_arm:
			var bulb_local: Vector3 = Models.POLE_LAMP_ANCHOR + Vector3(0, 0.02, 0)
			if is_dead:
				MeshKit.sphere(node, 0.085, bulb_local, Models.c(Color(0.10, 0.10, 0.10)), 8, 5)
			else:
				MeshKit.sphere(node, 0.095, bulb_local, MatLib.unlit_color(Color(1.0, 0.72, 0.42), 3.2), 8, 5)
				var hp := Models.POLE_LAMP_ANCHOR + Vector3(0, -0.04, 0)
				var halo_big := MeshKit.make_halo(node, hp, Color(1.0, 0.62, 0.30, 0.50), 4.2)
				var halo_small := MeshKit.make_halo(node, hp, Color(1.0, 0.78, 0.48, 0.9), 1.6)
				var light := OmniLight3D.new()
				light.position = hp + Vector3(0, -0.08, 0)
				light.light_color = Color(1.0, 0.62, 0.30)
				light.light_energy = 13.0
				light.omni_range = 32.0
				light.omni_attenuation = 1.15
				light.light_volumetric_fog_energy = 2.8
				light.light_specular = 0.0
				light.shadow_enabled = false
				light.visible = false
				node.add_child(light)
				lamps.append({
					"light": light,
					"pos": node.transform * hp,
					"base_energy": 13.0,
					"flicker": is_flicker,
					"phase": float(idx) * 1.37,
					"halo_big": halo_big,
					"halo_small": halo_small,
				})
		idx += 1
		s += POLE_SPACING

	var wire_mi := MeshInstance3D.new()
	wire_mi.name = "Wires"
	wire_mi.mesh = MeshKit.commit(wire_st)
	wire_mi.material_override = MatLib.vertex_lit({"snap": 0.55})
	wire_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wire_mi)


func _add_wire(st: SurfaceTool, a: Vector3, b: Vector3, seed_i: int) -> void:
	var sag := 0.85 + 0.18 * sin(float(seed_i) * 1.73)
	var pts := PackedVector3Array()
	var segs := 6
	for k in segs + 1:
		var t := float(k) / float(segs)
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		pts.append(p)
	MeshKit.st_tube(st, pts, 0.05, Color(0.04, 0.042, 0.05), 4)


# ================================================================ ЕЛИ
func _build_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	var total := route.total_length
	var s_v := RouteProfile.s_village(total)
	var s_c := RouteProfile.s_crossing(total)
	var s_st := RouteProfile.s_stalled(total)
	var s_el := RouteProfile.s_elk(total)
	var xf0: Array[Transform3D] = []
	var xf1: Array[Transform3D] = []
	var col0: Array[Color] = []
	var col1: Array[Color] = []
	var s := 72.0
	while s < total - 16.0:
		for side in [-1.0, 1.0]:
			var attempts := 2 if rng.randf() < 0.42 else 1
			for _a in attempts:
				if s > s_v - 15.0 and rng.randf() > 0.17:
					continue
				if absf(s - s_c) < 15.0:
					continue
				if absf(s - s_st) < 17.0:
					continue
				if absf(s - s_el) < 12.0:
					continue
				if s < 96.0 and rng.randf() < 0.5:
					continue
				var w := RouteProfile.road_half_width(s, total)
				var extra := 2.8 + pow(rng.randf(), 1.5) * 39.0
				if s > s_v - 15.0:
					extra = 24.0 + rng.randf() * 20.0
				var lat: float = side * (w + extra)
				var ss := s + rng.randf() * 3.4
				var p := route.sample_point_at(ss, lat, 0.0)
				p.y = route.sample_pos(ss).y + terrain_rise(ss, lat) - 0.2
				var sc := 0.72 + rng.randf() * 0.58
				var sy := sc * (0.9 + rng.randf() * 0.28)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sy, sc))
				var xf := Transform3D(basis, p)
				var v := 0.80 + rng.randf() * 0.30
				var col := Color(v, v, v)
				if rng.randf() < 0.5:
					xf0.append(xf)
					col0.append(col)
				else:
					xf1.append(xf)
					col1.append(col)
		s += 3.6
	_make_tree_multimesh(0, xf0, col0)
	_make_tree_multimesh(1, xf1, col1)


func _make_tree_multimesh(variant: int, xforms: Array[Transform3D], colors: Array[Color]) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = Models.tree_mesh(variant)
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Trees_%d" % variant
	mmi.multimesh = mm
	mmi.material_override = MatLib.vertex_lit()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ================================================================ ГАРАЖНЫЙ ДВОР (СТАРТ)
func _build_yard() -> void:
	var total := route.total_length
	var fr0 := route.sample_frame(0.8)
	var w0: float = fr0["width"]
	var gate := Node3D.new()
	gate.name = "YardGate"
	gate.transform = Transform3D(route.ground_basis(0.8), fr0["pos"])
	add_child(gate)
	var brick := Models.m("brick.png", {"color": Color(0.82, 0.80, 0.76)})
	var snow_mat := Models.m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	for sx in [-1.0, 1.0]:
		var px: float = sx * (w0 - 0.35)
		MeshKit.box(gate, Vector3(0.62, 2.7, 0.62), Vector3(px, 1.35, 0), brick)
		MeshKit.box(gate, Vector3(0.76, 0.14, 0.76), Vector3(px, 2.74, 0), snow_mat)
	var gate_mat := Models.m("metal_rust.png", {"color": Color(0.60, 0.70, 0.68)})
	var panel_w := w0 - 0.66
	for sx in [-1.0, 1.0]:
		var cx: float = sx * panel_w * 0.5
		MeshKit.box(gate, Vector3(panel_w, 2.0, 0.10), Vector3(cx, 1.06, 0), gate_mat)
		MeshKit.box(gate, Vector3(panel_w * 0.94, 0.08, 0.16), Vector3(cx, 2.12, 0), snow_mat)

	# ряд гаражей справа
	for gi in 5:
		var gs := 12.0 + float(gi) * 4.6
		var fr := route.sample_frame(gs)
		var lat: float = float(fr["width"]) + 3.55
		var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
		pos.y += 0.03
		var node := Node3D.new()
		node.name = "Garage_%d" % gi
		node.transform = Transform3D(Models.face_basis(-(fr["right"] as Vector3)), pos)
		add_child(node)
		var wall := brick if gi % 2 == 0 else Models.m("concrete.png")
		Models.add_garage(node, "garage_door_%d.png" % (gi + 1), wall)

	# сторожка слева
	var fr_b := route.sample_frame(3.6)
	var b_lat: float = -(float(fr_b["width"]) + 3.6)
	var b_pos: Vector3 = (fr_b["pos"] as Vector3) + (fr_b["right"] as Vector3) * b_lat
	b_pos.y += 0.05
	var booth := Node3D.new()
	booth.name = "Booth"
	booth.transform = Transform3D(Models.face_basis(fr_b["right"] as Vector3), b_pos)
	add_child(booth)
	MeshKit.box(booth, Vector3(2.7, 2.55, 2.9), Vector3(0, 1.28, 0), Models.m("brick.png", {"color": Color(0.8, 0.78, 0.74)}))
	MeshKit.box(booth, Vector3(3.1, 0.14, 3.3), Vector3(0, 2.6, 0), Models.m("roof_slate.png"))
	MeshKit.box(booth, Vector3(3.0, 0.13, 3.2), Vector3(0, 2.72, 0), snow_mat)
	MeshKit.box(booth, Vector3(0.95, 1.05, 0.06), Vector3(-0.45, 1.62, 1.47), Models.c(Color(0.08, 0.07, 0.06)))
	MeshKit.quad(booth, Vector2(0.86, 0.96), Vector3(-0.45, 1.62, 1.51), MatLib.unlit_tex("window_warm_1.png", 0.86, {"color": Color(1.0, 0.92, 0.8)}))
	MeshKit.box(booth, Vector3(0.92, 2.0, 0.08), Vector3(0.62, 1.08, 1.46), Models.m("wood_dark.png", {"color": Color(0.6, 0.52, 0.42), "vertex_color": false}))


# ================================================================ ДЕРЕВНЯ НИЖНИЕ СОСНЫ
func _build_village() -> void:
	var total := route.total_length
	var house_defs := [
		{"f": 0.809, "side": -1, "extra": 8.4, "w": 6.0, "d": 5.4, "warm": [0, 1], "var": 0, "tint": Color(1.0, 0.95, 0.88)},
		{"f": 0.823, "side": 1, "extra": 9.2, "w": 6.6, "d": 5.6, "warm": [1], "var": 1, "tint": Color(0.88, 0.84, 0.80)},
		{"f": 0.837, "side": -1, "extra": 8.0, "w": 5.6, "d": 5.0, "warm": [0], "var": 2, "tint": Color(1.02, 0.92, 0.82)},
		{"f": 0.852, "side": 1, "extra": 8.8, "w": 6.2, "d": 5.4, "warm": [0, 1], "var": 3, "tint": Color(0.94, 0.90, 0.86)},
		{"f": 0.866, "side": -1, "extra": 9.4, "w": 6.0, "d": 5.2, "warm": [], "var": 4, "tint": Color(0.80, 0.80, 0.80)},
		{"f": 0.879, "side": 1, "extra": 8.6, "w": 5.8, "d": 5.0, "warm": [0], "var": 5, "tint": Color(0.96, 0.88, 0.80)},
		{"f": 0.895, "side": -1, "extra": 9.0, "w": 6.4, "d": 5.6, "warm": [1], "var": 6, "tint": Color(1.0, 0.94, 0.86)},
		{"f": 0.911, "side": 1, "extra": 9.6, "w": 6.0, "d": 5.4, "warm": [0, 1], "var": 7, "tint": Color(0.90, 0.86, 0.82)},
		{"f": 0.928, "side": -1, "extra": 8.6, "w": 5.8, "d": 5.0, "warm": [0], "var": 8, "tint": Color(0.98, 0.92, 0.84)},
		{"f": 0.941, "side": -1, "extra": 11.0, "w": 5.4, "d": 4.8, "warm": [1], "var": 2, "tint": Color(0.86, 0.82, 0.78)},
	]
	for h in house_defs:
		var hs: float = float(h["f"]) * total
		var fr := route.sample_frame(hs)
		var w: float = fr["width"]
		var side: float = float(h["side"])
		var lat: float = side * (w + float(h["extra"]))
		var ground_y: float = (fr["pos"] as Vector3).y + terrain_rise(hs, lat) - 0.22
		var node := Node3D.new()
		node.name = "Izba_%d" % int(h["var"])
		var origin: Vector3 = Vector3((fr["pos"] as Vector3).x, ground_y, (fr["pos"] as Vector3).z) + (fr["right"] as Vector3) * lat
		node.transform = Transform3D(Models.face_basis(-(fr["right"] as Vector3) * side), origin)
		add_child(node)
		Models.add_izba(node, {
			"width": float(h["w"]),
			"depth": float(h["d"]),
			"roof_h": 1.8 + 0.22 * float(int(h["var"]) % 3),
			"variant": int(h["var"]),
			"warm_windows": h["warm"],
			"wood_tint": h["tint"],
			"chimney": int(h["var"]) % 3 != 1,
		})

	# ряд гаражей у въезда в деревню (справа, как на фото-референсе)
	var s_v0 := RouteProfile.s_village(total)
	var door_order := ["garage_door_4.png", "garage_door_5.png", "garage_door_2.png", "garage_door_3.png"]
	for gi in 4:
		var gs: float = s_v0 + 6.0 + float(gi) * 4.6
		var fr := route.sample_frame(gs)
		var lat: float = float(fr["width"]) + 3.5
		var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
		pos.y += terrain_rise(gs, lat) - 0.10
		var node := Node3D.new()
		node.name = "VillageGarage_%d" % gi
		node.transform = Transform3D(Models.face_basis(-(fr["right"] as Vector3)), pos)
		add_child(node)
		Models.add_garage(node, door_order[gi], Models.m("brick.png" if gi % 2 == 0 else "concrete.png", {"color": Color(0.78, 0.76, 0.72)}))

	# заборы вдоль улицы
	var fence_defs := [
		{"f": 0.817, "side": -1, "len": 34.0},
		{"f": 0.845, "side": 1, "len": 30.0},
		{"f": 0.872, "side": -1, "len": 26.0},
		{"f": 0.888, "side": 1, "len": 36.0},
		{"f": 0.904, "side": 1, "len": 22.0},
		{"f": 0.932, "side": -1, "len": 34.0},
	]
	for fd in fence_defs:
		var fs: float = float(fd["f"]) * total
		var fr := route.sample_frame(fs)
		var side: float = float(fd["side"])
		var lat: float = side * (float(fr["width"]) + 2.65)
		var p: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
		p.y += terrain_rise(fs, lat) - 0.05
		var node := Node3D.new()
		node.name = "Fence"
		node.transform = Transform3D(route.ground_basis(fs), p)
		add_child(node)
		Models.add_fence(node, float(fd["len"]), 1.05, Models.m("wood_dark.png", {"color": Color(0.95, 0.9, 0.86)}), false)

	# водонапорная башня на пригорке справа
	var tw_s: float = 0.849 * total
	var fr_t := route.sample_frame(tw_s)
	var tw_lat: float = float(fr_t["width"]) + 27.0
	var tw_pos: Vector3 = (fr_t["pos"] as Vector3) + (fr_t["right"] as Vector3) * tw_lat
	tw_pos.y += terrain_rise(tw_s, tw_lat)
	_add_water_tower(tw_pos)


func _add_water_tower(base: Vector3) -> void:
	var node := Node3D.new()
	node.name = "WaterTower"
	node.position = base
	add_child(node)
	var metal := Models.m("metal_rust.png", {"color": Color(0.55, 0.62, 0.72)})
	var dark := Models.c(Color(0.085, 0.10, 0.12))
	var snow := Models.m("snowbank.png", {"color": Color(0.78, 0.82, 0.92)})
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MeshKit.box(node, Vector3(0.28, 9.5, 0.28), Vector3(sx * 1.55, 4.75, sz * 1.55), dark)
	for yy in [3.0, 5.9, 8.7]:
		MeshKit.box(node, Vector3(3.4, 0.15, 0.15), Vector3(0, yy, 1.55), metal)
		MeshKit.box(node, Vector3(3.4, 0.15, 0.15), Vector3(0, yy, -1.55), metal)
		MeshKit.box(node, Vector3(0.15, 0.15, 3.4), Vector3(1.55, yy, 0), metal)
		MeshKit.box(node, Vector3(0.15, 0.15, 3.4), Vector3(-1.55, yy, 0), metal)
	MeshKit.cyl(node, 2.35, 2.35, 3.2, Vector3(0, 11.2, 0), Models.m("wood_dark.png", {"color": Color(0.82, 0.86, 0.95)}), Vector3.ZERO, 12)
	MeshKit.cyl(node, 0.06, 2.7, 1.6, Vector3(0, 13.6, 0), snow, Vector3.ZERO, 12)


# ================================================================ МАГАЗИН
func _build_shop() -> void:
	var total := route.total_length
	var sd := RouteProfile.s_dest(total)
	var fr := route.sample_frame(sd)
	var w: float = fr["width"]
	var depth := 5.4
	var lat := w + 1.35 + depth * 0.5
	var p: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
	p.y += 0.02
	var shop := Node3D.new()
	shop.name = "Shop"
	shop.transform = Transform3D(Models.face_basis(-(fr["right"] as Vector3)), p)
	add_child(shop)
	var data := Models.add_shop(shop)
	var light := OmniLight3D.new()
	light.position = data["lamp_pos"]
	light.light_color = Color(1.0, 0.72, 0.43)
	light.light_energy = 3.6
	light.omni_range = 16.0
	light.omni_attenuation = 1.3
	light.light_volumetric_fog_energy = 1.8
	light.light_specular = 0.0
	light.shadow_enabled = false
	shop.add_child(light)
	shop_light = light

	# снежная площадка перед магазином (большая, в тон рельефу, без резкого квадрата)
	var snow := Models.m("snowbank.png", {"color": Color(0.84, 0.87, 0.94)})
	MeshKit.box(shop, Vector3(18.0, 0.22, 13.0), Vector3(0.5, -0.075, 5.0), snow)
	MeshKit.box(shop, Vector3(3.4, 0.26, 2.2), Vector3(-4.2, 0.02, 2.2), snow, Vector3(0, 0.35, 0))
	MeshKit.box(shop, Vector3(3.0, 0.22, 2.0), Vector3(4.6, 0.0, 1.5), snow, Vector3(0, -0.3, 0))


# ================================================================ ЗНАКИ
func _build_signs() -> void:
	var total := route.total_length
	var posts := [
		{"s": 250.0, "tex": "km_12.png", "w": 0.96, "h": 0.48, "e": 0.62},
		{"s": 1140.0, "tex": "km_13.png", "w": 0.96, "h": 0.48, "e": 0.62},
		{"s": 2080.0, "tex": "km_14.png", "w": 0.96, "h": 0.48, "e": 0.62},
		{"s": 3040.0, "tex": "km_15.png", "w": 0.96, "h": 0.48, "e": 0.62},
		{"s": RouteProfile.s_crossing(total) - 52.0, "tex": "sign_crossing.png", "w": 1.12, "h": 0.45, "e": 0.56},
	]
	for pd in posts:
		var s: float = pd["s"]
		var fr := route.sample_frame(s)
		var w: float = fr["width"]
		var lat := w + 0.9
		var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
		pos.y += 0.10
		var node := Node3D.new()
		node.name = "Post"
		node.transform = Transform3D(route.ground_basis(s), pos)
		add_child(node)
		MeshKit.box(node, Vector3(0.11, 2.15, 0.11), Vector3(0, 1.06, 0), Models.m("concrete.png"))
		MeshKit.box(node, Vector3(pd["w"] + 0.06, pd["h"] + 0.06, 0.04), Vector3(0, 2.1, 0.07), Models.c(Color(0.16, 0.10, 0.08)))
		MeshKit.quad(node, Vector2(pd["w"], pd["h"]), Vector3(0, 2.1, 0.095), MatLib.unlit_tex(pd["tex"], pd["e"], {"color": Color(0.93, 0.93, 0.9)}))


# ================================================================ КОЛЛИЗИИ
func _build_colliders() -> void:
	var total := route.total_length
	var floor_body := StaticBody3D.new()
	floor_body.name = "RoadFloor"
	floor_body.collision_layer = 1
	floor_body.collision_mask = 0
	add_child(floor_body)
	var wall_body := StaticBody3D.new()
	wall_body.name = "RoadWalls"
	wall_body.collision_layer = 1
	wall_body.collision_mask = 0
	add_child(wall_body)

	var s := 0.0
	while s < total - 0.01:
		var s1 := minf(s + COLLIDER_SEG, total)
		var fr0 := route.sample_frame(s)
		var fr1 := route.sample_frame(s1)
		var p0: Vector3 = fr0["pos"]
		var p1: Vector3 = fr1["pos"]
		var right: Vector3 = fr0["right"]
		var sm := (s + s1) * 0.5
		var wm: float = RouteProfile.road_half_width(sm, total)
		var d := p1 - p0
		var dl := d.length()
		var f3 := d / maxf(dl, 0.001)
		var mid := (p0 + p1) * 0.5
		var z := -f3
		var y := z.cross(right).normalized()
		var b := Basis(right, y, z).orthonormalized()

		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(wm * 2.0 + 0.7, 0.5, dl + 0.6)
		cs.shape = box
		cs.transform = Transform3D(b, mid - y * 0.22)
		floor_body.add_child(cs)

		var bm := route.ground_basis(sm)
		for side in [-1.0, 1.0]:
			var wcs := CollisionShape3D.new()
			var wbox := BoxShape3D.new()
			wbox.size = Vector3(0.7, 3.4, dl + 0.9)
			wcs.shape = wbox
			var wall_pos: Vector3 = mid + right * (float(side) * (wm + 0.45)) + y * 1.0
			wcs.transform = Transform3D(bm, wall_pos)
			wall_body.add_child(wcs)
		s = s1

	for se in [0.35, total - 0.35]:
		var fr := route.sample_frame(se)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(float(fr["width"]) * 2.0 + 4.0, 4.0, 0.8)
		cs.shape = box
		cs.transform = Transform3D(route.ground_basis(se), (fr["pos"] as Vector3) + Vector3.UP * 1.5)
		wall_body.add_child(cs)
