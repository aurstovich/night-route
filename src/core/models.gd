class_name Models
extends RefCounted
## Процедурные низкополигональные модели «Ночного рейса».
## Здания и объекты с «лицом» смотрят в локальную +Z; техника (фургон, легковушка,
## лось) — в локальную -Z; поезд едет вдоль локальной +X.

const POLE_HEIGHT := 8.0
const POLE_LAMP_ANCHOR := Vector3(-2.15, 6.30, 0.0)
const WIRE_ATTACH_X: Array[float] = [-0.8, 0.0, 0.8]
const WIRE_ATTACH_Y := 7.62


# ---------------------------------------------------------------- материалы-сокращения
static func m(tex_name: String, opts: Dictionary = {}) -> ShaderMaterial:
	return MatLib.lit_tex(tex_name, opts)


static func c(col: Color, opts: Dictionary = {}) -> ShaderMaterial:
	return MatLib.lit_color(col, opts)


static func face_basis(front_dir: Vector3) -> Basis:
	## Базис для зданий/объектов, «лицо» которых смотрит вдоль front_dir (горизонтально).
	var z := Vector3(front_dir.x, 0.0, front_dir.z)
	if z.length() < 0.0001:
		z = Vector3(0, 0, 1)
	z = z.normalized()
	var x := Vector3.UP.cross(z).normalized()
	return Basis(x, Vector3.UP, z).orthonormalized()


# ---------------------------------------------------------------- деревья
static func tree_mesh(variant: int) -> ArrayMesh:
	var st := MeshKit.new_st()
	var trunk_col := Color(0.13, 0.10, 0.075)
	var green := Color(0.035, 0.062, 0.05)
	if variant == 0:
		# Высокая ель ~12.8 м
		MeshKit.st_cylinder(st, Vector3.ZERO, Vector3(0, 2.2, 0), 0.26, 0.15, 6, trunk_col, trunk_col, false, false)
		var tiers := 5
		for k in tiers:
			var y0 := 1.4 + float(k) * 2.05
			var h := 3.3
			var r := 2.55 - float(k) * 0.46
			var tip_light := 0.10 + float(k) * 0.035
			var tip := Color(0.05 + tip_light, 0.075 + tip_light, 0.06 + tip_light * 1.25)
			MeshKit.st_cylinder(st, Vector3(0, y0, 0), Vector3(0, y0 + h, 0), r, 0.0, 7, green, tip, false, false)
	else:
		# Коренастая ель ~9.6 м
		MeshKit.st_cylinder(st, Vector3.ZERO, Vector3(0, 1.7, 0), 0.24, 0.15, 6, trunk_col, trunk_col, false, false)
		var tiers := 4
		for k in tiers:
			var y0 := 1.05 + float(k) * 1.8
			var h := 3.0
			var r := 2.35 - float(k) * 0.48
			var tip_light := 0.11 + float(k) * 0.04
			var tip := Color(0.05 + tip_light, 0.075 + tip_light, 0.06 + tip_light * 1.25)
			MeshKit.st_cylinder(st, Vector3(0, y0, 0), Vector3(0, y0 + h, 0), r, 0.0, 7, green, tip, false, false)
	return MeshKit.commit(st)


# ---------------------------------------------------------------- столб ЛЭП с фонарём
static func pole_mesh(has_lamp: bool) -> ArrayMesh:
	var st := MeshKit.new_st()
	var wood := Color(0.27, 0.215, 0.16)
	var wood_dark := Color(0.19, 0.15, 0.115)
	var metal := Color(0.17, 0.18, 0.18)
	var ceramic := Color(0.55, 0.60, 0.62)
	# Столб (чуть сужается кверху)
	MeshKit.st_cylinder(st, Vector3.ZERO, Vector3(0, POLE_HEIGHT, 0), 0.17, 0.105, 6, wood_dark, wood, true, true)
	# Две траверсы поперёк дороги (локальная X)
	MeshKit.st_box(st, Vector3(0, 7.35, 0), Vector3(1.95, 0.11, 0.13), wood_dark)
	MeshKit.st_box(st, Vector3(0, 6.78, 0), Vector3(1.45, 0.10, 0.12), wood_dark)
	# Изоляторы на верхней траверсе
	for ax in WIRE_ATTACH_X:
		MeshKit.st_cylinder(st, Vector3(ax, 7.41, 0), Vector3(ax, 7.62, 0), 0.055, 0.04, 6, ceramic, ceramic, false, true)
	# Косынки-подкосы
	for sx in [-0.5, 0.5]:
		MeshKit.st_box(st, Vector3(sx, 7.05, 0), Vector3(0.08, 0.62, 0.06), wood_dark, Basis(Vector3.FORWARD, sx * 0.6))
	# Нижняя траверса: пара изоляторов
	for ax in [-0.55, 0.55]:
		MeshKit.st_cylinder(st, Vector3(ax, 6.83, 0), Vector3(ax, 6.98, 0), 0.05, 0.038, 6, ceramic, ceramic, false, true)
	if has_lamp:
		# Кронштейн фонаря в сторону дороги (локальная -X)
		MeshKit.st_box(st, Vector3(-1.05, 6.52, 0), Vector3(2.15, 0.075, 0.075), metal)
		MeshKit.st_box(st, Vector3(-0.55, 6.30, 0), Vector3(1.35, 0.055, 0.055), metal, Basis(Vector3.BACK, 0.33))
		# Плафон-конус над лампой
		var lx := POLE_LAMP_ANCHOR.x
		MeshKit.st_cylinder(st, Vector3(lx, 6.32, 0), Vector3(lx, 6.56, 0), 0.40, 0.10, 8, Color(0.14, 0.16, 0.15), metal, true, true)
		MeshKit.st_cylinder(st, Vector3(lx, 6.44, 0), Vector3(lx, 6.59, 0), 0.09, 0.07, 6, metal, metal, true, true)
	return MeshKit.commit(st)


