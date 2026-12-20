class_name VanInterior
extends RefCounted
## Внутренний кузов УАЗ-452 «буханки» — всё, что видно из салона и через окна:
## металлические панели в цвет кузова со штампованными рёбрами жёсткости, потолок
## с поперечными рёбрами, перегородка с раздвижным окном, грузовой отсек с кожухами
## задних колёс, лавками вдоль бортов и окнами задних дверей, внутренние резиновые
## рамки окон, обивка передних дверей (карта, подлокотник, карман, ручка,
## стеклоподъёмник), пороги-накладки и резиновые коврики. Геометрия собирается в
## vertex-lit меши (SurfaceTool) в духе PS1; текстурированный пол и стёкла —
## отдельными нодами.

const W_IN := 0.90            # внутренняя полуширина салона
const FLOOR_Y := 0.765        # уровень пола
const CEIL_Y := 1.847         # потолок
const Z_FRONT := -1.93
const Z_REAR := 2.02          # внутренняя сторона задних дверей
const PART_F := 0.462         # перегородка: грань к кабине
const PART_B := 0.512         # перегородка: грань к грузовому отсеку
const DOOR_Z0 := -1.86        # проём водительской двери
const DOOR_Z1 := -0.54
const WIN_Y0 := 1.28          # боковые окна за передними дверями
const WIN_Y1 := 1.80
const WIN1_Z0 := -0.35
const WIN1_Z1 := 0.43
const WIN2_Z0 := 0.82
const WIN2_Z1 := 1.68
const PW_X0 := -0.30          # окно перегородки
const PW_X1 := 0.44
const PW_Y0 := 1.43
const PW_Y1 := 1.78
const RW_X0 := 0.15           # окна задних дверей (по модулю X)
const RW_X1 := 0.65
const RW_Y0 := 1.32
const RW_Y1 := 1.68

# --- цвета салона. Вершинные цвета шейдер не переводит из sRGB, поэтому палитра
# задана уже в линейном пространстве — так металл салона совпадает по тону с
# торпедо и деталями, окрашенными через lit_color (sRGB 0.34, 0.40, 0.16 и т.п.).
const PAINT := Color(0.0946, 0.1329, 0.022)          # олива кузова (sRGB 0.34, 0.40, 0.16)
const PAINT_L := Color(0.1626, 0.2187, 0.0397)       # светлее (sRGB 0.44, 0.505, 0.22)
const PAINT_D := Color(0.0593, 0.0862, 0.0153)       # темнее (sRGB 0.27, 0.325, 0.13)
const PAINT_DD := Color(0.0316, 0.0451, 0.0093)      # тёмный низ (sRGB 0.195, 0.235, 0.095)
const PAINT_CEIL := Color(0.0946, 0.1329, 0.0232)
const PAINT_CEIL_L := Color(0.1626, 0.2187, 0.0414)
const CARGO := Color(0.0783, 0.1096, 0.0196)
const CARGO_L := Color(0.1226, 0.1706, 0.0331)
const CARGO_D := Color(0.047, 0.066, 0.0134)
const RUBBER := Color(0.0054, 0.0054, 0.006)
const RUBBER_L := Color(0.0108, 0.0108, 0.0116)
const METAL := Color(0.0331, 0.0363, 0.038)
const METAL_L := Color(0.0946, 0.1005, 0.1005)
const VINYL := Color(0.031, 0.031, 0.030)             # серый дерматин (sRGB ~0.19)
const VINYL_L := Color(0.048, 0.048, 0.045)
const VINYL_D := Color(0.017, 0.017, 0.016)
const VISOR := Color(0.0363, 0.0347, 0.0301)          # козырьки (sRGB 0.21, 0.205, 0.19)
const VISOR_D := Color(0.0196, 0.0185, 0.0163)
const SILL := Color(0.0286, 0.0316, 0.0301)           # порог-накладка
const SILL_RIB := Color(0.0732, 0.0783, 0.0732)
const MAT := Color(0.0058, 0.006, 0.0066)             # резиновый коврик
const MAT_RIB := Color(0.0088, 0.0093, 0.010)

# ================================================================ сборка
static func build(root: Node3D, door_holder: Node3D) -> void:
	var st := MeshKit.new_st()     # неподвижный внутренний кузов
	var std := MeshKit.new_st()    # обивка водительской двери (едет с полотном)
	_build_ceiling(st)
	_build_sides(st)
	_build_partition(st)
	_build_cargo(st)
	_build_front(st)
	_build_cab_extras(st)
	_build_door_trim(std, -1.0)
	_build_door_trim(st, 1.0)
	# пол (резина): кабина и грузовой отсек
	var floor_tex := Models.m("floor_rubber.png", {"vertex_color": false})
	MeshKit.box(root, Vector3(1.80, 0.05, 2.39), Vector3(0.0, 0.74, -0.735), floor_tex)
	MeshKit.box(root, Vector3(1.80, 0.05, 1.51), Vector3(0.0, 0.74, 1.265), floor_tex)
	# стёкла перегородки (раздвижное окно: две створки); окна задних дверей прозрачные
	# (стёкла и проёмы — в van_body.gd, здесь только резиновые туннели-рамки)
	var glass_part := MatLib.glass(Color(0.30, 0.38, 0.48, 0.09), 0.22)
	MeshKit.quad(root, Vector2(0.357, PW_Y1 - PW_Y0), Vector3((PW_X0 + 0.057) * 0.5, (PW_Y0 + PW_Y1) * 0.5, 0.478), glass_part)
	MeshKit.quad(root, Vector2(0.357, PW_Y1 - PW_Y0), Vector3((0.083 + PW_X1) * 0.5, (PW_Y0 + PW_Y1) * 0.5, 0.496), glass_part)
	# меши
	var mi := MeshInstance3D.new()
	mi.name = "InteriorShell"
	mi.mesh = MeshKit.commit(st)
	mi.material_override = MatLib.vertex_lit()
	root.add_child(mi)
	var dmi := MeshInstance3D.new()
	dmi.name = "DriverDoorTrim"
	dmi.mesh = MeshKit.commit(std)
	dmi.material_override = MatLib.vertex_lit()
	door_holder.add_child(dmi)


