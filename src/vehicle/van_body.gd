class_name VanBody
extends RefCounted
## Процедурный кузов УАЗ-452 «буханка» в духе PS1 — переработан по изученной
## референсной модели uaz-452-bukhanka: округлый капот и кабина, скруглённая
## крыша с водостоками, арочные вырезы под колёса, серые двухцветные двери,
## багажник-решётка на крыше, круглые фары с хромированными ободками, решётка
## радиатора с эмблемой, бамперы, задние распашные двери с окнами и лесенкой,
## зеркала на кронштейнах, номерные знаки. Внешние поверхности собираются в один
## vertex-lit меш (SurfaceTool), стёкла/фонари/номера — отдельными материалами.

const W := 0.965
const BOT := 0.46
const ROOF_E := 1.90
const AXLE_Y := 0.36
const FRONT_Z := -1.28
const REAR_Z := 1.32
const ARCH_R := 0.47
const NOSE_Z := -2.30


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


static func _quad1(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out_dir: Vector3, col: Color) -> void:
	_quad(st, a, b, c, d, out_dir, col, col, col, col)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out_dir: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	var out_n := out_dir.normalized()
	if n.dot(out_n) > 0.0:
		MeshKit.st_vertex(st, a, out_n, ca, Vector2(0.0, 1.0))
		MeshKit.st_vertex(st, c, out_n, cc, Vector2(1.0, 1.0))
		MeshKit.st_vertex(st, b, out_n, cb, Vector2(0.5, 0.0))
	else:
		MeshKit.st_vertex(st, a, out_n, ca, Vector2(0.0, 1.0))
		MeshKit.st_vertex(st, b, out_n, cb, Vector2(0.5, 0.0))
		MeshKit.st_vertex(st, c, out_n, cc, Vector2(1.0, 1.0))


static func _box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color, basis: Basis = Basis.IDENTITY) -> void:
	MeshKit.st_box(st, center, size, col, basis)


static func _side_quad(st: SurfaceTool, x: float, s: float, z0: float, z1: float, y0: float, y1: float,
		c_bot: Color, c_top: Color) -> void:
	var a := Vector3(x, y0, z0)
	var b := Vector3(x, y0, z1)
	var c := Vector3(x, y1, z1)
	var d := Vector3(x, y1, z0)
	var mid := c_bot.lerp(c_top, 0.45)
	_quad(st, a, b, c, d, Vector3(s, 0.0, 0.0), c_bot, c_bot.lerp(c_top, 0.30), c_top, mid)


static func _lathe(st: SurfaceTool, rings: Array, sides: int, axial_bias: float = 1.0) -> void:
	## Тело вращения вокруг оси X: rings = [[x, r, Color], ...].
	for k in range(rings.size() - 1):
		var r0a: Array = rings[k]
		var r1a: Array = rings[k + 1]
		var x0: float = r0a[0]
		var rad0: float = r0a[1]
		var c0: Color = r0a[2]
		var x1: float = r1a[0]
		var rad1: float = r1a[1]
		var c1: Color = r1a[2]
		var xm := (x0 + x1) * 0.5
		var ax := clampf(xm / 0.07, -1.0, 1.0) * axial_bias
		for i in sides:
			var t0 := TAU * float(i) / float(sides)
			var t1 := TAU * float(i + 1) / float(sides)
			var tm := (t0 + t1) * 0.5
			var outd := Vector3(ax, cos(tm), sin(tm))
			var p00 := Vector3(x0, rad0 * cos(t0), rad0 * sin(t0))
			var p01 := Vector3(x0, rad0 * cos(t1), rad0 * sin(t1))
			var p10 := Vector3(x1, rad1 * cos(t0), rad1 * sin(t0))
			var p11 := Vector3(x1, rad1 * cos(t1), rad1 * sin(t1))
			if rad0 < 0.0005:
				_tri(st, p00, p10, p11, outd, c0, c1, c1)
			elif rad1 < 0.0005:
				_tri(st, p00, p01, p10, outd, c0, c0, c1)
			else:
				_quad(st, p00, p01, p11, p10, outd, c0, c0, c1, c1)


static func _win_frame_side(st: SurfaceTool, x: float, zc: float, w: float, y0: float, y1: float, col: Color) -> void:
	## Резиновая рамка бокового окна (слегка выступает из борта).
	_box(st, Vector3(x, y1 + 0.013, zc), Vector3(0.016, 0.026, w + 0.052), col)
	_box(st, Vector3(x, y0 - 0.013, zc), Vector3(0.016, 0.026, w + 0.052), col)
	_box(st, Vector3(x, (y0 + y1) * 0.5, zc - w * 0.5 - 0.013), Vector3(0.016, y1 - y0, 0.026), col)
	_box(st, Vector3(x, (y0 + y1) * 0.5, zc + w * 0.5 + 0.013), Vector3(0.016, y1 - y0, 0.026), col)


static func _win_frame_back(st: SurfaceTool, xc: float, z: float, w: float, y0: float, y1: float, col: Color) -> void:
	## Резиновая рамка окна задней двери (плоскость XY, лицом +Z).
	_box(st, Vector3(xc, y1 + 0.013, z), Vector3(w + 0.052, 0.026, 0.014), col)
	_box(st, Vector3(xc, y0 - 0.013, z), Vector3(w + 0.052, 0.026, 0.014), col)
	_box(st, Vector3(xc - w * 0.5 - 0.013, (y0 + y1) * 0.5, z), Vector3(0.026, y1 - y0, 0.014), col)
	_box(st, Vector3(xc + w * 0.5 + 0.013, (y0 + y1) * 0.5, z), Vector3(0.026, y1 - y0, 0.014), col)


static func _front_corner(s: float, y: float) -> Array:
	## Угловая обёртка передка (от выступающего носа к борту): 5 точек (x, z) на высоте y.
	## Ниже капота (y<=1.0) — округлый «нос»; выше 1.13 — передок кабины у лобового.
	var k := clampf((y - 1.0) / 0.13, 0.0, 1.0)
	var lo := [
		Vector2(s * 0.78, NOSE_Z), Vector2(s * 0.872, NOSE_Z + 0.042), Vector2(s * 0.930, NOSE_Z + 0.152),
		Vector2(s * 0.957, NOSE_Z + 0.280), Vector2(s * W, -1.93),
	]
	var hi := [
		Vector2(s * 0.86, -2.004), Vector2(s * 0.925, -1.988), Vector2(s * 0.955, -1.967),
		Vector2(s * 0.962, -1.948), Vector2(s * W, -1.93),
	]
	var out := []
	for i in 5:
		out.append((lo[i] as Vector2).lerp(hi[i] as Vector2, k))
	return out