# ---------------------------------------------------------------- крыша с двускатной кровлей
static func add_gable_attic(parent: Node3D, width: float, depth: float, roof_h: float, y_base: float, mat: Material) -> void:
	var st := MeshKit.new_st()
	var hw := width * 0.5
	var hd := depth * 0.5
	for sz in [1.0, -1.0]:
		var z: float = hd * sz
		var n := Vector3(0, 0, sz)
		var a := Vector3(-hw, y_base, z)
		var b := Vector3(hw, y_base, z)
		var tp := Vector3(0, y_base + roof_h, z)
		MeshKit.st_vertex(st, a, n, Color.WHITE, Vector2(0.0, y_base * 0.5))
		MeshKit.st_vertex(st, b, n, Color.WHITE, Vector2(1.0, y_base * 0.5))
		MeshKit.st_vertex(st, tp, n, Color.WHITE, Vector2(0.5, (y_base + roof_h) * 0.5))
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.commit(st)
	mi.material_override = mat
	parent.add_child(mi)


static func add_gable_roof(parent: Node3D, width: float, depth: float, y_base: float, roof_h: float, mat: Material, thickness: float = 0.16, overhang: float = 0.45) -> void:
	var angle := atan2(roof_h, width * 0.5)
	var slope_len := sqrt((width * 0.5) * (width * 0.5) + roof_h * roof_h)
	var total_len := slope_len + overhang
	var dz := depth + overhang * 2.0
	var ridge := Vector3(0, y_base + roof_h, 0)
	for side in [1.0, -1.0]:
		var dir := Vector3(side * cos(angle), -sin(angle), 0)
		var normal := Vector3(side * sin(angle), cos(angle), 0)
		var center := ridge + dir * (slope_len * 0.5 + overhang * 0.35) + normal * (thickness * 0.5)
		var rot_z := -angle if side > 0.0 else angle
		MeshKit.box(parent, Vector3(total_len, thickness, dz), center, mat, Vector3(0, 0, rot_z))
	MeshKit.box(parent, Vector3(0.3, 0.14, dz + 0.04), Vector3(0, y_base + roof_h + thickness * 0.7, 0), mat)


# ---------------------------------------------------------------- гаражный бокс
static func add_garage(parent: Node3D, door_tex: String, wall_mat: Material = null) -> void:
	var walls := wall_mat if wall_mat != null else m("brick.png", {"color": Color(0.78, 0.76, 0.72)})
	var snow := m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	var trim := m("wood_dark.png")
	MeshKit.box(parent, Vector3(3.3, 2.5, 5.2), Vector3(0, 1.25, 0), walls)
	# крыша: тёмный рубероид + снег
	MeshKit.box(parent, Vector3(3.6, 0.14, 5.5), Vector3(0, 2.57, 0), m("roof_slate.png"), Vector3(-0.06, 0, 0))
	MeshKit.box(parent, Vector3(3.5, 0.12, 5.35), Vector3(0, 2.67, 0.03), snow, Vector3(-0.06, 0, 0))
	# ворота (лицо +Z)
	var door_w := 2.72
	var door_h := 2.28
	MeshKit.box(parent, Vector3(door_w, door_h, 0.08), Vector3(0, 1.16, 2.58), c(Color(0.10, 0.10, 0.10)))
	MeshKit.quad(parent, Vector2(door_w, door_h), Vector3(0, 1.16, 2.63), m(door_tex, {"vertex_color": false}))
	# наличник ворот
	MeshKit.box(parent, Vector3(0.14, 2.44, 0.14), Vector3(-door_w * 0.5 - 0.07, 1.22, 2.62), trim)
	MeshKit.box(parent, Vector3(0.14, 2.44, 0.14), Vector3(door_w * 0.5 + 0.07, 1.22, 2.62), trim)
	MeshKit.box(parent, Vector3(door_w + 0.42, 0.16, 0.16), Vector3(0, 2.46, 2.62), trim)
	# козырёк над воротами со снегом
	MeshKit.box(parent, Vector3(3.55, 0.08, 0.85), Vector3(0, 2.62, 3.02), m("roof_slate.png"), Vector3(0.14, 0, 0))
	MeshKit.box(parent, Vector3(3.4, 0.09, 0.78), Vector3(0, 2.70, 3.04), snow, Vector3(0.14, 0, 0))