# ================================================================ утилиты меша
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out_dir: Vector3,
		ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		n = (c - a).cross(d - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	var out_n := out_dir.normalized()
	if n.dot(out_n) > 0.0:
		# обход против часовой стрелки снаружи: для лицевой грани Godot (по часовой)
		# разворачиваем вершины, иначе нормаль подсветки перевернётся
		MeshKit.st_quad_grad(st, a, d, c, b, out_n, ca, cd, cc, cb)
	else:
		MeshKit.st_quad_grad(st, a, b, c, d, out_n, ca, cb, cc, cd)


static func _q1(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out_dir: Vector3, col: Color) -> void:
	_quad(st, a, b, c, d, out_dir, col, col, col, col)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out_dir: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	var out_n := out_dir.normalized()
	if n.dot(out_n) > 0.0:
		MeshKit.st_vertex(st, a, out_n, col, Vector2(0.0, 1.0))
		MeshKit.st_vertex(st, c, out_n, col, Vector2(1.0, 1.0))
		MeshKit.st_vertex(st, b, out_n, col, Vector2(0.5, 0.0))
	else:
		MeshKit.st_vertex(st, a, out_n, col, Vector2(0.0, 1.0))
		MeshKit.st_vertex(st, b, out_n, col, Vector2(0.5, 0.0))
		MeshKit.st_vertex(st, c, out_n, col, Vector2(1.0, 1.0))


static func _box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color, basis: Basis = Basis.IDENTITY) -> void:
	MeshKit.st_box(st, center, size, col, basis)


static func _boxg(st: SurfaceTool, center: Vector3, size: Vector3, col_bot: Color, col_top: Color, basis: Basis = Basis.IDENTITY) -> void:
	MeshKit.st_box_grad(st, center, size, col_bot, col_top, basis)


static func _wall_x(st: SurfaceTool, s: float, z0: float, z1: float, y0: float, y1: float,
		c_bot: Color, c_top: Color) -> void:
	## Вертикальная панель боковины (x = s*W_IN), лицом внутрь салона.
	var x := s * W_IN
	var mid := c_bot.lerp(c_top, 0.45)
	_quad(st, Vector3(x, y0, z0), Vector3(x, y0, z1), Vector3(x, y1, z1), Vector3(x, y1, z0),
		Vector3(-s, 0.0, 0.0), c_bot, c_bot.lerp(c_top, 0.30), c_top, mid)


static func _wall_z(st: SurfaceTool, z: float, dir_z: float, x0: float, x1: float, y0: float, y1: float,
		c_bot: Color, c_top: Color) -> void:
	## Вертикальная панель, лицом вдоль dir_z (перегородка, задние двери).
	var mid := c_bot.lerp(c_top, 0.45)
	_quad(st, Vector3(x0, y0, z), Vector3(x1, y0, z), Vector3(x1, y1, z), Vector3(x0, y1, z),
		Vector3(0.0, 0.0, dir_z), c_bot, c_bot.lerp(c_top, 0.30), c_top, mid)


static func _hrib(st: SurfaceTool, zc: float, x0: float, x1: float, base_col: Color, hi_col: Color,
		y_top: float = CEIL_Y, w_base: float = 0.085, w_top: float = 0.046, depth: float = 0.018) -> void:
	## Поперечное штампованное ребро потолка (идёт по X, выступает вниз).
	var yb := y_top
	var yt := y_top - depth
	var zb := zc - w_base * 0.5
	var zf := zc + w_base * 0.5
	var ztb := zc - w_top * 0.5
	var ztf := zc + w_top * 0.5
	var lo := base_col.lerp(hi_col, 0.55)
	var dk := base_col.darkened(0.18)
	_q1(st, Vector3(x0, yt, ztb), Vector3(x0, yt, ztf), Vector3(x1, yt, ztf), Vector3(x1, yt, ztb), Vector3(0.0, -1.0, 0.0), hi_col)
	_q1(st, Vector3(x0, yb, zb), Vector3(x0, yt, ztb), Vector3(x1, yt, ztb), Vector3(x1, yb, zb), Vector3(0.0, -0.5, -1.0), lo)
	_q1(st, Vector3(x0, yb, zf), Vector3(x0, yt, ztf), Vector3(x1, yt, ztf), Vector3(x1, yb, zf), Vector3(0.0, -0.5, 1.0), dk)
	_q1(st, Vector3(x0, yb, zb), Vector3(x0, yb, zf), Vector3(x0, yt, ztf), Vector3(x0, yt, ztb), Vector3(-1.0, 0.0, 0.0), dk)
	_q1(st, Vector3(x1, yb, zb), Vector3(x1, yb, zf), Vector3(x1, yt, ztf), Vector3(x1, yt, ztb), Vector3(1.0, 0.0, 0.0), dk)