# ================================================================ кузов
static func build(root: Node3D, lens_mat: ShaderMaterial) -> Dictionary:
	var paint := Color(0.40, 0.465, 0.185)
	var paint_l := Color(0.47, 0.535, 0.225)
	var paint_d := Color(0.31, 0.36, 0.145)
	var paint_dd := Color(0.21, 0.245, 0.10)
	var rubber := Color(0.052, 0.052, 0.057)
	var metal := Color(0.105, 0.11, 0.115)
	var metal_l := Color(0.21, 0.22, 0.22)
	var rust := Color(0.24, 0.15, 0.085)
	var chrome := Color(0.52, 0.53, 0.50)
	var dark := Color(0.025, 0.026, 0.03)
	var rk_col := Color(0.10, 0.095, 0.085)

	var st := MeshKit.new_st()
	var std := MeshKit.new_st()   # полотно водительской двери (левый борт)
	var door_z0 := -1.86
	var door_z1 := -0.54

	# --- водительская дверь: отдельное полотно на петле у передней кромки (открывается)
	var door_pivot := Node3D.new()
	door_pivot.name = "DriverDoor"
	door_pivot.position = Vector3(-W, 0.0, door_z0)
	root.add_child(door_pivot)
	var door_holder := Node3D.new()
	door_holder.name = "DriverDoorHolder"
	door_holder.position = -door_pivot.position
	door_pivot.add_child(door_holder)

	# ============================================================ БОКОВИНЫ
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var xf := s * W
		var is_door_side := s < 0.0

		# --- нижний пояс (BOT..0.86): двери серые, арки вырезаны по окружности колёс
		# зона: [z0, z1, центр арки или -999, арочная ли, серая ли, в полотно двери ли]
		var lower_zones := [
			[-1.93, FRONT_Z - ARCH_R, -999.0, false, false, false],
			[FRONT_Z - ARCH_R, FRONT_Z + ARCH_R, FRONT_Z, true, true, false],
			[FRONT_Z + ARCH_R, door_z1, -999.0, false, true, false],
			[door_z1, REAR_Z - ARCH_R, -999.0, false, false, false],
			[REAR_Z - ARCH_R, REAR_Z + ARCH_R, REAR_Z, true, false, false],
			[REAR_Z + ARCH_R, 1.93, -999.0, false, false, false],
		]
		if is_door_side:
			# слева — проём водительской двери: нижние полосы двери уходят в полотно,
			# арка переднего колеса остаётся на кузове
			lower_zones = [
				[-1.93, door_z0, -999.0, false, false, false],
				[door_z0, FRONT_Z - ARCH_R, -999.0, false, false, true],
				[FRONT_Z - ARCH_R, FRONT_Z + ARCH_R, FRONT_Z, true, true, false],
				[FRONT_Z + ARCH_R, door_z1, -999.0, false, true, true],
				[door_z1, REAR_Z - ARCH_R, -999.0, false, false, false],
				[REAR_Z - ARCH_R, REAR_Z + ARCH_R, REAR_Z, true, false, false],
				[REAR_Z + ARCH_R, 1.93, -999.0, false, false, false],
			]
		for zn in lower_zones:
			var za: float = zn[0]
			var zb: float = zn[1]
			var wz: float = zn[2]
			var is_arch: bool = zn[3]
			var to_door: bool = zn[5]
			var zt: SurfaceTool = std if to_door else st
			# все двери — в цвет кузова (как и остальные панели)
			var base_c := paint
			var bot_c := paint_d.lerp(rust, 0.34)
			var nseg := 8 if is_arch else 1
			for k in nseg:
				var q0 := lerpf(za, zb, float(k) / float(nseg))
				var q1 := lerpf(za, zb, float(k + 1) / float(nseg))
				var y0a := BOT
				var y0b := BOT
				if is_arch:
					y0a = maxf(BOT, AXLE_Y + sqrt(maxf(0.0, ARCH_R * ARCH_R - (q0 - wz) * (q0 - wz))))
					y0b = maxf(BOT, AXLE_Y + sqrt(maxf(0.0, ARCH_R * ARCH_R - (q1 - wz) * (q1 - wz))))
				if y0a > 0.852 and y0b > 0.852:
					continue
				var lip_t := clampf((minf(y0a, y0b) - BOT) / 0.37, 0.0, 1.0)
				var c_lo := bot_c.lerp(base_c, lip_t * 0.75)
				_quad(zt, Vector3(xf, y0a, q0), Vector3(xf, y0b, q1), Vector3(xf, 0.86, q1), Vector3(xf, 0.86, q0),
					Vector3(s, 0.0, 0.0), c_lo, c_lo, base_c, base_c)
		# --- пояс 0.86..1.24 (полоса двери уходит в полотно на левой стороне)
		_side_quad(st, xf, s, -1.93, door_z0, 0.86, 1.24, paint_d, paint)
		_side_quad(std if is_door_side else st, xf, s, door_z0, door_z1, 0.86, 1.24, paint, paint.lerp(paint_l, 0.35))
		_side_quad(st, xf, s, door_z1, 1.93, 0.86, 1.24, paint, paint.lerp(paint_l, 0.35))
		# --- окна: полоса под окнами 1.24..1.275, над окнами 1.80..1.90
		_side_quad(st, xf, s, -1.93, door_z0, 1.24, 1.275, paint, paint)
		_side_quad(std if is_door_side else st, xf, s, door_z0, door_z1, 1.24, 1.275, paint, paint)
		_side_quad(st, xf, s, door_z1, 1.93, 1.24, 1.275, paint, paint)
		_side_quad(st, xf, s, -1.93, door_z0, 1.80, 1.90, paint, paint_l)
		_side_quad(st, xf, s, door_z0, door_z1, 1.80, 1.90, paint, paint_l)   # наддверная балка (неподвижна)
		_side_quad(st, xf, s, door_z1, 1.93, 1.80, 1.90, paint, paint_l)
		# --- простенки-стойки между окнами (1.275..1.80)
		_side_quad(st, xf, s, -1.93, door_z0, 1.275, 1.80, paint, paint)
		var pil_st: SurfaceTool = std if is_door_side else st
		_side_quad(pil_st, xf, s, door_z0, -1.52, 1.275, 1.80, paint, paint)
		_side_quad(pil_st, xf, s, -0.58, door_z1, 1.275, 1.80, paint, paint)
		_side_quad(st, xf, s, door_z1, -0.35, 1.275, 1.80, paint, paint)
		_side_quad(st, xf, s, 0.43, 0.82, 1.275, 1.80, paint, paint)
		_side_quad(st, xf, s, 1.68, 1.93, 1.275, 1.80, paint, paint)

		# --- колёсные арки: накладка-«бровь» и тёмная ниша (остаются на кузове)
		for wz in [FRONT_Z, REAR_Z]:
			var a_lo := asin((BOT - AXLE_Y) / ARCH_R)
			var a_hi := PI - a_lo
			var segs := 9
			for i in segs:
				var a0 := lerpf(a_lo, a_hi, float(i) / float(segs))
				var a1 := lerpf(a_lo, a_hi, float(i + 1) / float(segs))
				var am := (a0 + a1) * 0.5
				var r_in := ARCH_R
				var r_out := ARCH_R + 0.055
				var p0i := Vector3(xf, AXLE_Y + r_in * sin(a0), wz + r_in * cos(a0))
				var p1i := Vector3(xf, AXLE_Y + r_in * sin(a1), wz + r_in * cos(a1))
				var p0o := Vector3(s * (W + 0.020), AXLE_Y + r_out * sin(a0) * 0.97 + 0.02, wz + r_out * cos(a0))
				var p1o := Vector3(s * (W + 0.020), AXLE_Y + r_out * sin(a1) * 0.97 + 0.02, wz + r_out * cos(a1))
				var cb := paint_d.lerp(rust, 0.35 * (1.0 - sin(am)) + 0.1)
				var ct := paint.lerp(rust, 0.25 * (1.0 - sin(am)))
				_quad(st, p0i, p1i, p1o, p0o, Vector3(s * 0.55, 0.45 + 0.3 * sin(am), 0.0), ct, ct, cb.lerp(ct, 0.4), cb.lerp(ct, 0.4))
				# внутренняя ниша (тёмная)
				var x_in := s * (W - 0.27)
				var q0i := Vector3(x_in, AXLE_Y + r_in * sin(a0), wz + r_in * cos(a0))
				var q1i := Vector3(x_in, AXLE_Y + r_in * sin(a1), wz + r_in * cos(a1))
				var c_in := Color(0.022, 0.022, 0.026)
				_quad(st, p0i, p1i, q1i, q0i, Vector3(0.0, -sin(am), -cos(am)), c_in, c_in, c_in, c_in)

		# --- окна: передняя дверь (прозрачное, как изнутри, так и снаружи; на двери — едет с ней)
		var rot_y := -PI * 0.5 if s < 0.0 else PI * 0.5
		var glass_ext := MatLib.glass(Color(0.30, 0.38, 0.48, 0.07), 0.30)
		var glass_in := MatLib.glass(Color(0.28, 0.36, 0.48, 0.10), 0.35)
		var glass_parent: Node3D = door_holder if is_door_side else root
		MeshKit.quad(glass_parent, Vector2(0.96, 0.56), Vector3(s * 0.902, 1.53, -1.03), glass_in, Vector3(0, rot_y, 0))
		MeshKit.quad(glass_parent, Vector2(0.94, 0.53), Vector3(s * 0.952, 1.5375, -1.05), glass_ext, Vector3(0, rot_y, 0))
		_win_frame_side(std if is_door_side else st, s * (W + 0.004), -1.05, 0.94, 1.27, 1.805, rubber)

		# --- боковые окна за передними дверями: прозрачные ночные стёкла в резиновых
		# рамках (за окном 1 — кабина, за окном 2 — грузовой отсек; внутренний кузов
		# построен в van_interior.gd)
		var glass_side := MatLib.glass(Color(0.25, 0.33, 0.45, 0.15), 0.32)
		MeshKit.quad(root, Vector2(0.78, 0.51), Vector3(s * (W - 0.008), 1.5375, 0.04), glass_side, Vector3(0, rot_y, 0))
		_win_frame_side(st, s * (W + 0.004), 0.04, 0.78, 1.2825, 1.7925, rubber)
		MeshKit.quad(root, Vector2(0.86, 0.51), Vector3(s * (W - 0.008), 1.5375, 1.25), glass_side, Vector3(0, rot_y, 0))
		_win_frame_side(st, s * (W + 0.004), 1.25, 0.86, 1.2825, 1.7925, rubber)

		# --- молдинг, швы дверей, ручки, порог
		if is_door_side:
			_box(st, Vector3(s * (W + 0.004), 1.238, (-1.93 + door_z0) * 0.5), Vector3(0.012, 0.024, door_z0 + 1.93), paint_d)
			_box(std, Vector3(s * (W + 0.004), 1.238, (door_z0 + door_z1) * 0.5), Vector3(0.012, 0.024, door_z1 - door_z0), paint_d)
			_box(st, Vector3(s * (W + 0.004), 1.238, (door_z1 + 1.93) * 0.5), Vector3(0.012, 0.024, 1.93 - door_z1), paint_d)
		else:
			_box(st, Vector3(s * (W + 0.004), 1.238, 0.0), Vector3(0.012, 0.024, 3.86), paint_d)
		# порог-молдинг только между арками и на коротких хвостах (не пересекает колёсные ниши)
		var thr_segs := [[-1.93, FRONT_Z - ARCH_R, false], [FRONT_Z + ARCH_R, REAR_Z - ARCH_R, false], [REAR_Z + ARCH_R, 1.93, false]]
		if is_door_side:
			thr_segs = [
				[-1.93, FRONT_Z - ARCH_R, false],
				[FRONT_Z + ARCH_R, door_z1, true],
				[door_z1, REAR_Z - ARCH_R, false],
				[REAR_Z + ARCH_R, 1.93, false],
			]
		for seg in thr_segs:
			var sz0: float = seg[0]
			var sz1: float = seg[1]
			var to_door_seg: bool = seg[2]
			_box(std if to_door_seg else st, Vector3(s * (W + 0.004), BOT + 0.022, (sz0 + sz1) * 0.5), Vector3(0.016, 0.05, sz1 - sz0), paint_dd.lerp(rust, 0.35))
		for sz in [door_z0, door_z1, 0.62, 1.70]:
			var seam_lo := BOT + 0.025
			for wzs in [FRONT_Z, REAR_Z]:
				var dzs: float = sz - float(wzs)
				if absf(dzs) < ARCH_R:
					seam_lo = maxf(seam_lo, AXLE_Y + sqrt(ARCH_R * ARCH_R - dzs * dzs) + 0.004)
			var seam_h: float = 1.245 - seam_lo
			_box(st, Vector3(s * (W + 0.002), seam_lo + seam_h * 0.5, sz), Vector3(0.008, seam_h, 0.012), paint_dd)
			_box(st, Vector3(s * (W + 0.002), 1.845, sz), Vector3(0.008, 0.10, 0.012), paint_dd)
		# ручка передней двери (на полотне двери)
		var handle_st: SurfaceTool = std if is_door_side else st
		_box(handle_st, Vector3(s * (W + 0.006), 1.115, -0.69), Vector3(0.018, 0.05, 0.16), paint_d)
		_box(handle_st, Vector3(s * (W + 0.016), 1.115, -0.69), Vector3(0.034, 0.028, 0.125), metal_l)
		_box(handle_st, Vector3(s * (W + 0.020), 1.127, -0.69), Vector3(0.020, 0.010, 0.10), chrome)
		# ручка сдвижной двери
		_box(st, Vector3(s * (W + 0.005), 1.14, -0.40), Vector3(0.018, 0.07, 0.16), paint_d)
		_box(st, Vector3(s * (W + 0.013), 1.14, -0.40), Vector3(0.03, 0.045, 0.12), metal_l)

		# --- зеркало на кронштейне (стойка + плечо + голова)
		var mmetal := Models.c(Color(0.10, 0.105, 0.11))
		var mblack := Models.c(Color(0.045, 0.045, 0.05))
		MeshKit.box(root, Vector3(0.04, 0.07, 0.06), Vector3(s * 0.952, 1.44, -1.895), mmetal)
		MeshKit.box(root, Vector3(0.20, 0.028, 0.030), Vector3(s * 1.035, 1.458, -1.88), mmetal, Vector3(0, s * 0.25, s * 0.12))
		MeshKit.box(root, Vector3(0.030, 0.13, 0.030), Vector3(s * 1.122, 1.505, -1.862), mmetal)
		MeshKit.box(root, Vector3(0.066, 0.19, 0.125), Vector3(s * 1.130, 1.545, -1.845), mblack)
		MeshKit.quad(root, Vector2(0.056, 0.168), Vector3(s * 1.130, 1.545, -1.781), MatLib.unlit_color(Color(0.25, 0.32, 0.40), 0.28))

	# порог водительской двери (неподвижный, утоплен на 1 см внутрь): только под нижними
	# полосами полотна — задней (за аркой) и передней (перед аркой); арку колеса не перекрывает
	var sill_mat := paint_dd.lerp(rust, 0.16)
	_box(st, Vector3(-0.9025, 0.6025, (FRONT_Z + ARCH_R + door_z1) * 0.5), Vector3(0.105, 0.295, door_z1 - (FRONT_Z + ARCH_R)), sill_mat)
	_box(st, Vector3(-0.9025, 0.6025, (door_z0 + FRONT_Z - ARCH_R) * 0.5), Vector3(0.105, 0.295, (FRONT_Z - ARCH_R) - door_z0), sill_mat)

	# крышка бензобака (слева)
	var cap_mat := Models.c(Color(0.30, 0.33, 0.24))
	MeshKit.cyl(root, 0.052, 0.052, 0.018, Vector3(-W - 0.004, 1.03, 0.86), cap_mat, Vector3(0, 0, PI * 0.5), 10)
	MeshKit.cyl(root, 0.028, 0.028, 0.024, Vector3(-W - 0.010, 1.03, 0.86), MatLib.unlit_color(Color(0.30, 0.31, 0.29), 0.35), Vector3(0, 0, PI * 0.5), 8)

	# ============================================================ ПЕРЕДНИЕ УГЛЫ (обёртка нос→борт)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var ys := [BOT, 0.60, 0.80, 1.00, 1.13, 1.30, 1.55, 1.90]
		for iy in range(ys.size() - 1):
			var y0: float = ys[iy]
			var y1: float = ys[iy + 1]
			var st0 := _front_corner(s, y0)
			var st1 := _front_corner(s, y1)
			for k in 4:
				var a0: Vector2 = st0[k]
				var a1: Vector2 = st0[k + 1]
				var b0: Vector2 = st1[k]
				var b1: Vector2 = st1[k + 1]
				var p00 := Vector3(a0.x, y0, a0.y)
				var p10 := Vector3(a1.x, y0, a1.y)
				var p11 := Vector3(b1.x, y1, b1.y)
				var p01 := Vector3(b0.x, y1, b0.y)
				# k=0..1 — скругление носа (лицом вперёд), k=2..3 — к борту
				var outd := Vector3(s * (0.40 if k == 0 else (0.75 if k == 1 else (0.95 if k == 2 else 1.0))), 0.0,
					-0.90 if k == 0 else (-0.62 if k == 1 else (-0.28 if k == 2 else -0.05)))
				var c0 := paint_d.lerp(paint, clampf(y0 / 1.2, 0.0, 1.0)).lerp(paint_l, clampf((y0 - 1.3) / 1.0, 0.0, 1.0) * 0.5)
				var c1 := paint_d.lerp(paint, clampf(y1 / 1.2, 0.0, 1.0)).lerp(paint_l, clampf((y1 - 1.3) / 1.0, 0.0, 1.0) * 0.5)
				if iy == 0:
					c0 = c0.lerp(rust, 0.35)
				# блик на скруглении капота
				var hi_k := 0.10 if (k == 1 and iy >= 3 and iy <= 5) else 0.0
				_quad(st, p00, p10, p11, p01, outd, c0.lerp(paint_l, hi_k), c0.lerp(paint_l, hi_k * 0.6), c1.lerp(paint_l, hi_k * 0.7), c1.lerp(paint_l, hi_k))

	# ============================================================ ЗАДНИЕ УГЛЫ (борт→корма)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		# колонки угла идут точно по кромке крыши (без «ушей» на стыке)
		var stn := [Vector2(s * W, 1.93), Vector2(s * 0.923, 2.025), Vector2(s * 0.888, 2.098), Vector2(s * 0.862, 2.148)]
		var ytop := [1.900, 1.891, 1.8845, 1.880]
		var ys2 := [BOT, 1.24, 1.88]
		for iy in range(ys2.size() - 1):
			var y0: float = ys2[iy]
			var y1: float = ys2[iy + 1]
			for k in 3:
				var a0: Vector2 = stn[k]
				var a1: Vector2 = stn[k + 1]
				var top0: float = ytop[k]
				var top1: float = ytop[k + 1]
				var y0a := minf(y0, top0 - 0.005)
				var y1a := minf(y1, top0)
				var y0b := minf(y0, top1 - 0.005)
				var y1b := minf(y1, top1)
				var p00 := Vector3(a0.x, y0a, a0.y)
				var p10 := Vector3(a1.x, y0b, a1.y)
				var p11 := Vector3(a1.x, y1b, a1.y)
				var p01 := Vector3(a0.x, y1a, a0.y)
				var outd := Vector3(s * 1.0, 0.0, 0.15 if k == 0 else (0.6 if k == 1 else 1.0))
				var c_b := paint_d.lerp(paint, clampf(y0 / 1.2, 0.0, 1.0))
				var c_t := paint_d.lerp(paint, clampf(y1 / 1.2, 0.0, 1.0)).lerp(paint_l, clampf((y1 - 1.4) * 0.6, 0.0, 0.35))
				var sh := 0.10 * float(k) / 3.0
				if iy == 0:
					c_b = c_b.lerp(rust, 0.32)
				_quad(st, p00, p10, p11, p01, outd, c_b.lerp(paint_d, sh), c_b.lerp(paint_d, sh + 0.16), c_t.lerp(paint_d, sh + 0.16), c_t.lerp(paint_d, sh))

	# ============================================================ ПЕРЕДОК: нос, капот, панель вокруг лобового
	# --- нос (выступает вперёд кабины, как у референса)
	_quad(st, Vector3(-0.78, BOT, NOSE_Z), Vector3(0.78, BOT, NOSE_Z), Vector3(0.78, 1.00, NOSE_Z), Vector3(-0.78, 1.00, NOSE_Z),
		Vector3(0, 0, -1), paint_d.lerp(rust, 0.34), paint_d.lerp(rust, 0.34), paint.lerp(paint_l, 0.2), paint.lerp(paint_l, 0.2))
	# --- капот (выпуклый, поднимается от носа к лобовому)
	var hfx := [-0.78, -0.42, 0.0, 0.42, 0.78]
	var hfy := [1.000, 1.008, 1.014, 1.008, 1.000]
	var hfz := [NOSE_Z, NOSE_Z - 0.004, NOSE_Z - 0.006, NOSE_Z - 0.004, NOSE_Z]
	var hrx := [-0.86, -0.45, 0.0, 0.45, 0.86]
	var hry := [1.132, 1.138, 1.146, 1.138, 1.132]
	var hrz := [-2.004, -2.003, -2.005, -2.003, -2.004]
	for i in 4:
		var f0 := Vector3(hfx[i], hfy[i], hfz[i])
		var f1 := Vector3(hfx[i + 1], hfy[i + 1], hfz[i + 1])
		var r1 := Vector3(hrx[i + 1], hry[i + 1], hrz[i + 1])
		var r0 := Vector3(hrx[i], hry[i], hrz[i])
		var edge := (i == 0 or i == 3)
		var c_top := paint if edge else paint.lerp(paint_l, 0.55)
		_quad(st, f0, f1, r1, r0, Vector3(0, 1, 0), paint.lerp(paint_l, 0.4), c_top, c_top, paint.lerp(paint_l, 0.5))
	# --- панель кабины вокруг лобового стекла (плоскость z=-2.004)
	_quad1(st, Vector3(-0.86, 1.835, -2.004), Vector3(0.86, 1.835, -2.004), Vector3(0.86, ROOF_E, -2.004), Vector3(-0.86, ROOF_E, -2.004),
		Vector3(0, 0, -1), paint_l)
	_quad1(st, Vector3(-0.86, 1.118, -2.004), Vector3(0.86, 1.118, -2.004), Vector3(0.86, 1.146, -2.004), Vector3(-0.86, 1.146, -2.004),
		Vector3(0, 0, -1), paint_d)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		_quad1(st, Vector3(s * 0.79, 1.13, -2.004), Vector3(s * 0.86, 1.13, -2.004), Vector3(s * 0.86, 1.845, -2.004), Vector3(s * 0.79, 1.835, -2.004),
			Vector3(0, 0, -1), paint)
	# --- лобовое стекло: прозрачное, без тонировки (салон виден и снаружи, и изнутри)
	var glass := MatLib.glass(Color(0.32, 0.40, 0.50, 0.06), 0.26)
	MeshKit.quad(root, Vector2(1.56, 0.70), Vector3(0, 1.478, -1.997), glass, Vector3(0, PI, 0))
	# резиновый уплотнитель лобового
	_box(st, Vector3(0, 1.848, -2.008), Vector3(1.645, 0.040, 0.016), rubber)
	_box(st, Vector3(0, 1.118, -2.008), Vector3(1.645, 0.036, 0.016), rubber)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		_box(st, Vector3(s * 0.800, 1.4825, -2.008), Vector3(0.030, 0.77, 0.016), rubber)
		# скругления углов (закрывают углы прямоугольного стекла)
		_tri(st, Vector3(s * 0.806, 1.852, -2.0025), Vector3(s * 0.716, 1.852, -2.0025), Vector3(s * 0.806, 1.762, -2.0025),
			Vector3(0, 0, -1), rubber, rubber, rubber)
		_tri(st, Vector3(s * 0.806, 1.112, -2.0025), Vector3(s * 0.716, 1.112, -2.0025), Vector3(s * 0.806, 1.202, -2.0025),
			Vector3(0, 0, -1), rubber, rubber, rubber)

	# --- детали передка (на плоскости носа NOSE_Z)
	var paint_m := Models.c(paint.darkened(0.06))
	var chrome_m := Models.c(Color(0.36, 0.37, 0.35))
	var amber_mat := MatLib.unlit_color(Color(1.0, 0.50, 0.14), 0.30)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		# корпус фары (в цвет кузова), хром-ободок, линза
		MeshKit.cyl(root, 0.155, 0.158, 0.026, Vector3(s * 0.545, 0.840, NOSE_Z - 0.004), paint_m, Vector3(PI * 0.5, 0, 0), 12)
		MeshKit.cyl(root, 0.132, 0.132, 0.022, Vector3(s * 0.545, 0.840, NOSE_Z - 0.020), chrome_m, Vector3(PI * 0.5, 0, 0), 12)
		MeshKit.cyl(root, 0.110, 0.110, 0.016, Vector3(s * 0.545, 0.840, NOSE_Z - 0.028), lens_mat, Vector3(PI * 0.5, 0, 0), 12)
		# поворотники (круглые, ниже и наружнее фар)
		MeshKit.cyl(root, 0.050, 0.052, 0.014, Vector3(s * 0.628, 0.675, NOSE_Z - 0.004), paint_m, Vector3(PI * 0.5, 0, 0), 10)
		MeshKit.cyl(root, 0.040, 0.040, 0.016, Vector3(s * 0.628, 0.675, NOSE_Z - 0.013), amber_mat, Vector3(PI * 0.5, 0, 0), 10)
		# кронштейны бампера
		_box(st, Vector3(s * 0.45, 0.50, NOSE_Z + 0.03), Vector3(0.05, 0.06, 0.10), metal)
	# решётка радиатора
	_box(st, Vector3(0, 0.80, NOSE_Z - 0.009), Vector3(0.62, 0.16, 0.036), paint_d)
	_box(st, Vector3(0, 0.80, NOSE_Z - 0.026), Vector3(0.55, 0.11, 0.03), dark)
	for i in 3:
		_box(st, Vector3(0, 0.76 + float(i) * 0.04, NOSE_Z - 0.042), Vector3(0.53, 0.012, 0.014), metal_l)
	# нижняя панель под решёткой
	_box(st, Vector3(0, 0.645, NOSE_Z - 0.007), Vector3(0.80, 0.105, 0.030), paint_d)
	_box(st, Vector3(0, 0.645, NOSE_Z - 0.022), Vector3(0.72, 0.07, 0.025), dark)
	for i in 4:
		_box(st, Vector3(-0.24 + float(i) * 0.16, 0.645, NOSE_Z - 0.033), Vector3(0.02, 0.08, 0.012), metal)
	# эмблема «УАЗ» (крылья + ромб) на носу
	var ez := NOSE_Z - 0.004
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var wing_defs := [[-0.010, 0.100, 0.011], [0.002, 0.080, 0.010], [0.013, 0.056, 0.008]]
		for wd in wing_defs:
			var dy: float = wd[0]
			var ln: float = wd[1]
			var th: float = wd[2]
			var x0 := s * 0.012
			var x1 := s * (0.012 + ln)
			var y_in := 0.948 + dy
			var y_out := 0.948 + dy * 0.85 + 0.014
			_quad(st, Vector3(x0, y_in - th * 0.5, ez), Vector3(x1, y_out - th * 0.5 + 0.004, ez),
				Vector3(x1, y_out + th * 0.5 + 0.004, ez), Vector3(x0, y_in + th * 0.5, ez),
				Vector3(0, 0, -1), chrome, chrome, chrome, chrome)
	_box(st, Vector3(0, 0.950, ez), Vector3(0.022, 0.022, 0.012), chrome, Basis(Vector3(0, 0, 1), PI * 0.25))
	_box(st, Vector3(0, 0.928, ez), Vector3(0.012, 0.03, 0.012), chrome)
	# передний бампер
	_box(st, Vector3(0, 0.455, NOSE_Z - 0.046), Vector3(1.90, 0.125, 0.10), metal)
	_box(st, Vector3(-0.975, 0.455, NOSE_Z - 0.029), Vector3(0.075, 0.115, 0.095), metal)
	_box(st, Vector3(0.975, 0.455, NOSE_Z - 0.029), Vector3(0.075, 0.115, 0.095), metal)
	_box(st, Vector3(0, 0.512, NOSE_Z - 0.064), Vector3(1.60, 0.014, 0.03), metal_l)
	# номер на бампере
	MeshKit.quad(root, Vector2(0.40, 0.115), Vector3(0, 0.452, NOSE_Z - 0.102), MatLib.unlit_tex("plate.png", 0.55), Vector3(0, PI, 0))

	# ============================================================ КРЫША (скруглённый профиль, лофт)
	var rows := [
		{"z": -2.004, "xs": [-0.86, -0.78, -0.60, 0.0, 0.60, 0.78, 0.86], "ys": [1.90, 1.945, 1.968, 1.98, 1.968, 1.945, 1.90]},
		{"z": -1.93, "xs": [-0.965, -0.88, -0.68, 0.0, 0.68, 0.88, 0.965], "ys": [1.90, 1.95, 1.978, 1.99, 1.978, 1.95, 1.90]},
		{"z": -1.0, "xs": [-0.965, -0.88, -0.68, 0.0, 0.68, 0.88, 0.965], "ys": [1.90, 1.95, 1.978, 1.99, 1.978, 1.95, 1.90]},
		{"z": 0.0, "xs": [-0.965, -0.88, -0.68, 0.0, 0.68, 0.88, 0.965], "ys": [1.90, 1.95, 1.978, 1.99, 1.978, 1.95, 1.90]},
		{"z": 1.0, "xs": [-0.965, -0.88, -0.68, 0.0, 0.68, 0.88, 0.965], "ys": [1.90, 1.95, 1.978, 1.99, 1.978, 1.95, 1.90]},
		{"z": 1.93, "xs": [-0.965, -0.88, -0.68, 0.0, 0.68, 0.88, 0.965], "ys": [1.90, 1.95, 1.978, 1.99, 1.978, 1.95, 1.90]},
		{"z": 2.148, "xs": [-0.862, -0.79, -0.60, 0.0, 0.60, 0.79, 0.862], "ys": [1.88, 1.925, 1.95, 1.962, 1.95, 1.925, 1.88]},
	]
	var col_w := [paint, paint.lerp(paint_l, 0.7), paint_l, paint_l, paint_l, paint.lerp(paint_l, 0.7), paint]
	for ri in range(rows.size() - 1):
		var ra: Dictionary = rows[ri]
		var rb: Dictionary = rows[ri + 1]
		var xsa: Array = ra["xs"]
		var ysa: Array = ra["ys"]
		var xsb: Array = rb["xs"]
		var ysb: Array = rb["ys"]
		for ci in 6:
			var a := Vector3(xsa[ci], ysa[ci], ra["z"])
			var b := Vector3(xsa[ci + 1], ysa[ci + 1], ra["z"])
			var c := Vector3(xsb[ci + 1], ysb[ci + 1], rb["z"])
			var d := Vector3(xsb[ci], ysb[ci], rb["z"])
			_quad(st, a, b, c, d, Vector3(0, 1, 0), col_w[ci], col_w[ci + 1], col_w[ci + 1], col_w[ci])
	# козырёк крыши над лобовым
	var lip_x := [-0.845, -0.766, -0.589, 0.0, 0.589, 0.766, 0.845]
	var lip_y := [1.884, 1.927, 1.949, 1.96, 1.949, 1.927, 1.884]
	var lip_z := -2.034
	for ci in 6:
		var a := Vector3(rows[0]["xs"][ci], rows[0]["ys"][ci], -2.004)
		var b := Vector3(rows[0]["xs"][ci + 1], rows[0]["ys"][ci + 1], -2.004)
		var c := Vector3(lip_x[ci + 1], lip_y[ci + 1], lip_z)
		var d := Vector3(lip_x[ci], lip_y[ci], lip_z)
		_quad(st, a, b, c, d, Vector3(0, 1, -0.4), paint_d, paint_d, paint_d.lerp(paint, 0.5), paint_d.lerp(paint, 0.5))
	# водостоки вдоль крыши
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(float(sx) * 0.972, 1.902, 0.0), Vector3(0.020, 0.022, 3.86), paint_d)

	# ============================================================ КОРМА (распашные двери)
	# Проёмы под окна задних дверей настоящие (в стенке и полотнах вырезаны дыры,
	# стекло прозрачное) — через них виден грузовой отсек.
	var rw_x0 := 0.15
	var rw_x1 := 0.65
	var rw_y0 := 1.32
	var rw_y1 := 1.68
	# фон задней стенки (в цвет кузова) с ржавым низом — вокруг окон
	var bg_bot := paint_d.lerp(rust, 0.30)
	for seg in [[-0.862, -rw_x1], [-rw_x0, rw_x0], [rw_x1, 0.862]]:
		var sx0: float = seg[0]
		var sx1: float = seg[1]
		_quad(st, Vector3(sx0, BOT, 2.148), Vector3(sx1, BOT, 2.148), Vector3(sx1, 1.88, 2.148), Vector3(sx0, 1.88, 2.148),
			Vector3(0, 0, 1), bg_bot, bg_bot, paint, paint)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var wl := minf(s * rw_x0, s * rw_x1)
		var wr := maxf(s * rw_x0, s * rw_x1)
		_quad(st, Vector3(wl, BOT, 2.148), Vector3(wr, BOT, 2.148), Vector3(wr, rw_y0, 2.148), Vector3(wl, rw_y0, 2.148),
			Vector3(0, 0, 1), bg_bot, bg_bot, bg_bot.lerp(paint, 0.5), bg_bot.lerp(paint, 0.5))
		_quad(st, Vector3(wl, rw_y1, 2.148), Vector3(wr, rw_y1, 2.148), Vector3(wr, 1.88, 2.148), Vector3(wl, 1.88, 2.148),
			Vector3(0, 0, 1), paint, paint, paint, paint)
	# полотна дверей в цвет кузова — с проёмами под окна
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		var lo := minf(s * 0.014, s * 0.836)
		var hi := maxf(s * 0.014, s * 0.836)
		var wl2 := minf(s * rw_x0, s * rw_x1)
		var wr2 := maxf(s * rw_x0, s * rw_x1)
		var c_bot := paint_d.lerp(rust, 0.22)
		var c_top := paint.lerp(paint_l, 0.45)
		var c_w0 := c_bot.lerp(c_top, (rw_y0 - 0.545) / 1.30)
		var c_w1 := c_bot.lerp(c_top, (rw_y1 - 0.545) / 1.30)
		_quad(st, Vector3(lo, 0.545, 2.158), Vector3(hi, 0.545, 2.158), Vector3(hi, rw_y0, 2.158), Vector3(lo, rw_y0, 2.158),
			Vector3(0, 0, 1), c_bot, c_bot, c_w0, c_w0)
		_quad(st, Vector3(lo, rw_y1, 2.158), Vector3(hi, rw_y1, 2.158), Vector3(hi, 1.845, 2.158), Vector3(lo, 1.845, 2.158),
			Vector3(0, 0, 1), c_w1, c_w1, c_top, c_top)
		_quad(st, Vector3(lo, rw_y0, 2.158), Vector3(wl2, rw_y0, 2.158), Vector3(wl2, rw_y1, 2.158), Vector3(lo, rw_y1, 2.158),
			Vector3(0, 0, 1), c_w0, c_w0, c_w1, c_w1)
		_quad(st, Vector3(wr2, rw_y0, 2.158), Vector3(hi, rw_y0, 2.158), Vector3(hi, rw_y1, 2.158), Vector3(wr2, rw_y1, 2.158),
			Vector3(0, 0, 1), c_w0, c_w0, c_w1, c_w1)
	# щель между дверями
	_box(st, Vector3(0, 1.195, 2.161), Vector3(0.014, 1.30, 0.012), dark)
	# окна задних дверей: прозрачные ночные стёкла в резиновых рамках (без тонировки)
	var glass_back := MatLib.glass(Color(0.26, 0.34, 0.46, 0.12), 0.30)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		MeshKit.quad(root, Vector2(0.50, 0.36), Vector3(s * 0.40, 1.50, 2.163), glass_back)
		_win_frame_back(st, s * 0.40, 2.166, 0.50, 1.32, 1.68, rubber)
	# ручки, петли, замки
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		_box(st, Vector3(s * 0.118, 1.075, 2.170), Vector3(0.020, 0.055, 0.018), paint_d)
		_box(st, Vector3(s * 0.118, 1.075, 2.180), Vector3(0.075, 0.028, 0.03), metal_l)
		_box(st, Vector3(s * 0.118, 0.995, 2.174), Vector3(0.028, 0.036, 0.02), chrome)
		for hy in [0.78, 1.18, 1.58]:
			_box(st, Vector3(s * 0.838, hy, 2.156), Vector3(0.026, 0.09, 0.024), metal)
	# лесенка на левой двери (как на референсе)
	for lx in [-0.705, -0.565]:
		_box(st, Vector3(lx, 1.27, 2.176), Vector3(0.022, 1.10, 0.024), metal_l)
	for ry in [0.82, 1.10, 1.38, 1.66]:
		_box(st, Vector3(-0.635, ry, 2.178), Vector3(0.18, 0.024, 0.024), metal_l)
	# задний бампер, фаркоп, брызговики
	_box(st, Vector3(0, 0.445, 2.195), Vector3(1.92, 0.12, 0.085), metal)
	_box(st, Vector3(0, 0.365, 2.15), Vector3(0.10, 0.07, 0.16), metal)       # фаркоп под бампером
	_box(st, Vector3(0, 0.335, 2.215), Vector3(0.055, 0.07, 0.05), metal_l)   # крюк фаркопа
	_box(st, Vector3(-0.985, 0.445, 2.18), Vector3(0.06, 0.11, 0.08), metal)
	_box(st, Vector3(0.985, 0.445, 2.18), Vector3(0.06, 0.11, 0.08), metal)
	_box(st, Vector3(0, 0.498, 2.148), Vector3(1.6, 0.05, 0.06), metal_l)
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(float(sx) * 0.845, 0.335, 1.735), Vector3(0.24, 0.17, 0.022), rubber)
		_box(st, Vector3(float(sx) * 0.45, 0.49, 2.135), Vector3(0.05, 0.06, 0.07), metal)

	# ============================================================ ХОДОВАЯ (тёмный низ, мосты, выхлоп)
	_box(st, Vector3(0, 0.39, -0.22), Vector3(1.50, 0.14, 4.02), dark)
	MeshKit.st_cylinder(st, Vector3(-0.78, AXLE_Y, FRONT_Z), Vector3(0.78, AXLE_Y, FRONT_Z), 0.045, 0.045, 6, metal, metal)
	MeshKit.st_cylinder(st, Vector3(-0.78, AXLE_Y, REAR_Z), Vector3(0.78, AXLE_Y, REAR_Z), 0.048, 0.048, 6, metal, metal)
	_box(st, Vector3(0.10, AXLE_Y, FRONT_Z), Vector3(0.24, 0.22, 0.24), metal)
	_box(st, Vector3(0.0, AXLE_Y, REAR_Z), Vector3(0.30, 0.26, 0.28), metal)
	MeshKit.st_cylinder(st, Vector3(-0.30, 0.255, 0.20), Vector3(-0.38, 0.255, 2.19), 0.026, 0.026, 6, metal_l, metal_l)

	# ============================================================ БАГАЖНИК НА КРЫШЕ (решётка-клетка)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		_box(st, Vector3(s * 0.80, 2.075, 0.06), Vector3(0.032, 0.032, 3.50), rk_col)
		_box(st, Vector3(s * 0.42, 2.060, 0.06), Vector3(0.024, 0.024, 3.50), rk_col)
		for lz in [-1.66, -1.12, -0.55, 0.02, 0.59, 1.16, 1.73]:
			var leg_basis := Basis(Vector3(0, 0, 1), s * 0.553)
			_box(st, Vector3(s * 0.853, 1.985, lz), Vector3(0.024, 0.21, 0.024), rk_col, leg_basis)
			_box(st, Vector3(s * 0.915, 1.902, lz), Vector3(0.045, 0.028, 0.07), rk_col)
	_box(st, Vector3(0, 2.075, -1.70), Vector3(1.632, 0.032, 0.032), rk_col)
	_box(st, Vector3(0, 2.075, 1.81), Vector3(1.632, 0.032, 0.032), rk_col)
	for i in 10:
		var bz := -1.53 + float(i) * 0.34
		_box(st, Vector3(0, 2.094, bz), Vector3(1.60, 0.024, 0.026), rk_col)

	# ============================================================ финальный меш корпуса
	var mi := MeshInstance3D.new()
	mi.name = "BodyShell"
	mi.mesh = MeshKit.commit(st)
	mi.material_override = MatLib.vertex_lit()
	root.add_child(mi)

	# ============================================================ полотно водительской двери
	var dmi := MeshInstance3D.new()
	dmi.name = "DriverDoorMesh"
	dmi.mesh = MeshKit.commit(std)
	dmi.material_override = MatLib.vertex_lit()
	door_holder.add_child(dmi)

	# ============================================================ фонари, номер, снег
	var tail_mat := MatLib.unlit_color(Color(0.95, 0.16, 0.10), 0.3)
	tail_mat = tail_mat.duplicate() as ShaderMaterial
	var amber_rear := MatLib.unlit_color(Color(1.0, 0.55, 0.16), 0.20)
	for sx in [-1.0, 1.0]:
		var s: float = float(sx)
		MeshKit.box(root, Vector3(0.07, 0.13, 0.022), Vector3(s * 0.735, 0.80, 2.168), tail_mat)
		MeshKit.box(root, Vector3(0.06, 0.045, 0.020), Vector3(s * 0.735, 0.70, 2.166), amber_rear)
	MeshKit.quad(root, Vector2(0.40, 0.115), Vector3(-0.40, 0.70, 2.172), MatLib.unlit_tex("plate.png", 0.42))
	# снег на крыше (под багажником и на козырьке)
	var snow_mat := Models.m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	MeshKit.box(root, Vector3(1.20, 0.036, 2.55), Vector3(0.02, 2.006, 0.30), snow_mat)
	MeshKit.box(root, Vector3(0.90, 0.032, 0.95), Vector3(-0.10, 1.995, -1.18), snow_mat)
	MeshKit.box(root, Vector3(0.080, 0.022, 2.80), Vector3(-0.43, 2.086, 0.06), snow_mat)
	MeshKit.box(root, Vector3(0.080, 0.022, 2.80), Vector3(0.43, 2.086, 0.06), snow_mat)
	# козырёк-снег над лобовым вдоль водостока
	MeshKit.box(root, Vector3(1.12, 0.028, 0.085), Vector3(0, 1.978, -1.945), snow_mat)
	return {"tail_mat": tail_mat, "driver_door": door_pivot, "driver_door_holder": door_holder}