# ---------------------------------------------------------------- изба
static func add_izba(parent: Node3D, opts: Dictionary = {}) -> void:
	## Строит избу в локальных координатах (фасад +Z, пол на y=0).
	var width: float = opts.get("width", 6.2)
	var depth: float = opts.get("depth", 5.4)
	var wall_h: float = opts.get("wall_h", 2.9)
	var roof_h: float = opts.get("roof_h", 1.9)
	var wood_tint: Color = opts.get("wood_tint", Color(1.0, 0.95, 0.88))
	var warm_windows: Array = opts.get("warm_windows", [0, 1])
	var variant: int = opts.get("variant", 0)
	var has_chimney: bool = opts.get("chimney", true)
	var wall_mat := m("wood_log.png", {"color": wood_tint})
	var snow_mat := m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	var concrete := m("concrete.png")
	var dark := c(Color(0.07, 0.065, 0.06))

	# Цоколь и сруб
	MeshKit.box(parent, Vector3(width + 0.25, 0.35, depth + 0.25), Vector3(0, 0.175, 0), concrete)
	MeshKit.box(parent, Vector3(width, wall_h, depth), Vector3(0, 0.35 + wall_h * 0.5, 0), wall_mat)
	var y_base := 0.35 + wall_h
	add_gable_attic(parent, width, depth, roof_h, y_base, wall_mat)
	# Кровля: тёмная подложка и снежные скаты
	MeshKit.box(parent, Vector3(width + 0.35, 0.12, depth + 0.35), Vector3(0, y_base + 0.02, 0), m("roof_slate.png"))
	add_gable_roof(parent, width, depth, y_base, roof_h, snow_mat, 0.20, 0.5)

	# Окна на фасаде (+Z)
	var wz := depth * 0.5 + 0.025
	var win_positions := [Vector3(-width * 0.25, 1.95, wz), Vector3(width * 0.25, 1.95, wz)]
	var idx := 0
	for wp in win_positions:
		var is_warm: bool = idx in warm_windows
		var wsize := Vector2(1.0, 1.25)
		# тёмная рама-коробка
		MeshKit.box(parent, Vector3(1.12, 1.37, 0.08), wp + Vector3(0, 0, -0.02), dark)
		if is_warm:
			var tex_name := "window_warm_1.png" if (idx + variant) % 2 == 0 else "window_warm_2.png"
			MeshKit.quad(parent, wsize, wp, MatLib.unlit_tex(tex_name, 1.25, {"color": Color(1.0, 0.96, 0.88)}))
		else:
			MeshKit.quad(parent, wsize, wp, m("window_dark.png", {"vertex_color": false}))
		idx += 1
	# Боковые окна (по одному на бок)
	for sx in [-1.0, 1.0]:
		var side_warm: bool = (variant + int(sx > 0.0)) % 2 == 0
		var wpos := Vector3(sx * (width * 0.5 + 0.025), 1.95, 0.4)
		MeshKit.box(parent, Vector3(0.08, 1.30, 1.06), wpos + Vector3(-float(sx) * 0.02, 0, 0), dark)
		var rot_y: float = PI * 0.5 * float(sx)
		if side_warm:
			MeshKit.quad(parent, Vector2(0.94, 1.16), wpos, MatLib.unlit_tex("window_warm_2.png", 1.12, {"color": Color(1.0, 0.93, 0.82)}), Vector3(0, rot_y, 0))
		else:
			MeshKit.quad(parent, Vector2(0.94, 1.16), wpos, m("window_dark.png", {"vertex_color": false}), Vector3(0, rot_y, 0))
	# Дверь с крылечком
	var door_x := width * 0.02
	MeshKit.box(parent, Vector3(1.0, 2.05, 0.10), Vector3(door_x, 1.38, wz), dark)
	MeshKit.quad(parent, Vector2(0.88, 1.95), Vector3(door_x, 1.38, wz + 0.06), m("wood_dark.png", {"color": Color(0.62, 0.52, 0.42), "vertex_color": false}))
	MeshKit.box(parent, Vector3(1.5, 0.16, 0.9), Vector3(door_x, 0.36, wz + 0.45), concrete)
	MeshKit.box(parent, Vector3(1.7, 0.12, 0.95), Vector3(door_x, 2.62, wz + 0.5), snow_mat, Vector3(0.12, 0, 0))
	for px in [-0.78, 0.78]:
		MeshKit.box(parent, Vector3(0.11, 2.1, 0.11), Vector3(door_x + px, 1.56, wz + 0.85), m("wood_dark.png"))
	# Труба
	if has_chimney:
		var cx := width * 0.24
		var cz := -depth * 0.12
		MeshKit.box(parent, Vector3(0.52, 1.25, 0.52), Vector3(cx, y_base + roof_h * 0.52 + 0.45, cz), m("brick.png", {"color": Color(0.8, 0.78, 0.75)}))
		MeshKit.box(parent, Vector3(0.62, 0.12, 0.62), Vector3(cx, y_base + roof_h * 0.52 + 1.1, cz), snow_mat)