static func _vrib_x(st: SurfaceTool, s: float, zc: float, y0: float, y1: float, base_col: Color, hi_col: Color,
		w_base: float = 0.085, w_top: float = 0.046, depth: float = 0.018) -> void:
	## Вертикальное штампованное ребро на боковине (x = s*W_IN), выступает внутрь салона.
	var xb := s * W_IN
	var xt := s * (W_IN - depth)
	var zb := zc - w_base * 0.5
	var zf := zc + w_base * 0.5
	var ztb := zc - w_top * 0.5
	var ztf := zc + w_top * 0.5
	var lo := base_col.lerp(hi_col, 0.5)
	var dk := base_col.darkened(0.16)
	_q1(st, Vector3(xt, y0, ztb), Vector3(xt, y0, ztf), Vector3(xt, y1, ztf), Vector3(xt, y1, ztb), Vector3(-s, 0.0, 0.0), hi_col)
	_q1(st, Vector3(xb, y0, zb), Vector3(xt, y0, ztb), Vector3(xt, y1, ztb), Vector3(xb, y1, zb), Vector3(-s * 0.5, 0.0, -1.0), lo)
	_q1(st, Vector3(xb, y0, zf), Vector3(xt, y0, ztf), Vector3(xt, y1, ztf), Vector3(xb, y1, zf), Vector3(-s * 0.5, 0.0, 1.0), dk)
	_q1(st, Vector3(xb, y0, zb), Vector3(xb, y0, zf), Vector3(xt, y0, ztf), Vector3(xt, y0, ztb), Vector3(0.0, -1.0, 0.0), dk)
	_q1(st, Vector3(xb, y1, zb), Vector3(xb, y1, zf), Vector3(xt, y1, ztf), Vector3(xt, y1, ztb), Vector3(0.0, 1.0, 0.0), lo)


static func _vrib_z(st: SurfaceTool, zc: float, dir_z: float, xc: float, y0: float, y1: float,
		base_col: Color, hi_col: Color, w_base: float = 0.085, w_top: float = 0.046, depth: float = 0.018) -> void:
	## Вертикальное ребро на поперечной панели (z = zc), выступает вдоль dir_z.
	var zb := zc
	var zt := zc + dir_z * depth
	var xb0 := xc - w_base * 0.5
	var xb1 := xc + w_base * 0.5
	var xt0 := xc - w_top * 0.5
	var xt1 := xc + w_top * 0.5
	var lo := base_col.lerp(hi_col, 0.5)
	var dk := base_col.darkened(0.16)
	_q1(st, Vector3(xt0, y0, zt), Vector3(xt1, y0, zt), Vector3(xt1, y1, zt), Vector3(xt0, y1, zt), Vector3(0.0, 0.0, dir_z), hi_col)
	_q1(st, Vector3(xb0, y0, zb), Vector3(xt0, y0, zt), Vector3(xt0, y1, zt), Vector3(xb0, y1, zb), Vector3(-1.0, 0.0, dir_z * 0.5), lo)
	_q1(st, Vector3(xb1, y0, zb), Vector3(xt1, y0, zt), Vector3(xt1, y1, zt), Vector3(xb1, y1, zb), Vector3(1.0, 0.0, dir_z * 0.5), dk)
	_q1(st, Vector3(xb0, y0, zb), Vector3(xb1, y0, zb), Vector3(xt1, y0, zt), Vector3(xt0, y0, zt), Vector3(0.0, -1.0, 0.0), dk)
	_q1(st, Vector3(xb0, y1, zb), Vector3(xb1, y1, zb), Vector3(xt1, y1, zt), Vector3(xt0, y1, zt), Vector3(0.0, 1.0, 0.0), lo)


# ================================================================ потолок
static func _build_ceiling(st: SurfaceTool) -> void:
	## Металлический потолок в цвет кузова с поперечными рёбрами жёсткости (как у
	## настоящей «буханки»): рёбра идут от борта к борту через каждые ~28 см.
	var z0 := -1.99
	var z1 := Z_REAR + 0.02
	var c_front := PAINT_CEIL.darkened(0.08)
	var c_rear := PAINT_CEIL.darkened(0.02)
	_quad(st, Vector3(-W_IN - 0.012, CEIL_Y, z0), Vector3(W_IN + 0.012, CEIL_Y, z0), Vector3(W_IN + 0.012, CEIL_Y, z1), Vector3(-W_IN - 0.012, CEIL_Y, z1),
		Vector3(0.0, -1.0, 0.0), c_front, c_front, c_rear, c_rear)
	for zc in [-1.58, -1.30, -1.02, -0.74, -0.46, -0.18, 0.10, 0.38]:
		_hrib(st, zc, -0.885, 0.885, PAINT_CEIL, PAINT_CEIL_L)
	for zc in [0.66, 0.96, 1.26, 1.56, 1.86]:
		_hrib(st, zc, -0.885, 0.885, CARGO.lerp(PAINT_CEIL, 0.55), CARGO_L.lerp(PAINT_CEIL_L, 0.5))