# ================================================================ КОЛЕСО (визуальное, 0.72 м)
static func build_wheel(spin: Node3D) -> void:
	var st := MeshKit.new_st()
	var tire := Color(0.036, 0.036, 0.040)
	var tire_l := Color(0.056, 0.056, 0.060)
	var side := Color(0.028, 0.028, 0.032)
	var rim := Color(0.235, 0.265, 0.195)
	var rim_l := Color(0.33, 0.36, 0.28)
	var hub := Color(0.37, 0.385, 0.35)
	var hub_d := Color(0.22, 0.235, 0.215)
	var darkm := Color(0.04, 0.04, 0.045)
	var rings := [
		[-0.075, 0.0005, hub_d], [-0.095, 0.050, hub], [-0.095, 0.078, hub], [-0.074, 0.098, rim_l],
		[-0.074, 0.170, rim], [-0.086, 0.200, rim], [-0.118, 0.210, darkm], [-0.126, 0.285, side],
		[-0.118, 0.342, tire], [-0.100, 0.360, tire], [0.100, 0.360, tire], [0.118, 0.342, tire],
		[0.126, 0.285, side], [0.118, 0.210, darkm], [0.086, 0.200, rim], [0.074, 0.170, rim],
		[0.074, 0.098, rim_l], [0.095, 0.078, hub], [0.095, 0.050, hub], [0.075, 0.0005, hub_d],
	]
	_lathe(st, rings, 16, 1.0)
	# протектор: 16 грунтозацепов
	for i in 16:
		var th := TAU * (float(i) + 0.5) / 16.0
		var basis := Basis(Vector3(1, 0, 0), th)
		_box(st, Vector3(0, 0.354 * cos(th), 0.354 * sin(th)), Vector3(0.20, 0.030, 0.055), tire_l, basis)
	# болты колёс и тёмные отверстия диска (по 5 на сторону)
	for sgn in [-1.0, 1.0]:
		var s: float = float(sgn)
		for k in 5:
			var a := TAU * float(k) / 5.0 + 0.3
			_box(st, Vector3(s * 0.076, 0.128 * cos(a), 0.128 * sin(a)), Vector3(0.012, 0.026, 0.026), darkm)
			_box(st, Vector3(s * 0.0745, 0.160 * cos(a + 0.628), 0.160 * sin(a + 0.628)), Vector3(0.010, 0.030, 0.030), darkm)
	var mi := MeshInstance3D.new()
	mi.name = "WheelMesh"
	mi.mesh = MeshKit.commit(st)
	mi.material_override = MatLib.vertex_lit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spin.add_child(mi)