# ---------------------------------------------------------------- магазин «ПРОДУКТЫ»
static func add_shop(parent: Node3D) -> Dictionary:
	var width := 7.4
	var depth := 5.4
	var wall_h := 3.25
	var roof_h := 1.35
	var y_base := 0.4 + wall_h
	var brick := m("brick.png", {"color": Color(0.86, 0.82, 0.78)})
	var snow_mat := m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	var concrete := m("concrete.png")
	var fascia := m("wood_dark.png", {"color": Color(0.72, 0.64, 0.55)})
	# цоколь и стены
	MeshKit.box(parent, Vector3(width + 0.3, 0.4, depth + 0.3), Vector3(0, 0.2, 0), concrete)
	MeshKit.box(parent, Vector3(width, wall_h, depth), Vector3(0, 0.4 + wall_h * 0.5, 0), brick)
	add_gable_attic(parent, width, depth, roof_h, y_base, m("wood_dark.png", {"color": Color(0.8, 0.72, 0.6)}))
	add_gable_roof(parent, width, depth, y_base, roof_h, snow_mat, 0.2, 0.55)

	var front := depth * 0.5
	# Витрина (слева) и дверь (справа)
	MeshKit.box(parent, Vector3(3.65, 2.12, 0.12), Vector3(-1.45, 1.72, front + 0.04), c(Color(0.12, 0.09, 0.07)))
	MeshKit.quad(parent, Vector2(3.4, 1.9), Vector3(-1.45, 1.72, front + 0.115), MatLib.unlit_tex("shop_window.png", 1.35, {"color": Color(1.0, 0.97, 0.9)}))
	MeshKit.box(parent, Vector3(1.24, 2.24, 0.12), Vector3(2.15, 1.55, front + 0.04), c(Color(0.12, 0.09, 0.07)))
	MeshKit.quad(parent, Vector2(1.04, 2.08), Vector3(2.15, 1.55, front + 0.115), MatLib.unlit_tex("shop_door.png", 1.0, {"color": Color(1.0, 0.95, 0.85)}))
	# крыльцо со ступенькой
	MeshKit.box(parent, Vector3(2.3, 0.18, 1.3), Vector3(2.15, 0.2, front + 0.65), concrete)
	MeshKit.box(parent, Vector3(2.3, 0.16, 0.5), Vector3(2.15, 0.08, front + 1.45), concrete)
	# навес над входом и вывеска
	MeshKit.box(parent, Vector3(4.9, 0.12, 1.9), Vector3(0.5, 2.92, front + 0.95), m("roof_slate.png"), Vector3(0.08, 0, 0))
	MeshKit.box(parent, Vector3(4.8, 0.12, 1.8), Vector3(0.5, 3.02, front + 0.95), snow_mat, Vector3(0.08, 0, 0))
	for px in [-1.7, 2.7]:
		MeshKit.box(parent, Vector3(0.13, 2.85, 0.13), Vector3(px, 1.6, front + 1.75), fascia)
	# вывеска «ПРОДУКТЫ»
	MeshKit.box(parent, Vector3(3.9, 0.78, 0.12), Vector3(-1.0, 3.38, front + 1.25), c(Color(0.20, 0.06, 0.05)))
	MeshKit.quad(parent, Vector2(3.75, 0.72), Vector3(-1.0, 3.38, front + 1.32), MatLib.unlit_tex("sign_products.png", 1.9))
	# лампа над дверью
	MeshKit.box(parent, Vector3(0.22, 0.12, 0.22), Vector3(2.15, 2.72, front + 0.2), c(Color(0.15, 0.15, 0.15)))
	MeshKit.sphere(parent, 0.085, Vector3(2.15, 2.64, front + 0.22), MatLib.unlit_color(Color(1.0, 0.78, 0.48), 2.2))
	MeshKit.make_halo(parent, Vector3(2.15, 2.62, front + 0.3), Color(1.0, 0.66, 0.32, 0.85), 1.5)
	# труба
	MeshKit.box(parent, Vector3(0.55, 1.1, 0.55), Vector3(-2.2, y_base + roof_h * 0.45 + 0.45, -1.0), brick)
	MeshKit.box(parent, Vector3(0.65, 0.12, 0.65), Vector3(-2.2, y_base + roof_h * 0.45 + 1.02, -1.0), snow_mat)
	return {
		"lamp_pos": Vector3(2.15, 2.45, front + 0.9),
		"front": front,
	}


# ---------------------------------------------------------------- забор
static func add_fence(parent: Node3D, length: float, height: float = 1.05, mat: Material = null, along_x: bool = true) -> void:
	var fm := mat if mat != null else m("wood_dark.png", {"color": Color(0.92, 0.88, 0.84)})
	var seg := 2.0
	var count := maxi(1, int(round(length / seg)))
	var step := length / float(count)
	for i in count:
		var x := -length * 0.5 + (float(i) + 0.5) * step
		var tilt := 0.03 * sin(float(i) * 2.3)
		if along_x:
			MeshKit.box(parent, Vector3(step * 0.94, height, 0.07), Vector3(x, height * 0.5 + 0.05, 0), fm, Vector3(0, 0, tilt))
			MeshKit.box(parent, Vector3(0.12, height + 0.25, 0.12), Vector3(x - step * 0.5, (height + 0.25) * 0.5, 0), fm)
		else:
			MeshKit.box(parent, Vector3(0.07, height, step * 0.94), Vector3(0, height * 0.5 + 0.05, x), fm, Vector3(tilt, 0, 0))
			MeshKit.box(parent, Vector3(0.12, height + 0.25, 0.12), Vector3(0, (height + 0.25) * 0.5, x - step * 0.5), fm)