# ================================================================ боковины
static func _build_sides(st: SurfaceTool) -> void:
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		# --- кабина: стойка за передней дверью, окно 1 (за сиденьями), стык с перегородкой
		_wall_x(st, s, DOOR_Z1, WIN1_Z0, FLOOR_Y, CEIL_Y, PAINT_D, PAINT)
		_vrib_x(st, s, (DOOR_Z1 + WIN1_Z0) * 0.5, 0.80, 1.82, PAINT, PAINT_L, 0.075, 0.040)
		_wall_x(st, s, WIN1_Z0, WIN1_Z1, FLOOR_Y, WIN_Y0, PAINT_D, PAINT)
		for zc in [-0.20, 0.04, 0.28]:
			_vrib_x(st, s, zc, 0.80, WIN_Y0 - 0.03, PAINT, PAINT_L)
		_wall_x(st, s, WIN1_Z0, WIN1_Z1, WIN_Y1, CEIL_Y, PAINT, PAINT_L)
		_wall_x(st, s, WIN1_Z1, PART_F + 0.004, FLOOR_Y, CEIL_Y, PAINT_D, PAINT)
		# над дверным проёмом (неподвижная балка кузова)
		_wall_x(st, s, DOOR_Z0, DOOR_Z1, WIN_Y1, CEIL_Y, PAINT, PAINT_L)
		# --- грузовой отсек: окно 2, простенки с рёбрами
		_wall_x(st, s, PART_B - 0.004, Z_REAR, FLOOR_Y, WIN_Y0, CARGO_D, CARGO)
		_wall_x(st, s, PART_B - 0.004, Z_REAR, WIN_Y1, CEIL_Y, CARGO, CARGO_L)
		_wall_x(st, s, PART_B - 0.004, WIN2_Z0, WIN_Y0, WIN_Y1, CARGO_D.lerp(CARGO, 0.5), CARGO)
		_wall_x(st, s, WIN2_Z1, Z_REAR, WIN_Y0, WIN_Y1, CARGO_D.lerp(CARGO, 0.5), CARGO)
		_vrib_x(st, s, 0.585, 0.82, WIN_Y1 - 0.02, CARGO, CARGO_L)
		_vrib_x(st, s, 1.80, 1.44, WIN_Y1 - 0.02, CARGO, CARGO_L)
		_vrib_x(st, s, 1.945, 0.82, WIN_Y1 - 0.02, CARGO, CARGO_L)
		# --- внутренние резиновые рамки боковых окон (закрывают торец борта)
		for wr in [[WIN1_Z0, WIN1_Z1], [WIN2_Z0, WIN2_Z1]]:
			var za: float = wr[0]
			var zb: float = wr[1]
			# наружная грань рамки утоплена на 5 мм внутрь от обшивки борта (x=0.965),
			# чтобы не было мерцания (z-fighting) с ней
			var xc: float = s * 0.9255
			var zc2: float = (za + zb) * 0.5
			_box(st, Vector3(xc, WIN_Y1 + 0.0175, zc2), Vector3(0.069, 0.035, zb - za + 0.07), RUBBER)
			_box(st, Vector3(xc, WIN_Y0 - 0.0175, zc2), Vector3(0.069, 0.035, zb - za + 0.07), RUBBER)
			_box(st, Vector3(xc, (WIN_Y0 + WIN_Y1) * 0.5, za - 0.0175), Vector3(0.069, WIN_Y1 - WIN_Y0 - 0.07, 0.035), RUBBER)
			_box(st, Vector3(xc, (WIN_Y0 + WIN_Y1) * 0.5, zb + 0.0175), Vector3(0.069, WIN_Y1 - WIN_Y0 - 0.07, 0.035), RUBBER)
	# --- откосы дверного проёма (левая сторона): верх балки и задняя стойка
	_q1(st, Vector3(-0.966, WIN_Y1, DOOR_Z0), Vector3(-0.898, WIN_Y1, DOOR_Z0), Vector3(-0.898, WIN_Y1, DOOR_Z1), Vector3(-0.966, WIN_Y1, DOOR_Z1),
		Vector3(0.0, -1.0, 0.0), PAINT_D)
	_box(st, Vector3(-0.950, WIN_Y1 - 0.008, (DOOR_Z0 + DOOR_Z1) * 0.5), Vector3(0.024, 0.016, DOOR_Z1 - DOOR_Z0), RUBBER)
	_box(st, Vector3(-0.9325, 1.2825, DOOR_Z1 + 0.012), Vector3(0.065, 1.035, 0.024), PAINT_D)


# ================================================================ перегородка
static func _build_partition(st: SurfaceTool) -> void:
	## Перегородка между кабиной и грузовым отсеком: металл в цвет кузова с рёбрами
	## и раздвижным окном в резиновой рамке.
	var xa := -W_IN - 0.006
	var xb := W_IN + 0.006
	var fx0 := PW_X0 - 0.04
	var fx1 := PW_X1 + 0.04
	var fy0 := PW_Y0 - 0.04
	var fy1 := PW_Y1 + 0.04
	# грань к кабине (z = PART_F, лицом к -Z)
	_wall_z(st, PART_F, -1.0, xa, fx0, FLOOR_Y, CEIL_Y, PAINT_D, PAINT)
	_wall_z(st, PART_F, -1.0, fx1, xb, FLOOR_Y, CEIL_Y, PAINT_D, PAINT)
	_wall_z(st, PART_F, -1.0, fx0, fx1, FLOOR_Y, fy0, PAINT_D, PAINT)
	_wall_z(st, PART_F, -1.0, fx0, fx1, fy1, CEIL_Y, PAINT_D.lerp(PAINT, 0.6), PAINT)
	# грань к грузовому отсеку (z = PART_B, лицом к +Z)
	_wall_z(st, PART_B, 1.0, xa, fx0, FLOOR_Y, CEIL_Y, CARGO_D, CARGO)
	_wall_z(st, PART_B, 1.0, fx1, xb, FLOOR_Y, CEIL_Y, CARGO_D, CARGO)
	_wall_z(st, PART_B, 1.0, fx0, fx1, FLOOR_Y, fy0, CARGO_D, CARGO)
	_wall_z(st, PART_B, 1.0, fx0, fx1, fy1, CEIL_Y, CARGO_D.lerp(CARGO, 0.6), CARGO)
	# откосы проёма окна
	var px0 := PW_X0
	var px1 := PW_X1
	var py0 := PW_Y0
	var py1 := PW_Y1
	_q1(st, Vector3(px0, py1, PART_F), Vector3(px1, py1, PART_F), Vector3(px1, py1, PART_B), Vector3(px0, py1, PART_B), Vector3(0.0, -1.0, 0.0), PAINT_D)
	_q1(st, Vector3(px0, py0, PART_F), Vector3(px1, py0, PART_F), Vector3(px1, py0, PART_B), Vector3(px0, py0, PART_B), Vector3(0.0, 1.0, 0.0), PAINT_D)
	_q1(st, Vector3(px0, py0, PART_F), Vector3(px0, py1, PART_F), Vector3(px0, py1, PART_B), Vector3(px0, py0, PART_B), Vector3(1.0, 0.0, 0.0), PAINT_D)
	_q1(st, Vector3(px1, py0, PART_F), Vector3(px1, py1, PART_F), Vector3(px1, py1, PART_B), Vector3(px1, py0, PART_B), Vector3(-1.0, 0.0, 0.0), PAINT_D)
	# резиновая рамка окна перегородки (обжимает проём с двух сторон)
	var fz := (PART_F + PART_B) * 0.5
	var fd := PART_B - PART_F + 0.03
	_box(st, Vector3((px0 + px1) * 0.5, py1 + 0.02, fz), Vector3(px1 - px0 + 0.08, 0.04, fd), RUBBER)
	_box(st, Vector3((px0 + px1) * 0.5, py0 - 0.02, fz), Vector3(px1 - px0 + 0.08, 0.04, fd), RUBBER)
	_box(st, Vector3(px0 - 0.02, (py0 + py1) * 0.5, fz), Vector3(0.04, py1 - py0, fd), RUBBER)
	_box(st, Vector3(px1 + 0.02, (py0 + py1) * 0.5, fz), Vector3(0.04, py1 - py0, fd), RUBBER)
	# раздвижная створка: центральная стойка и ручка-защёлка
	var cx := 0.07
	_box(st, Vector3(cx, (py0 + py1) * 0.5, fz), Vector3(0.026, py1 - py0, 0.020), RUBBER_L)
	_box(st, Vector3(cx, 1.60, PART_F - 0.014), Vector3(0.030, 0.055, 0.016), METAL_L)
	# рёбра жёсткости (штамповка) с обеих сторон, ниже окна
	for xc in [-0.74, -0.50, -0.26, -0.02, 0.22, 0.46, 0.70]:
		_vrib_z(st, PART_F, -1.0, xc, 0.86, py0 - 0.06, PAINT, PAINT_L)
		_vrib_z(st, PART_B, 1.0, xc, 0.86, py0 - 0.06, CARGO, CARGO_L)
	# резиновые накладки по низу перегородки
	_box(st, Vector3(0.0, 0.80, PART_F - 0.008), Vector3(1.78, 0.055, 0.016), RUBBER_L)
	_box(st, Vector3(0.0, 0.80, PART_B + 0.008), Vector3(1.78, 0.055, 0.016), RUBBER_L)
	# крючок для одежды на стороне кабины
	_box(st, Vector3(-0.70, 1.745, PART_F - 0.010), Vector3(0.045, 0.045, 0.020), RUBBER_L)
	_box(st, Vector3(-0.70, 1.722, PART_F - 0.032), Vector3(0.024, 0.052, 0.026), METAL_L, Basis(Vector3(1.0, 0.0, 0.0), -0.35))