# ---------------------------------------------------------------- легковушка (стоит в кювете)
static func add_sedan(parent: Node3D, paint: Color = Color(0.62, 0.59, 0.48)) -> Dictionary:
	var body := c(paint)
	var body_dark := c(paint.darkened(0.25))
	var glass := c(Color(0.05, 0.065, 0.09))
	var black := c(Color(0.035, 0.035, 0.04))
	var chrome := c(Color(0.42, 0.44, 0.46))
	var snow := m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	# кузов (перед -Z)
	MeshKit.box(parent, Vector3(1.62, 0.50, 4.02), Vector3(0, 0.62, 0), body)
	MeshKit.box(parent, Vector3(1.64, 0.14, 4.06), Vector3(0, 0.40, 0), body_dark)
	# капот и крышка багажника
	MeshKit.box(parent, Vector3(1.56, 0.08, 1.12), Vector3(0, 0.90, -1.42), body)
	MeshKit.box(parent, Vector3(1.56, 0.08, 0.86), Vector3(0, 0.90, 1.55), body)
	# стёкла-кабина, крыша, стойки
	MeshKit.box(parent, Vector3(1.46, 0.42, 1.96), Vector3(0, 1.16, 0.10), glass)
	MeshKit.box(parent, Vector3(1.50, 0.08, 1.72), Vector3(0, 1.40, 0.14), body)
	MeshKit.box(parent, Vector3(1.50, 0.055, 0.62), Vector3(0.0, 0.96, 1.02), body)  # багажник-полка
	for px in [-0.70, 0.70]:
		for pz in [-0.86, 0.24, 1.04]:
			MeshKit.box(parent, Vector3(0.09, 0.44, 0.10), Vector3(px, 1.16, pz), body_dark)
	# крыша со снегом
	MeshKit.box(parent, Vector3(1.40, 0.055, 1.55), Vector3(0, 1.46, 0.14), snow)
	# бамперы, решётка, фары, номер
	for sz in [-1.0, 1.0]:
		MeshKit.box(parent, Vector3(1.68, 0.13, 0.14), Vector3(0, 0.44, sz * 2.04), chrome)
	MeshKit.box(parent, Vector3(0.72, 0.20, 0.05), Vector3(0, 0.74, -2.02), black)
	for px in [-0.58, 0.58]:
		MeshKit.box(parent, Vector3(0.26, 0.16, 0.05), Vector3(px, 0.75, -2.02), c(Color(0.55, 0.55, 0.50), {"emission": Color(0.3, 0.28, 0.2), "emission_energy": 0.05}))
	MeshKit.quad(parent, Vector2(0.42, 0.12), Vector3(0, 0.44, -2.12), MatLib.unlit_tex("plate.png", 0.5), Vector3(0, PI, 0))
	# колёса
	for px in [-0.80, 0.80]:
		for pz in [-1.28, 1.30]:
			MeshKit.cyl(parent, 0.30, 0.30, 0.20, Vector3(px, 0.30, pz), black, Vector3(0, 0, PI * 0.5), 10)
			MeshKit.cyl(parent, 0.12, 0.12, 0.21, Vector3(px, 0.30, pz), chrome, Vector3(0, 0, PI * 0.5), 8)
	# фаркопы (крюки) спереди и сзади — за них цепляют трос
	for hz in [-2.10, 2.10]:
		MeshKit.box(parent, Vector3(0.11, 0.06, 0.07), Vector3(0, 0.365, hz), black)
		MeshKit.box(parent, Vector3(0.045, 0.085, 0.05), Vector3(0, 0.34, hz + signf(hz) * 0.035), chrome)
	# кронштейны-точки аварийки (мигают в World/StalledCarEvent)
	var hazard_points: Array[Vector3] = [
		Vector3(-0.62, 0.78, -2.06), Vector3(0.62, 0.78, -2.06),
		Vector3(-0.62, 0.78, 2.06), Vector3(0.62, 0.78, 2.06),
	]
	return {"hazard_points": hazard_points}