# ================================================================ грузовой отсек
static func _build_cargo(st: SurfaceTool) -> void:
	# --- кожухи задних колёс (арки) в грузовом отсеке
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var x_in := s * 0.60
		var x_top := s * 0.72
		var x_out := s * W_IN
		var za := 0.86
		var zb := 1.78
		var y_ch := 0.94
		var y_top := 1.00
		var c_lo := CARGO_D.lerp(CARGO, 0.25)
		var c_hi := CARGO.lerp(CARGO_L, 0.45)
		_q1(st, Vector3(x_in, FLOOR_Y, za), Vector3(x_in, FLOOR_Y, zb), Vector3(x_in, y_ch, zb), Vector3(x_in, y_ch, za), Vector3(-s, 0.0, 0.0), c_hi)
		_q1(st, Vector3(x_in, y_ch, za), Vector3(x_in, y_ch, zb), Vector3(x_top, y_top, zb), Vector3(x_top, y_top, za), Vector3(-s * 0.7, 1.0, 0.0), c_hi.lerp(CARGO_L, 0.5))
		_q1(st, Vector3(x_top, y_top, za), Vector3(x_top, y_top, zb), Vector3(x_out, y_top, zb), Vector3(x_out, y_top, za), Vector3(0.0, 1.0, 0.0), c_hi)
		for ze in [[za, -1.0], [zb, 1.0]]:
			var zf: float = ze[0]
			var dz: float = ze[1]
			var pA := Vector3(x_in, FLOOR_Y, zf)
			var pB := Vector3(x_out, FLOOR_Y, zf)
			var pC := Vector3(x_out, y_top, zf)
			var pD := Vector3(x_top, y_top, zf)
			var pE := Vector3(x_in, y_ch, zf)
			_quad(st, pA, pB, pC, pD, Vector3(0.0, 0.0, dz), c_lo, c_lo, c_hi, c_hi)
			_tri(st, pA, pD, pE, Vector3(0.0, 0.0, dz), c_hi.lerp(c_lo, 0.35))
	# --- лавки вдоль бортов над арками (дерматиновые подушки и спинки)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var z0 := 0.66
		var z1 := 1.88
		var zc := (z0 + z1) * 0.5
		var blen := z1 - z0
		# опоры и основание
		for zl in [0.74, 1.80]:
			_box(st, Vector3(s * 0.755, 0.875, zl), Vector3(0.26, 0.225, 0.07), PAINT_DD)
		_box(st, Vector3(s * 0.755, 1.005, zc), Vector3(0.30, 0.055, blen), PAINT_DD)
		# подушка сиденья
		_boxg(st, Vector3(s * 0.745, 1.075, zc), Vector3(0.29, 0.085, blen), VINYL_D, VINYL_L)
		_box(st, Vector3(s * 0.604, 1.115, zc), Vector3(0.016, 0.016, blen), VINYL_L)
		# спинка у борта
		_boxg(st, Vector3(s * 0.874, 1.265, zc), Vector3(0.048, 0.30, blen), VINYL_D, VINYL)
		_box(st, Vector3(s * 0.872, 1.424, zc), Vector3(0.056, 0.018, blen), VINYL_L)
		# поперечные швы (деление на места)
		for zs in [1.07, 1.48]:
			_box(st, Vector3(s * 0.745, 1.119, zs), Vector3(0.275, 0.006, 0.012), VINYL_D)
			_box(st, Vector3(s * 0.849, 1.265, zs), Vector3(0.006, 0.285, 0.012), VINYL_D)
	# --- внутренние панели задних дверей (z = Z_REAR, лицом в грузовой отсек)
	var xd := 0.012
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var xa := s * xd
		var xb := s * W_IN
		var xl := minf(xa, xb)
		var xr := maxf(xa, xb)
		var wx0 := s * RW_X0
		var wx1 := s * RW_X1
		var wl := minf(wx0, wx1)
		var wr := maxf(wx0, wx1)
		var c_lo := CARGO_D
		var c_hi := CARGO
		_wall_z(st, Z_REAR, -1.0, xl, xr, FLOOR_Y, RW_Y0, c_lo, c_hi)
		_wall_z(st, Z_REAR, -1.0, xl, xr, RW_Y1, CEIL_Y, c_lo.lerp(c_hi, 0.5), c_hi)
		_wall_z(st, Z_REAR, -1.0, xl, wl, RW_Y0, RW_Y1, c_lo.lerp(c_hi, 0.4), c_hi)
		_wall_z(st, Z_REAR, -1.0, wr, xr, RW_Y0, RW_Y1, c_lo.lerp(c_hi, 0.4), c_hi)
		# резиновая рамка-туннель окна задней двери: на всю толщину двери и до стекла
		# (z=2.1635, обшивка z=2.158, стекло z=2.163), снаружи — в пределах наружной
		# резиновой рамки (перекрывает проём на 2,6 см), а внутрь проёма рамка заходит
		# на 2 мм: так она перекрывает и внутренние грани наружной рамки (z 2.159..2.1635),
		# и не мерцает с ними; боковые бруски во всю высоту — без угловых щелей.
		var ft := 0.025
		var lip := 0.002
		var fz := 2.0855
		var fd := 0.156
		_box(st, Vector3((wl + wr) * 0.5, RW_Y1 - lip + ft * 0.5, fz), Vector3(wr - wl + ft * 2.0, ft, fd), RUBBER)
		_box(st, Vector3((wl + wr) * 0.5, RW_Y0 + lip - ft * 0.5, fz), Vector3(wr - wl + ft * 2.0, ft, fd), RUBBER)
		_box(st, Vector3(wl + lip - ft * 0.5, (RW_Y0 + RW_Y1) * 0.5, fz), Vector3(ft, RW_Y1 - RW_Y0 + lip * 2.0, fd), RUBBER)
		_box(st, Vector3(wr - lip + ft * 0.5, (RW_Y0 + RW_Y1) * 0.5, fz), Vector3(ft, RW_Y1 - RW_Y0 + lip * 2.0, fd), RUBBER)
		# рёбра на полотнах под окнами
		for xc in [s * 0.30, s * 0.52, s * 0.76]:
			_vrib_z(st, Z_REAR, -1.0, xc, 0.86, RW_Y0 - 0.06, CARGO, CARGO_L)
		# ручка и замок задней двери изнутри
		_box(st, Vector3(s * 0.105, 1.095, Z_REAR - 0.008), Vector3(0.14, 0.075, 0.016), CARGO_D)
		_box(st, Vector3(s * 0.105, 1.100, Z_REAR - 0.022), Vector3(0.095, 0.028, 0.022), METAL_L)
		_box(st, Vector3(s * 0.105, 1.040, Z_REAR - 0.016), Vector3(0.032, 0.032, 0.020), METAL)
	# щель между створками задних дверей
	_box(st, Vector3(0.0, 1.30, Z_REAR - 0.006), Vector3(0.016, 1.07, 0.014), PAINT_DD)