# ---------------------------------------------------------------- незнакомец в тулупе и ушанке
static func add_man(parent: Node3D) -> Dictionary:
	## Фигура ~1.95 м в тулупе и ушанке, смотрит в локальную -Z.
	## Суставы для процедурной анимации: торс, голова (шея), плечи/локти, бёдра/колени.
	var coat := c(Color(0.20, 0.155, 0.115))
	var coat_dark := c(Color(0.13, 0.10, 0.075))
	var fur := c(Color(0.33, 0.28, 0.21))
	var fur_dark := c(Color(0.23, 0.19, 0.14))
	var pants := c(Color(0.06, 0.065, 0.08))
	var boots := c(Color(0.035, 0.032, 0.03))
	var skin := c(Color(0.43, 0.31, 0.24))
	var hat := c(Color(0.11, 0.095, 0.085))
	var scarf := c(Color(0.36, 0.11, 0.09))   # тёплый красный шарф для живости силуэта

	var root := Node3D.new()
	root.name = "Man"
	parent.add_child(root)

	# --- ноги: бедро (hip) → голень + сапог (knee)
	var leg_l := Node3D.new()
	leg_l.position = Vector3(-0.115, 0.86, 0.0)
	root.add_child(leg_l)
	MeshKit.box(leg_l, Vector3(0.175, 0.40, 0.20), Vector3(0.0, -0.20, 0.0), pants)
	var shin_l := Node3D.new()
	shin_l.position = Vector3(0.0, -0.40, 0.0)
	leg_l.add_child(shin_l)
	MeshKit.box(shin_l, Vector3(0.16, 0.34, 0.18), Vector3(0.0, -0.17, 0.0), pants)
	MeshKit.box(shin_l, Vector3(0.185, 0.14, 0.30), Vector3(0.0, -0.39, -0.045), boots)
	var leg_r := Node3D.new()
	leg_r.position = Vector3(0.115, 0.86, 0.0)
	root.add_child(leg_r)
	MeshKit.box(leg_r, Vector3(0.175, 0.40, 0.20), Vector3(0.0, -0.20, 0.0), pants)
	var shin_r := Node3D.new()
	shin_r.position = Vector3(0.0, -0.40, 0.0)
	leg_r.add_child(shin_r)
	MeshKit.box(shin_r, Vector3(0.16, 0.34, 0.18), Vector3(0.0, -0.17, 0.0), pants)
	MeshKit.box(shin_r, Vector3(0.185, 0.14, 0.30), Vector3(0.0, -0.39, -0.045), boots)

	# --- туловище: подол тулупа, грудь, запах с крючками, меховая опушка и шарф
	var torso := Node3D.new()
	torso.position = Vector3(0.0, 0.88, 0.0)
	root.add_child(torso)
	MeshKit.box(torso, Vector3(0.58, 0.30, 0.36), Vector3(0.0, 0.05, 0.0), coat_dark)
	MeshKit.box(torso, Vector3(0.60, 0.56, 0.38), Vector3(0.0, 0.43, 0.0), coat)
	MeshKit.box(torso, Vector3(0.075, 0.52, 0.40), Vector3(0.012, 0.42, 0.0), coat_dark)
	for sy in [0.16, 0.34, 0.52]:
		MeshKit.box(torso, Vector3(0.05, 0.05, 0.035), Vector3(0.056, sy, -0.20), fur_dark)
	MeshKit.box(torso, Vector3(0.46, 0.11, 0.37), Vector3(0.0, 0.735, 0.0), fur)
	MeshKit.box(torso, Vector3(0.36, 0.10, 0.36), Vector3(0.0, 0.79, 0.0), scarf)

	# --- руки: плечо → предплечье → рукавица
	var arm_l := Node3D.new()
	arm_l.position = Vector3(-0.375, 0.60, 0.0)
	torso.add_child(arm_l)
	MeshKit.box(arm_l, Vector3(0.16, 0.36, 0.18), Vector3(0.0, -0.17, 0.0), coat)
	var forearm_l := Node3D.new()
	forearm_l.position = Vector3(0.0, -0.33, 0.0)
	arm_l.add_child(forearm_l)
	MeshKit.box(forearm_l, Vector3(0.145, 0.30, 0.165), Vector3(0.0, -0.15, 0.0), coat)
	MeshKit.box(forearm_l, Vector3(0.16, 0.14, 0.17), Vector3(0.0, -0.345, 0.0), fur)
	var arm_r := Node3D.new()
	arm_r.position = Vector3(0.375, 0.60, 0.0)
	torso.add_child(arm_r)
	MeshKit.box(arm_r, Vector3(0.16, 0.36, 0.18), Vector3(0.0, -0.17, 0.0), coat)
	var forearm_r := Node3D.new()
	forearm_r.position = Vector3(0.0, -0.33, 0.0)
	arm_r.add_child(forearm_r)
	MeshKit.box(forearm_r, Vector3(0.145, 0.30, 0.165), Vector3(0.0, -0.15, 0.0), coat)
	MeshKit.box(forearm_r, Vector3(0.16, 0.14, 0.17), Vector3(0.0, -0.345, 0.0), fur)

	# --- голова на шарнире шеи: лицо, нос, усы, ушанка с опущенными ушами
	var head := Node3D.new()
	head.position = Vector3(0.0, 0.74, 0.0)
	torso.add_child(head)
	MeshKit.box(head, Vector3(0.245, 0.26, 0.25), Vector3(0.0, 0.115, 0.0), skin)
	MeshKit.box(head, Vector3(0.055, 0.06, 0.055), Vector3(0.0, 0.115, -0.145), skin)
	MeshKit.box(head, Vector3(0.15, 0.035, 0.03), Vector3(0.0, 0.06, -0.132), fur_dark)
	MeshKit.box(head, Vector3(0.30, 0.15, 0.29), Vector3(0.0, 0.295, 0.015), hat)
	MeshKit.box(head, Vector3(0.33, 0.075, 0.32), Vector3(0.0, 0.215, 0.005), fur)
	MeshKit.box(head, Vector3(0.05, 0.23, 0.25), Vector3(-0.155, 0.115, 0.02), fur)
	MeshKit.box(head, Vector3(0.05, 0.23, 0.25), Vector3(0.155, 0.115, 0.02), fur)
	MeshKit.box(head, Vector3(0.26, 0.035, 0.05), Vector3(0.0, 0.165, -0.125), fur_dark)

	return {
		"root": root, "torso": torso, "head": head,
		"arm_pivot": arm_r, "arm_l": arm_l, "arm_r": arm_r,
		"forearm_l": forearm_l, "forearm_r": forearm_r,
		"leg_l": leg_l, "leg_r": leg_r, "shin_l": shin_l, "shin_r": shin_r,
	}


# ---------------------------------------------------------------- лось
static func add_elk(parent: Node3D) -> Dictionary:
	## Лось смотрит в локальную -Z? Нет: идёт вдоль +X (вправо поперёк дороги).
	## Корневой узел создаётся отдельно в World; здесь — геометрия в parent.
	var hide := c(Color(0.115, 0.095, 0.08))
	var hide_dark := c(Color(0.075, 0.062, 0.052))
	var light := c(Color(0.30, 0.28, 0.24))
	var antler := c(Color(0.22, 0.19, 0.15))
	# туловище (вдоль X)
	MeshKit.box(parent, Vector3(1.95, 0.82, 0.72), Vector3(0, 1.30, 0), hide)
	MeshKit.box(parent, Vector3(0.5, 0.62, 0.68), Vector3(-0.82, 1.34, 0), hide_dark)
	MeshKit.box(parent, Vector3(0.38, 0.36, 0.62), Vector3(-0.86, 1.24, 0), light)  # светлое «зеркало»
	# шея и голова
	MeshKit.box(parent, Vector3(0.46, 0.78, 0.38), Vector3(0.98, 1.72, 0), hide, Vector3(0, 0, -0.55))
	MeshKit.box(parent, Vector3(0.62, 0.30, 0.30), Vector3(1.36, 2.04, 0), hide)
	MeshKit.box(parent, Vector3(0.24, 0.14, 0.34), Vector3(1.12, 2.20, 0), hide_dark)
	# рога (упрощённо, несколько «палок»)
	for sz in [-0.20, 0.20]:
		MeshKit.box(parent, Vector3(0.06, 0.62, 0.06), Vector3(1.24, 2.48, sz), antler, Vector3(0, 0, 0.45))
		for k in 2:
			MeshKit.box(parent, Vector3(0.38, 0.055, 0.055), Vector3(1.22 - float(k) * 0.14, 2.42 + float(k) * 0.18, sz + signf(sz) * 0.08), antler, Vector3(0, 0, 0.3))
	# ноги на шарнирах
	var legs: Array[Node3D] = []
	var leg_x := [0.66, -0.62]
	for lx in leg_x:
		for lz in [-0.22, 0.22]:
			var pivot := Node3D.new()
			pivot.position = Vector3(lx, 0.92, lz)
			parent.add_child(pivot)
			MeshKit.box(pivot, Vector3(0.11, 0.92, 0.11), Vector3(0, -0.46, 0), hide_dark)
			MeshKit.box(pivot, Vector3(0.14, 0.12, 0.15), Vector3(0, -0.90, 0), hide)
			legs.append(pivot)
	return {"legs": legs}