# ================================================================ передок кабины
static func _build_front(st: SurfaceTool) -> void:
	## Передние стойки (внутренняя облицовка углов), верхняя балка, уплотнители
	## лобового и солнцезащитные козырьки.
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		_build_apillar(st, s)
		_box(st, Vector3(s * 0.83, 1.48, -1.972), Vector3(0.030, 0.74, 0.030), RUBBER)        # боковой уплотнитель лобового
	_box(st, Vector3(0.0, 1.8735, -1.93), Vector3(1.72, 0.053, 0.11), PAINT)                 # надлобовая балка (внутри кузова)
	_box(st, Vector3(0.0, 1.838, -1.966), Vector3(1.70, 0.036, 0.05), RUBBER)                # верхний уплотнитель лобового
	# солнцезащитные козырьки (подняты к потолку)
	var visor_col := VISOR
	var visor_d := VISOR_D
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		_box(st, Vector3(s * 0.40, 1.836, -1.862), Vector3(0.36, 0.014, 0.014), METAL_L)
		_box(st, Vector3(s * 0.40, 1.832, -1.884), Vector3(0.030, 0.030, 0.030), METAL)
		_boxg(st, Vector3(s * 0.395, 1.826, -1.812), Vector3(0.34, 0.018, 0.115), visor_d, visor_col)


static func _build_apillar(st: SurfaceTool, s: float) -> void:
	## Внутренняя облицовка переднего угла кабины. Наружная грань повторяет скругление
	## кузова (x 0.912 при z=-1.985 → 0.962 при z=-1.93) и не выходит за обшивку,
	## поэтому снаружи не видна; внутренняя грань x=0.855, торец проёма z=-1.86.
	var x_in := s * 0.855
	var x_fr := s * 0.912
	var x_out := s * 0.962
	var y0 := FLOOR_Y
	var y1 := CEIL_Y
	var z_fr := -1.985
	var z_mid := -1.93
	var z_bk := DOOR_Z0
	var c_lo := PAINT_D
	var c_hi := PAINT
	var c_mid := c_lo.lerp(c_hi, 0.5)
	# внутренняя грань (лицом в салон)
	_quad(st, Vector3(x_in, y0, z_fr), Vector3(x_in, y0, z_bk), Vector3(x_in, y1, z_bk), Vector3(x_in, y1, z_fr),
		Vector3(-s, 0.0, 0.0), c_lo, c_lo.lerp(c_hi, 0.4), c_hi, c_lo.lerp(c_hi, 0.7))
	# наружная грань (повторяет скругление кузова, скрыта обшивкой)
	_q1(st, Vector3(x_fr, y0, z_fr), Vector3(x_out, y0, z_mid), Vector3(x_out, y1, z_mid), Vector3(x_fr, y1, z_fr), Vector3(s, 0.0, 0.0), c_mid)
	_q1(st, Vector3(x_out, y0, z_mid), Vector3(x_out, y0, z_bk), Vector3(x_out, y1, z_bk), Vector3(x_out, y1, z_mid), Vector3(s, 0.0, 0.0), c_mid)
	# торец проёма двери (z = -1.86, лицом в проём) и передняя грань у лобового
	_q1(st, Vector3(x_in, y0, z_bk), Vector3(x_out, y0, z_bk), Vector3(x_out, y1, z_bk), Vector3(x_in, y1, z_bk), Vector3(0.0, 0.0, 1.0), c_hi)
	_q1(st, Vector3(x_in, y0, z_fr), Vector3(x_fr, y0, z_fr), Vector3(x_fr, y1, z_fr), Vector3(x_in, y1, z_fr), Vector3(0.0, 0.0, -1.0), c_lo.lerp(c_hi, 0.4))
	# верх и низ (двумя квадами по излому наружной грани)
	for ye in [[y1, 1.0], [y0, -1.0]]:
		var yv: float = ye[0]
		var ny: float = ye[1]
		_q1(st, Vector3(x_in, yv, z_fr), Vector3(x_in, yv, z_bk), Vector3(x_fr, yv, z_bk), Vector3(x_fr, yv, z_fr), Vector3(0.0, ny, 0.0), c_lo.lerp(c_hi, 0.6))
		_q1(st, Vector3(x_fr, yv, z_fr), Vector3(x_fr, yv, z_bk), Vector3(x_out, yv, z_bk), Vector3(x_out, yv, z_mid), Vector3(0.0, ny, 0.0), c_lo.lerp(c_hi, 0.6))


# ================================================================ пороги и коврики
static func _build_cab_extras(st: SurfaceTool) -> void:
	# --- металлические пороги-накладки в дверных проёмах (с рёбрами)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var xc := s * 0.905
		_box(st, Vector3(xc, 0.771, -1.20), Vector3(0.104, 0.012, 1.28), SILL)
		for k in 5:
			_box(st, Vector3(xc + (float(k) - 2.0) * 0.018, 0.779, -1.20), Vector3(0.008, 0.005, 1.25), SILL_RIB)
	# --- резиновые коврики с рёбрами в ногах водителя и пассажира
	for cx in [-0.47, 0.47]:
		_box(st, Vector3(cx, 0.773, -1.22), Vector3(0.62, 0.012, 0.42), MAT)
		for k in 7:
			_box(st, Vector3(cx, 0.781, -1.40 + float(k) * 0.06), Vector3(0.56, 0.006, 0.022), MAT_RIB)


# ================================================================ обивка передней двери
static func _build_door_trim(st: SurfaceTool, s: float) -> void:
	## Обивка передней двери (s=-1 — водительская, едет с полотном; s=+1 —
	## пассажирская): карта из дерматина, подлокотник, карман, ручка открывания,
	## стеклоподъёмник, откосы окна и форточка.
	var z0 := DOOR_Z0
	var z1 := DOOR_Z1
	var zc := (z0 + z1) * 0.5
	# карта двери (тёмный дерматин)
	_boxg(st, Vector3(s * 0.9015, 1.0075, zc), Vector3(0.033, 0.465, z1 - z0), VINYL_D, VINYL)
	# верхний валик под окном
	_box(st, Vector3(s * 0.892, 1.228, zc), Vector3(0.052, 0.036, z1 - z0), VINYL_D)
	# выштампованная вставка в верхней передней части карты с рёбрами-строчками
	_box(st, Vector3(s * 0.880, 1.135, -1.44), Vector3(0.012, 0.135, 0.50), VINYL_L.lerp(VINYL, 0.45))
	for k in 3:
		_box(st, Vector3(s * 0.873, 1.10 + float(k) * 0.035, -1.44), Vector3(0.006, 0.008, 0.46), VINYL_D)
	# подлокотник (мягкий валик) на кронштейнах
	_boxg(st, Vector3(s * 0.845, 1.085, -1.14), Vector3(0.090, 0.052, 0.50), VINYL_D, VINYL_L)
	_box(st, Vector3(s * 0.843, 1.114, -1.14), Vector3(0.084, 0.008, 0.46), VINYL_L)
	for bz in [-1.34, -0.94]:
		_box(st, Vector3(s * 0.874, 1.058, bz), Vector3(0.022, 0.05, 0.04), VINYL_D)
	# карман в нижней передней части двери
	_boxg(st, Vector3(s * 0.862, 0.875, -1.36), Vector3(0.046, 0.135, 0.52), VINYL_D, VINYL)
	_box(st, Vector3(s * 0.854, 0.942, -1.36), Vector3(0.056, 0.018, 0.52), VINYL_L)
	_box(st, Vector3(s * 0.838, 0.885, -1.36), Vector3(0.006, 0.07, 0.44), VINYL_D)
	# внутренняя ручка открывания двери (у задней кромки) в чёрной накладке
	_box(st, Vector3(s * 0.878, 1.165, -0.76), Vector3(0.016, 0.062, 0.15), VINYL_D)
	_box(st, Vector3(s * 0.866, 1.168, -0.765), Vector3(0.016, 0.022, 0.11), METAL_L)
	_box(st, Vector3(s * 0.858, 1.168, -0.715), Vector3(0.012, 0.026, 0.022), METAL_L)
	_box(st, Vector3(s * 0.870, 1.145, -0.765), Vector3(0.010, 0.012, 0.10), RUBBER)
	# стеклоподъёмник: розетка, рычаг и рукоятка
	var xk := s * 0.872
	MeshKit.st_cylinder(st, Vector3(xk + s * 0.006, 1.055, -0.66), Vector3(xk - s * 0.012, 1.055, -0.66), 0.028, 0.023, 8, VINYL_D, RUBBER_L)
	_box(st, Vector3(xk - s * 0.020, 1.041, -0.625), Vector3(0.014, 0.022, 0.115), METAL_L, Basis(Vector3(1.0, 0.0, 0.0), 0.35))
	MeshKit.st_cylinder(st, Vector3(xk - s * 0.012, 1.021, -0.572), Vector3(xk - s * 0.038, 1.021, -0.572), 0.023, 0.019, 8, RUBBER, RUBBER_L)
	# кнопка блокировки замка на подоконнике
	_box(st, Vector3(s * 0.885, 1.272, -0.612), Vector3(0.016, 0.028, 0.016), RUBBER)
	_box(st, Vector3(s * 0.885, 1.290, -0.612), Vector3(0.020, 0.010, 0.020), METAL_L)
	# --- откосы окна двери (внутренняя облицовка рамки двери)
	var xw := s * 0.909
	_box(st, Vector3(xw, 1.262, zc), Vector3(0.098, 0.046, z1 - z0), PAINT)              # подоконник (наружная грань 0.958, утоплена от обшивки)
	_box(st, Vector3(xw, 1.5425, -1.69), Vector3(0.098, 0.515, 0.34), PAINT)            # передняя стойка окна
	_box(st, Vector3(xw, 1.5425, -0.56), Vector3(0.098, 0.515, 0.04), PAINT)            # задняя стойка окна
	_box(st, Vector3(s * 0.878, 1.292, -1.05), Vector3(0.022, 0.014, 0.94), RUBBER)      # уплотнитель стекла
	# форточка: вертикальная перемычка с основанием и защёлкой
	_box(st, Vector3(s * 0.888, 1.54, -1.385), Vector3(0.028, 0.505, 0.028), RUBBER)
	_box(st, Vector3(s * 0.884, 1.308, -1.385), Vector3(0.036, 0.036, 0.06), RUBBER)
	_box(st, Vector3(s * 0.878, 1.425, -1.362), Vector3(0.022, 0.016, 0.05), METAL_L)