# ---------------------------------------------------------------- поезд
static func add_loco(parent: Node3D) -> void:
	## Тепловоз ~16 м, локальный +X — вперёд: тележки, рама, сплошной длинный капот
	## с решётками и поручнями, кабина и прожекторы (без «дыр» и висящих в воздухе деталей).
	var black := c(Color(0.035, 0.038, 0.045))
	var body := c(Color(0.085, 0.15, 0.14))
	var body2 := c(Color(0.065, 0.115, 0.11))
	var hood_top := c(Color(0.075, 0.13, 0.125))
	var stripe := c(Color(0.55, 0.45, 0.18))
	var snow := m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	var rust := m("metal_rust.png")
	var dark := c(Color(0.05, 0.06, 0.065))
	# рама и тележки
	MeshKit.box(parent, Vector3(15.6, 0.38, 2.9), Vector3(0, 1.08, 0), black)
	for bx in [-4.8, 4.2]:
		MeshKit.box(parent, Vector3(3.3, 0.72, 2.6), Vector3(bx, 0.72, 0), black)
		for wx in [-1.0, 1.0]:
			for wz in [-1.25, 1.25]:
				MeshKit.cyl(parent, 0.48, 0.48, 0.16, Vector3(bx + wx, 0.50, wz), black, Vector3(PI * 0.5, 0, 0), 10)
	# длинный капот от кабины до заднего буфера — сплошный короб
	MeshKit.box(parent, Vector3(11.8, 2.35, 2.64), Vector3(-1.45, 2.45, 0), body)
	# задняя радиаторная секция (чуть выше и шире)
	MeshKit.box(parent, Vector3(1.9, 2.55, 2.68), Vector3(-6.45, 2.55, 0), body2)
	MeshKit.box(parent, Vector3(0.08, 1.5, 2.1), Vector3(-7.42, 2.62, 0), dark)
	for gy in [2.15, 2.55, 2.95]:
		MeshKit.box(parent, Vector3(0.05, 0.07, 2.0), Vector3(-7.47, gy, 0), body2)
	# крышка капота с люками
	MeshKit.box(parent, Vector3(10.4, 0.10, 2.30), Vector3(-1.50, 3.67, 0), hood_top)
	# жёлтая полоса, решётки и поручни вдоль бортов капота
	for sz in [-1.0, 1.0]:
		var fsz: float = float(sz)
		MeshKit.box(parent, Vector3(11.0, 0.13, 0.05), Vector3(-1.80, 2.46, fsz * 1.335), stripe)
		for k in 3:
			MeshKit.quad(parent, Vector2(1.15, 0.46), Vector3(-4.6 + float(k) * 2.3, 2.98, fsz * 1.328), rust, Vector3(0, PI * 0.5 * fsz, 0))
		MeshKit.quad(parent, Vector2(1.3, 0.55), Vector3(-6.45, 2.95, fsz * 1.348), rust, Vector3(0, PI * 0.5 * fsz, 0))
		MeshKit.box(parent, Vector3(8.5, 0.045, 0.045), Vector3(-1.65, 3.05, fsz * 1.37), dark)
		for hx in [-5.9, -4.0, -2.1, -0.2, 1.6]:
			MeshKit.box(parent, Vector3(0.045, 0.045, 0.10), Vector3(hx, 3.05, fsz * 1.345), dark)
	# кабина впереди (+X), вплотную к капоту
	MeshKit.box(parent, Vector3(3.25, 2.62, 2.84), Vector3(5.98, 2.58, 0), body)
	# лобовое стекло тёмное + боковые окна кабины тёплые
	MeshKit.box(parent, Vector3(0.06, 0.88, 2.28), Vector3(7.60, 3.12, 0), c(Color(0.04, 0.055, 0.075)))
	for sz in [-1.43, 1.43]:
		MeshKit.quad(parent, Vector2(1.45, 0.72), Vector3(6.0, 3.02, sz), MatLib.unlit_tex("window_warm_1.png", 0.72, {"color": Color(1.0, 0.86, 0.68)}), Vector3(0, PI * 0.5 * signf(sz), 0))
	# снег на крышах капота и кабины, крышевое оборудование
	MeshKit.box(parent, Vector3(3.0, 0.10, 2.55), Vector3(5.98, 3.94, 0), snow)
	MeshKit.box(parent, Vector3(10.2, 0.09, 2.34), Vector3(-1.60, 3.75, 0), snow)
	MeshKit.box(parent, Vector3(0.9, 0.28, 1.3), Vector3(7.0, 4.12, 0), c(Color(0.07, 0.07, 0.08)))
	# буферный брус и прожекторы
	MeshKit.box(parent, Vector3(0.28, 0.46, 2.9), Vector3(7.86, 1.06, 0), c(Color(0.35, 0.10, 0.08)))
	MeshKit.box(parent, Vector3(0.18, 0.28, 0.28), Vector3(7.70, 3.58, 0), c(Color(0.12, 0.12, 0.12)))
	MeshKit.sphere(parent, 0.12, Vector3(7.81, 3.58, 0), MatLib.unlit_color(Color(1.0, 0.86, 0.62), 2.4))
	MeshKit.make_halo(parent, Vector3(7.96, 3.58, 0), Color(1.0, 0.74, 0.42, 0.85), 2.6)
	# нижний прожектор на кабине над буферным брусом
	MeshKit.box(parent, Vector3(0.16, 0.24, 0.24), Vector3(7.68, 1.62, 0.75), c(Color(0.10, 0.10, 0.11)))
	MeshKit.sphere(parent, 0.09, Vector3(7.78, 1.62, 0.75), MatLib.unlit_color(Color(1.0, 0.8, 0.55), 1.8))
	MeshKit.make_halo(parent, Vector3(7.90, 1.62, 0.75), Color(1.0, 0.7, 0.4, 0.6), 1.5)


static func add_freight_wagon(parent: Node3D, variant: int, length: float = 12.0) -> void:
	var palette := [Color(0.20, 0.145, 0.10), Color(0.14, 0.15, 0.155), Color(0.16, 0.155, 0.10), Color(0.18, 0.12, 0.095)]
	var body := c(palette[variant % palette.size()])
	var body_dark := c(palette[variant % palette.size()].darkened(0.35))
	var black := c(Color(0.035, 0.038, 0.045))
	var snow := m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	MeshKit.box(parent, Vector3(length - 0.4, 0.32, 2.85), Vector3(0, 1.12, 0), black)
	MeshKit.box(parent, Vector3(length - 0.7, 2.5, 2.72), Vector3(0, 2.52, 0), body)
	# вертикальные рёбра жёсткости
	var ribs := 6
	for i in ribs:
		var rx := -length * 0.36 + float(i) * (length * 0.72 / float(ribs - 1))
		for sz in [-1.385, 1.385]:
			MeshKit.box(parent, Vector3(0.09, 2.45, 0.06), Vector3(rx, 2.52, sz), body_dark)
	# дверь-створка посередине
	MeshKit.box(parent, Vector3(2.1, 2.2, 0.05), Vector3(0.0, 2.48, 1.38), body_dark)
	MeshKit.box(parent, Vector3(2.1, 2.2, 0.05), Vector3(0.0, 2.48, -1.38), body_dark)
	# снег на крыше
	MeshKit.box(parent, Vector3(length - 0.6, 0.15, 2.78), Vector3(0, 3.83, 0), snow)
	# тележки
	for bx in [-length * 0.32, length * 0.32]:
		MeshKit.box(parent, Vector3(2.5, 0.6, 2.5), Vector3(bx, 0.72, 0), black)
		for wz in [-1.22, 1.22]:
			MeshKit.cyl(parent, 0.46, 0.46, 0.14, Vector3(bx - 0.7, 0.47, wz), black, Vector3(PI * 0.5, 0, 0), 8)
			MeshKit.cyl(parent, 0.46, 0.46, 0.14, Vector3(bx + 0.7, 0.47, wz), black, Vector3(PI * 0.5, 0, 0), 8)


static func add_passenger_wagon(parent: Node3D, length: float = 14.0) -> void:
	var body := c(Color(0.075, 0.125, 0.105))
	var body_dark := c(Color(0.05, 0.08, 0.07))
	var black := c(Color(0.035, 0.038, 0.045))
	var snow := m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	MeshKit.box(parent, Vector3(length - 0.4, 0.30, 2.85), Vector3(0, 1.10, 0), black)
	MeshKit.box(parent, Vector3(length - 0.7, 2.72, 2.84), Vector3(0, 2.52, 0), body)
	MeshKit.box(parent, Vector3(length - 0.68, 0.16, 2.86), Vector3(0, 1.35, 0), body_dark)
	# окна вдоль обоих бортов: часть тёплые, часть тёмные
	var win_count := 8
	var spacing := (length - 2.4) / float(win_count)
	for side in [-1.0, 1.0]:
		var fside: float = float(side)
		var rot_y: float = 0.0 if fside > 0.0 else PI
		var zface: float = fside * 1.435
		for i in win_count:
			var wx: float = -length * 0.5 + 1.2 + (float(i) + 0.5) * spacing
			var lit_window := (i * 3 + (0 if fside > 0.0 else 2)) % 4 != 1
			if lit_window:
				var wtex := "window_warm_1.png" if (i + (1 if fside > 0.0 else 0)) % 2 == 0 else "window_warm_2.png"
				MeshKit.quad(parent, Vector2(1.02, 0.74), Vector3(wx, 2.92, zface), MatLib.unlit_tex(wtex, 0.85, {"color": Color(1.0, 0.88, 0.7)}), Vector3(0, rot_y, 0))
			else:
				MeshKit.box(parent, Vector3(1.0, 0.72, 0.06), Vector3(wx, 2.92, zface - fside * 0.02), c(Color(0.03, 0.045, 0.06)))
	# крыша со снегом и «грибки» вентиляции
	MeshKit.box(parent, Vector3(length - 0.5, 0.22, 2.82), Vector3(0, 3.98, 0), body_dark)
	MeshKit.box(parent, Vector3(length - 0.6, 0.16, 2.76), Vector3(0, 4.14, 0), snow)
	for vx in [-3.6, -1.2, 1.2, 3.6]:
		MeshKit.box(parent, Vector3(0.5, 0.22, 0.5), Vector3(vx, 4.28, 0), body_dark)
	# тележки
	for bx in [-length * 0.32, length * 0.32]:
		MeshKit.box(parent, Vector3(2.7, 0.6, 2.5), Vector3(bx, 0.72, 0), black)
		for wz in [-1.2, 1.2]:
			for wx in [-0.8, 0.8]:
				MeshKit.cyl(parent, 0.46, 0.46, 0.14, Vector3(bx + wx, 0.47, wz), black, Vector3(PI * 0.5, 0, 0), 8)
