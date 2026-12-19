class_name DriverBody
extends Node3D
## Тело водителя в кабине «буханки»: сидит за рулём (виден при взгляде вниз и снаружи
## через стёкла), кисти прикреплены к ободу руля и вращаются вместе с ним, правая рука
## переключает передачу рычагом КПП, ноги нажимают педали (сцепление/тормоз/газ).
## Собирается процедурно в духе PS1; анимация — двухзвенный IK рук и ног плюс
## таймлайн переключения передачи (дотянуться → перевести рычаг → вернуть руку).
## Локоть и предплечье обходят рычаги КПП: если рука задевает шар рычага, локоть
## доворачивается вокруг оси плечо–запястье (рычаг КПП сдвинут чуть правее, в связку
## с раздаткой и третьим рычагом, чтобы рука проходила мимо).

# --- посадка (координаты салона «буханки»)
const HIP_POS := Vector3(-0.44, 1.00, -0.47)
const TORSO_LEAN := -0.60           # наклон корпуса к рулю, рад (отрицательный — вперёд)
const PELVIS_POS := Vector3(-0.44, 1.045, -0.49)
const SHOULDER_L := Vector3(-0.20, 0.315, -0.01)    # в локальных координатах торса
const SHOULDER_R := Vector3(0.20, 0.315, -0.01)
const HIP_L := Vector3(-0.54, 1.035, -0.505)        # тазобедренные суставы
const HIP_R := Vector3(-0.34, 1.035, -0.505)

const ARM_UPPER := 0.35
const ARM_FORE := 0.35
const THIGH_LEN := 0.43
const SHIN_LEN := 0.42
const CUFF_BASE := 0.046

# --- точки хвата на ободе (в локальных координатах _steer_spin; обод R=0.195):
#     левая кисть «на половине десятого», правая — «на половине третьего»
const HAND_ANCHOR_L := Vector3(-0.188, 0.014, -0.051)
const HAND_ANCHOR_R := Vector3(0.188, 0.014, -0.051)
const HAND_IN_L := Vector3(0.965, 0.0, 0.262)       # направление на центр руля (в плоскости обода)
const HAND_IN_R := Vector3(-0.965, 0.0, 0.262)
# запястье в локальных координатах кисти: на руле — у начала краги, на шаре рычага —
# у внешнего края краги, чтобы рукав не наезжал на шар и другие рычаги
const WRIST_WHEEL := Vector3(0.0, 0.032, -0.062)
const WRIST_KNOB := Vector3(0.0, 0.032, -0.100)

# --- рычаги: шар КПП (в локальных координатах _gear_pivot) и неподвижные шары раздатки/третьего рычага
const KNOB_LOCAL := Vector3(-0.0109, 0.3073, 0.2317)
const GEAR_KNOB_R := 0.027
const TRANSFER_KNOB_POS := Vector3(0.0315, 1.0523, -1.2380)
const TRANSFER_KNOB_R := 0.022
const THIRD_KNOB_POS := Vector3(0.0874, 1.0645, -1.1982)
const THIRD_KNOB_R := 0.019

# --- желаемые направления локтей и обход рычагов поворотом локтя вокруг оси плечо–запястье
const POLE_L := Vector3(-0.30, -1.0, 0.25)
const POLE_R_REST := Vector3(0.42, -1.0, 0.20)
const POLE_R_SHIFT := Vector3(0.65, -0.40, 0.35)
const SWIVEL_STEPS := 32
const SWIVEL_GOAL := 0.014
const CUFF_GAP := 0.042        # манжета идёт от запястья назад вдоль предплечья
const ARM_CLEAR_R := 0.047     # полуширина рукава с запасом (верх 0.090, предплечье 0.084)
const ELBOW_CLEAR_R := 0.054   # сфера локтя (0.050) с запасом
const CUFF_CLEAR_R := 0.048    # полуширина манжеты (0.090) с запасом

# --- педали: ось вращения в покое и ход нажатия (см. van.gd/_make_pedal и _process)
const PEDAL_REST := 0.18
const PEDAL_CLUTCH_TRAVEL := 0.36
const PEDAL_BRAKE_TRAVEL := 0.32
const PEDAL_GAS_TRAVEL := 0.30
const PEDAL_CONTACT_LOCAL := Vector3(0.0, -0.112, 0.030)  # точка касания площадки педали
const BALL_LOCAL := Vector3(0.0, -0.055, -0.13)           # подушечка стопы в локальных координатах ступни
const FOOT_PITCH_REST := 0.24                             # носок вверх, пятка на полу

# --- фазы переключения передачи (сек)
const SHIFT_REACH_END := 0.20
const SHIFT_THROW_START := 0.18
const SHIFT_THROW_END := 0.44
const SHIFT_BACK_START := 0.46
const SHIFT_BACK_END := 0.70

# --- ссылки на органы управления фургона (задаются в setup)
var _steer_outer: Node3D
var _steer_spin: Node3D
var _gear_pivot: Node3D
var _pedal_clutch: Node3D
var _pedal_brake: Node3D
var _pedal_gas: Node3D

# --- узлы тела (индекс 0 — левая сторона, 1 — правая)
var _torso: Node3D
var _head: Node3D
var _arm_upper: Array[Node3D] = []
var _arm_fore: Array[Node3D] = []
var _elbow: Array[Node3D] = []
var _cuff: Array[Node3D] = []
var _hand: Array[Node3D] = []
var _thigh: Array[Node3D] = []
var _shin: Array[Node3D] = []
var _knee: Array[Node3D] = []
var _foot: Array[Node3D] = []

# --- состояние анимации
var _first_person := true
var _valid := false
var _shift_active := false
var _shift_t := 0.0
var _shift_new_gear := 0
var _lever_from := Vector2.ZERO
var _lever_to := Vector2.ZERO
var _foot_brake_k := 0.0
var _torso_lean := TORSO_LEAN
var _torso_roll := 0.0
var _r_hand_off := 0.0                      # 0 — правая кисть на руле, 1 — на шаре рычага КПП
var _swivel: Array[float] = [0.0, 0.0]      # доворот локтя вокруг оси плечо–запястье (рад)
var _last_clear: Array[float] = [1.0, 1.0]  # запас до препятствий для текущей позы рук (для тестов)


# ================================================================ СБОРКА
func setup(steer_outer: Node3D, steer_spin: Node3D, gear_pivot: Node3D,
		pedal_clutch: Node3D, pedal_brake: Node3D, pedal_gas: Node3D) -> void:
	_steer_outer = steer_outer
	_steer_spin = steer_spin
	_gear_pivot = gear_pivot
	_pedal_clutch = pedal_clutch
	_pedal_brake = pedal_brake
	_pedal_gas = pedal_gas
	if _valid:
		return
	_valid = true
	_build()
	_update_pose(0.0, 0.0, 0)


func set_first_person(active: bool) -> void:
	## В виде от первого лица собственная голова не рисуется (камера на её месте),
	## снаружи (меню, внешние планы) видна целиком.
	_first_person = active
	if _head != null:
		_head.visible = not active


func _build() -> void:
	var jacket := Models.c(Color(0.095, 0.112, 0.145))
	var jacket_dark := Models.c(Color(0.06, 0.07, 0.09))
	var trousers := Models.c(Color(0.105, 0.125, 0.165))
	var boots := Models.c(Color(0.20, 0.13, 0.085))
	var sole := Models.c(Color(0.085, 0.065, 0.05))
	var glove := Models.c(Color(0.205, 0.148, 0.10))
	var glove_dark := Models.c(Color(0.125, 0.09, 0.065))
	var cuff_mat := Models.c(Color(0.07, 0.082, 0.105))
	var skin := Models.c(Color(0.50, 0.37, 0.285))
	var hair := Models.c(Color(0.09, 0.075, 0.06))
	var hat := Models.c(Color(0.12, 0.105, 0.095))
	var hat_band := Models.c(Color(0.18, 0.16, 0.14))
	var scarf := Models.c(Color(0.34, 0.105, 0.08))
	var eye_dark := Models.c(Color(0.035, 0.03, 0.03))

	# --- таз на подушке сиденья
	MeshKit.box(self, Vector3(0.35, 0.16, 0.30), PELVIS_POS, trousers)

	# --- корпус: куртка, воротник, шарф; наклоняется вперёд к рулю
	_torso = Node3D.new()
	_torso.name = "Torso"
	_torso.transform = Transform3D(Basis.from_euler(Vector3(TORSO_LEAN, 0.0, 0.0)), HIP_POS)
	add_child(_torso)
	MeshKit.box(_torso, Vector3(0.40, 0.22, 0.28), Vector3(0.0, 0.07, 0.0), jacket)          # низ куртки
	MeshKit.box(_torso, Vector3(0.42, 0.24, 0.265), Vector3(0.0, 0.235, 0.0), jacket)        # грудь
	MeshKit.box(_torso, Vector3(0.43, 0.055, 0.29), Vector3(0.0, -0.01, 0.0), jacket_dark)  # пояс-резинка
	MeshKit.box(_torso, Vector3(0.035, 0.38, 0.02), Vector3(0.0, 0.165, -0.138), jacket_dark) # планка-молния
	for sx in [-1.0, 1.0]:
		var fsx: float = float(sx)
		MeshKit.box(_torso, Vector3(0.095, 0.075, 0.016), Vector3(fsx * 0.12, 0.18, -0.137), jacket_dark)
		MeshKit.box(_torso, Vector3(0.095, 0.02, 0.02), Vector3(fsx * 0.12, 0.218, -0.138), jacket_dark)
	# плечевые суставы (скругления куртки)
	for sx in [-1.0, 1.0]:
		var fsx2: float = float(sx)
		var sh_pos := SHOULDER_R if fsx2 > 0.0 else SHOULDER_L
		MeshKit.sphere(_torso, 0.062, sh_pos, jacket, 8, 5)
	# воротник и шарф (ниже уровня глаз, чтобы не мешали обзору из кабины)
	MeshKit.box(_torso, Vector3(0.24, 0.055, 0.22), Vector3(0.0, 0.36, 0.0), jacket_dark)
	MeshKit.box(_torso, Vector3(0.27, 0.06, 0.245), Vector3(0.0, 0.375, 0.0), scarf)
	MeshKit.box(_torso, Vector3(0.06, 0.15, 0.026), Vector3(0.085, 0.30, -0.144), scarf, Vector3(0.0, 0.0, 0.06))
	MeshKit.box(_torso, Vector3(0.06, 0.085, 0.026), Vector3(0.10, 0.20, -0.146), scarf, Vector3(0.08, 0.0, 0.10))

	# --- голова (в виде от первого лица скрыта)
	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, 0.40, 0.0)
	_torso.add_child(_head)
	MeshKit.box(_head, Vector3(0.12, 0.09, 0.12), Vector3(0.0, 0.0, 0.0), skin)            # шея
	MeshKit.box(_head, Vector3(0.22, 0.235, 0.23), Vector3(0.0, 0.13, 0.0), skin)           # голова
	MeshKit.box(_head, Vector3(0.03, 0.055, 0.045), Vector3(-0.118, 0.13, 0.01), skin)      # уши
	MeshKit.box(_head, Vector3(0.03, 0.055, 0.045), Vector3(0.118, 0.13, 0.01), skin)
	MeshKit.box(_head, Vector3(0.042, 0.058, 0.05), Vector3(0.0, 0.12, -0.132), skin)       # нос
	MeshKit.box(_head, Vector3(0.036, 0.022, 0.014), Vector3(-0.053, 0.16, -0.118), eye_dark)
	MeshKit.box(_head, Vector3(0.036, 0.022, 0.014), Vector3(0.053, 0.16, -0.118), eye_dark)
	MeshKit.box(_head, Vector3(0.052, 0.015, 0.016), Vector3(-0.053, 0.19, -0.12), hair)
	MeshKit.box(_head, Vector3(0.052, 0.015, 0.016), Vector3(0.053, 0.19, -0.12), hair)
	MeshKit.box(_head, Vector3(0.25, 0.11, 0.255), Vector3(0.0, 0.278, 0.005), hat)          # вязаная шапка
	MeshKit.box(_head, Vector3(0.265, 0.05, 0.27), Vector3(0.0, 0.222, 0.005), hat_band)     # отворот шапки

	# --- руки: сегменты + кисти в перчатках (позиционируются IK каждый кадр)
	for i in 2:
		_arm_upper.append(_make_limb(0.090, 0.090, jacket, 1.0))
		_arm_fore.append(_make_limb(0.084, 0.084, jacket, 1.0))
		_elbow.append(_make_joint(0.050, jacket_dark))
		_cuff.append(_make_limb(0.090, 0.090, cuff_mat, CUFF_BASE))
		_hand.append(_make_hand(float(i) * 2.0 - 1.0, glove, glove_dark))

	# --- ноги: бёдра/голени + колени + ботинки (позиционируются IK каждый кадр)
	for i in 2:
		_thigh.append(_make_limb(0.145, 0.16, trousers, 1.0))
		_shin.append(_make_limb(0.12, 0.13, trousers, 1.0))
		_knee.append(_make_joint(0.066, trousers))
		_foot.append(_make_foot(boots, sole))


func _make_limb(px: float, pz: float, mat: Material, height: float) -> Node3D:
	## Сегмент конечности: бокс вдоль локальной +Y от 0 до height, растягивается по Y.
	var n := Node3D.new()
	add_child(n)
	MeshKit.box(n, Vector3(px, height, pz), Vector3(0.0, height * 0.5, 0.0), mat)
	return n


func _make_joint(radius: float, mat: Material) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	MeshKit.sphere(n, radius, Vector3.ZERO, mat, 8, 5)
	return n


func _make_hand(side: float, glove: Material, glove_dark: Material) -> Node3D:
	## Кисть в перчатке. Origin — центр обода/шара; +Y — к водителю (тыльная сторона),
	## +Z — к центру руля (пальцы загибаются вокруг обода), −Z — запястье и крага.
	var n := Node3D.new()
	add_child(n)
	MeshKit.box(n, Vector3(0.082, 0.086, 0.084), Vector3(0.0, 0.002, 0.004), glove)        # сжатый кулак вокруг обода/шара
	MeshKit.box(n, Vector3(0.086, 0.026, 0.088), Vector3(0.0, 0.050, 0.004), glove)        # тыльная сторона кисти
	MeshKit.box(n, Vector3(0.080, 0.062, 0.030), Vector3(0.0, 0.020, 0.058), glove_dark)   # согнутые пальцы
	MeshKit.box(n, Vector3(0.088, 0.010, 0.028), Vector3(0.0, 0.066, 0.0), glove_dark)     # строчка на сгибе
	MeshKit.box(n, Vector3(0.026, 0.046, 0.056), Vector3(-side * 0.050, 0.028, 0.036), glove)  # большой палец
	MeshKit.box(n, Vector3(0.086, 0.052, 0.056), Vector3(0.0, 0.034, -0.070), glove_dark)  # крага у запястья
	return n


func _make_foot(boot_mat: Material, sole_mat: Material) -> Node3D:
	## Ботинок: origin — щиколотка, носки смотрят в локальную -Z, подошва снизу.
	var n := Node3D.new()
	add_child(n)
	MeshKit.box(n, Vector3(0.105, 0.085, 0.25), Vector3(0.0, -0.045, -0.055), boot_mat)
	MeshKit.box(n, Vector3(0.113, 0.026, 0.268), Vector3(0.0, -0.094, -0.055), sole_mat)
	MeshKit.box(n, Vector3(0.10, 0.115, 0.115), Vector3(0.0, 0.02, 0.012), boot_mat)
	MeshKit.box(n, Vector3(0.108, 0.055, 0.05), Vector3(0.0, -0.048, -0.168), sole_mat)
	return n


# ================================================================ АНИМАЦИЯ
func play_gear_shift(new_gear: int) -> void:
	## Запустить анимацию переключения: правая рука уходит с руля на рычаг КПП,
	## переводит его в положение новой передачи и возвращается на обод.
	if not _valid or _gear_pivot == null:
		return
	_lever_from = Vector2(_gear_pivot.rotation.x, _gear_pivot.rotation.z)
	_lever_to = _gear_rotation(new_gear)
	_shift_new_gear = new_gear
	_shift_t = 0.0
	_shift_active = true


func update_driver(delta: float, steer: float, gear_now: int) -> void:
	if not _valid:
		return
	_update_pose(delta, steer, gear_now)


func _update_pose(delta: float, steer: float, gear_now: int) -> void:
	var k_body := 1.0 - exp(-6.0 * delta) if delta > 0.0 else 1.0
	var clutch_k := _pedal_press(_pedal_clutch, PEDAL_CLUTCH_TRAVEL)
	var brake_k := _pedal_press(_pedal_brake, PEDAL_BRAKE_TRAVEL)
	var gas_k := _pedal_press(_pedal_gas, PEDAL_GAS_TRAVEL)
	var steer_n := clampf(steer / 0.38, -1.0, 1.0)

	# --- корпус: лёгкий наклон вперёд при торможении, назад при разгоне, крен в повороте
	_torso_lean = lerpf(_torso_lean, TORSO_LEAN + 0.014 * gas_k - 0.026 * brake_k, k_body)
	_torso_roll = lerpf(_torso_roll, -0.04 * steer_n, k_body)
	_torso.transform = Transform3D(Basis.from_euler(Vector3(_torso_lean, 0.0, _torso_roll)), HIP_POS)
	_head.visible = not _first_person

	# --- кисти на ободе: жёстко прикреплены к _steer_spin и вращаются вместе с рулём
	var wheel_xf := _steer_outer.transform * _steer_spin.transform
	var hand_w_l := wheel_xf * Transform3D(_hand_basis(HAND_IN_L), HAND_ANCHOR_L)
	var hand_w_r := wheel_xf * Transform3D(_hand_basis(HAND_IN_R), HAND_ANCHOR_R)

	# --- рычаг КПП и правая рука: анимация переключения
	var hand_r := hand_w_r
	var hand_off := 0.0
	if _shift_active and gear_now != _shift_new_gear:
		_shift_active = false   # передачу сбросили извне (рестарт/отладка)
	if _shift_active:
		_shift_t += delta
		var t := _shift_t
		if t >= SHIFT_BACK_END:
			_shift_active = false
			_set_lever(_lever_to)
		else:
			if t <= SHIFT_THROW_START:
				_set_lever(_lever_from)
			elif t < SHIFT_THROW_END:
				_set_lever(_lever_from.lerp(_lever_to, smoothstep(SHIFT_THROW_START, SHIFT_THROW_END, t)))
			else:
				_set_lever(_lever_to)
			var knob_xf := _knob_transform()
			var blend := 0.0
			if t < SHIFT_REACH_END:
				blend = smoothstep(0.0, SHIFT_REACH_END, t)
			elif t <= SHIFT_BACK_START:
				blend = 1.0
			else:
				blend = 1.0 - smoothstep(SHIFT_BACK_START, SHIFT_BACK_END, t)
			hand_off = blend
			var b := hand_w_r.basis.orthonormalized().slerp(knob_xf.basis.orthonormalized(), blend)
			var p := hand_w_r.origin.lerp(knob_xf.origin, blend)
			p += Vector3(0.04, 0.06, 0.02) * sin(PI * blend)   # дуга при переносе руки
			hand_r = Transform3D(b, p)
	else:
		# без анимации рычаг плавно догоняет текущую передачу
		var target := _gear_rotation(gear_now)
		var cur := Vector2(_gear_pivot.rotation.x, _gear_pivot.rotation.z)
		var k := 1.0 - exp(-12.0 * delta) if delta > 0.0 else 1.0
		_lever_from = target
		_lever_to = target
		_set_lever(cur.lerp(target, k))
	_r_hand_off = hand_off

	_hand[0].transform = hand_w_l
	_hand[1].transform = hand_r

	# --- ноги: левая на сцеплении, правая на газе (при торможении переходит на тормоз)
	var k_foot := 1.0 - exp(-14.0 * delta) if delta > 0.0 else 1.0
	_foot_brake_k = lerpf(_foot_brake_k, 1.0 if brake_k > 0.03 else 0.0, k_foot)
	var b := _foot_brake_k
	var contact_gas := _pedal_contact(_pedal_gas)
	var contact_brake := _pedal_contact(_pedal_brake)
	var contact_r := contact_gas.lerp(contact_brake, b)
	var phi_r := lerpf(FOOT_PITCH_REST - 0.11 * gas_k, FOOT_PITCH_REST - 0.11 * brake_k, b)
	_update_leg(0, HIP_L, _pedal_contact(_pedal_clutch), FOOT_PITCH_REST - 0.11 * clutch_k, Vector3(-0.34, 1.0, -0.15))
	_update_leg(1, HIP_R, contact_r, phi_r, Vector3(0.38, 1.0, -0.15))

	# --- руки: плечо → локоть → запястье (IK), локоть вниз-наружу и обходит рычаги/кожух/колено
	var torso_xf := _torso.transform
	var wrist_l := WRIST_WHEEL
	var wrist_r := WRIST_WHEEL.lerp(WRIST_KNOB, _r_hand_off)
	_update_arm(0, torso_xf * SHOULDER_L, hand_w_l, POLE_L, wrist_l, delta)
	_update_arm(1, torso_xf * SHOULDER_R, hand_r, POLE_R_REST.lerp(POLE_R_SHIFT, _r_hand_off), wrist_r, delta)


func _update_leg(i: int, hip: Vector3, contact: Vector3, phi: float, pole: Vector3) -> void:
	var fb := Basis(Vector3.RIGHT, phi)
	var ankle := contact - fb * BALL_LOCAL
	_foot[i].transform = Transform3D(fb, ankle)
	var knee: Vector3 = _solve_two_bone(hip, ankle, THIGH_LEN, SHIN_LEN, pole)
	_place_limb(_thigh[i], hip, knee, 1.0, 1.2)
	_place_limb(_shin[i], knee, ankle, 1.0, 1.2)
	_knee[i].position = knee


func _update_arm(i: int, shoulder: Vector3, hand_xf: Transform3D, pole_pref: Vector3, wrist_local: Vector3, delta: float) -> void:
	var wrist := hand_xf * wrist_local
	var dv := wrist - shoulder
	var d := dv.length()
	var u := dv / maxf(d, 0.0001)
	var dc := clampf(d, 0.01, ARM_UPPER + ARM_FORE - 0.001)
	var a := (ARM_UPPER * ARM_UPPER - ARM_FORE * ARM_FORE + dc * dc) / (2.0 * dc)
	var h := sqrt(maxf(ARM_UPPER * ARM_UPPER - a * a, 0.0))
	var p0 := pole_pref - u * pole_pref.dot(u)
	if p0.length_squared() < 1e-6:
		p0 = Vector3(1.0, 0.0, 0.0) - u * u.x
	p0 = p0.normalized()
	var q0 := u.cross(p0).normalized()
	var base := shoulder + u * a
	var gear_knob := _gear_pivot.transform * KNOB_LOCAL

	# ---- обход рычагов: доворачиваем локоть вокруг оси плечо–запястье, если рука задевает шары
	var cur := _swivel[i]
	var e_cur := base + (p0 * cos(cur) + q0 * sin(cur)) * h
	var c_cur := _arm_clearance(shoulder, e_cur, wrist, gear_knob)
	var target := cur
	if absf(cur) < 0.0005:
		if c_cur < SWIVEL_GOAL:
			target = _find_swivel_target(base, p0, q0, h, shoulder, wrist, gear_knob, cur)
	else:
		var c_pref := _arm_clearance(shoulder, base + p0 * h, wrist, gear_knob)
		if c_pref >= SWIVEL_GOAL + 0.002:
			target = 0.0            # предпочтительная поза снова свободна — возвращаем локоть
		elif c_cur < SWIVEL_GOAL:
			target = _find_swivel_target(base, p0, q0, h, shoulder, wrist, gear_knob, cur)
	if delta <= 0.0:
		_swivel[i] = target
	else:
		# Плавно доворачиваем локоть к цели; но если промежуточное положение задевает
		# рычаг — сразу переводим в свободное (target), без «прохода сквозь» рычаг.
		var diff := angle_difference(_swivel[i], target)
		var cand := wrapf(_swivel[i] + clampf(diff, -12.0 * delta, 12.0 * delta), -PI, PI)
		var e_cand := base + (p0 * cos(cand) + q0 * sin(cand)) * h
		var c_cand := _arm_clearance(shoulder, e_cand, wrist, gear_knob)
		_swivel[i] = cand if c_cand >= 0.010 else target
	var phi := _swivel[i]
	var elbow: Vector3 = base + (p0 * cos(phi) + q0 * sin(phi)) * h
	_last_clear[i] = _arm_clearance(shoulder, elbow, wrist, gear_knob)

	# ---- сегменты руки
	_place_limb(_arm_upper[i], shoulder, elbow, 1.0, 1.3)
	_place_limb(_arm_fore[i], elbow, wrist, 1.0, 1.3)
	_elbow[i].position = elbow
	var fd := wrist - elbow
	var fl := fd.length()
	if fl > 0.0001:
		var dir := fd / fl
		_place_limb(_cuff[i], wrist - dir * CUFF_GAP, wrist + dir * 0.004, CUFF_BASE, 1.4)


func _find_swivel_target(base: Vector3, p0: Vector3, q0: Vector3, h: float, shoulder: Vector3, wrist: Vector3, gear_knob: Vector3, cur: float) -> float:
	## Ближайший к текущему угол доворота локтя, при котором рука не задевает рычаги;
	## если свободного положения нет — угол с максимальным запасом.
	var best_feas_dist := 1e9
	var target := cur
	var found := false
	var max_c := -1e9
	var max_phi := cur
	for k in SWIVEL_STEPS:
		var phi := TAU * float(k) / float(SWIVEL_STEPS)
		var e := base + (p0 * cos(phi) + q0 * sin(phi)) * h
		var c := _arm_clearance(shoulder, e, wrist, gear_knob)
		if c > max_c:
			max_c = c
			max_phi = phi
		if c >= SWIVEL_GOAL:
			var diff := absf(angle_difference(cur, phi))
			if diff < best_feas_dist:
				best_feas_dist = diff
				target = phi
				found = true
	return target if found else max_phi


func _arm_clearance(s: Vector3, e: Vector3, w: Vector3, gear_knob: Vector3) -> float:
	## Минимальный зазор (м) от сегментов руки (верх, предплечье, манжета, локоть) до шаров
	## рычагов: КПП (в текущем положении), раздатки и третьего. Отрицательное значение —
	## пересечение. Радиусы сегментов чуть больше реальных полуширин.
	var fd := w - e
	var fl := fd.length()
	var dir := fd / fl if fl > 0.0001 else Vector3(0.0, 0.0, -1.0)
	var c0 := w - dir * CUFF_GAP
	var c1 := w + dir * 0.004
	var best := 1e9
	# шары рычагов
	var k1 := _seg_point_dist(s, e, gear_knob) - ARM_CLEAR_R - GEAR_KNOB_R
	var k2 := _seg_point_dist(e, w, gear_knob) - ARM_CLEAR_R - GEAR_KNOB_R
	var k3 := _seg_point_dist(c0, c1, gear_knob) - CUFF_CLEAR_R - GEAR_KNOB_R
	var k4 := gear_knob.distance_to(e) - ELBOW_CLEAR_R - GEAR_KNOB_R
	best = minf(best, minf(minf(k1, k2), minf(k3, k4)))
	best = minf(best, _knob_clear(s, e, w, c0, c1, TRANSFER_KNOB_POS, TRANSFER_KNOB_R))
	best = minf(best, _knob_clear(s, e, w, c0, c1, THIRD_KNOB_POS, THIRD_KNOB_R))
	return best


func _knob_clear(s: Vector3, e: Vector3, w: Vector3, c0: Vector3, c1: Vector3, kp: Vector3, kr: float) -> float:
	var best := _seg_point_dist(s, e, kp) - ARM_CLEAR_R - kr
	best = minf(best, _seg_point_dist(e, w, kp) - ARM_CLEAR_R - kr)
	best = minf(best, _seg_point_dist(c0, c1, kp) - CUFF_CLEAR_R - kr)
	best = minf(best, kp.distance_to(e) - ELBOW_CLEAR_R - kr)
	return best


func _seg_point_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-9:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# ================================================================ УТИЛИТЫ
func _solve_two_bone(root_pos: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	## Двухзвенный IK: возвращает положение локтя/колена. Если цель дальше суммы
	## звеньев, конечность выпрямляется в сторону цели (сегменты слегка растягиваются).
	var d_vec := target - root_pos
	var d := d_vec.length()
	if d < 0.0001:
		return root_pos + Vector3(0.0, -l1, 0.0)
	var u := d_vec / d
	var dc := clampf(d, absf(l1 - l2) + 0.01, l1 + l2 - 0.001)
	var a := (l1 * l1 - l2 * l2 + dc * dc) / (2.0 * dc)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var p := pole - u * pole.dot(u)
	if p.length_squared() < 1e-6:
		p = Vector3.DOWN - u * Vector3.DOWN.dot(u)
		if p.length_squared() < 1e-6:
			p = Vector3(0.0, 0.0, -1.0)
	p = p.normalized()
	return root_pos + u * a + p * h


func _place_limb(node: Node3D, a: Vector3, b: Vector3, base_len: float, max_stretch: float = 1.5) -> void:
	## Поставить сегмент-бокс от точки a к точке b: локальная +Y смотрит вдоль кости,
	## длина масштабируется по Y.
	var d := b - a
	var l := d.length()
	if l < 0.0001:
		return
	var y := d / l
	var hint := Vector3(1.0, 0.0, 0.0)
	if absf(hint.dot(y)) > 0.95:
		hint = Vector3(0.0, 0.0, -1.0)
	var x := hint.cross(y).normalized()
	var z := x.cross(y)
	var sy := clampf(l / base_len, 0.05, max_stretch)
	node.transform = Transform3D(Basis(x, y, z), a).scaled_local(Vector3(1.0, sy, 1.0))


func _hand_basis(inward: Vector3) -> Basis:
	## Базис кисти на ободе: Y — нормаль руля (к водителю), Z — к центру руля.
	var z := Vector3(inward.x, 0.0, inward.z).normalized()
	var y := Vector3.UP
	var x := y.cross(z)
	return Basis(x, y, z)


func _knob_transform() -> Transform3D:
	## Кисть на шаре рычага КПП: origin — центр шара, ладонь сверху, пальцы обхватывают
	## шар спереди-снизу, запястье и рукав уходят назад-вверх к водителю.
	var pos := _gear_pivot.transform * KNOB_LOCAL
	var ky := Vector3(0.0, 0.819, -0.574).normalized()
	var kz := Vector3(0.0, -0.574, -0.819)
	var kx := ky.cross(kz)
	return Transform3D(Basis(kx, ky, kz), pos)


func _gear_rotation(g: int) -> Vector2:
	## Целевой наклон рычага КПП (rotation.x, rotation.z) — как в схеме передач.
	match g:
		1:
			return Vector2(-0.10, 0.085)
		2:
			return Vector2(-0.10, -0.085)
		3:
			return Vector2(0.075, 0.085)
		4:
			return Vector2(0.075, -0.085)
		-1:
			return Vector2(0.06, -0.15)
	return Vector2.ZERO


func _set_lever(v: Vector2) -> void:
	_gear_pivot.rotation.x = v.x
	_gear_pivot.rotation.z = v.y


func _pedal_press(pedal: Node3D, travel: float) -> float:
	return clampf((pedal.rotation.x - PEDAL_REST) / travel, 0.0, 1.0)


func _pedal_contact(pedal: Node3D) -> Vector3:
	return pedal.transform * PEDAL_CONTACT_LOCAL


func debug_state() -> Dictionary:
	return {
		"shift_active": _shift_active,
		"shift_t": _shift_t,
		"hand_l": _hand[0].transform,
		"hand_r": _hand[1].transform,
		"knob": _knob_transform(),
		"foot_l": _foot[0].transform,
		"foot_r": _foot[1].transform,
		"head_visible": _head.visible,
		"arm_stretch_r": _arm_fore[1].scale.y / ARM_FORE,
		"lever_clear_r": _last_clear[1],
		"lever_clear_l": _last_clear[0],
		"swivel_r": _swivel[1],
		"swivel_l": _swivel[0],
	}
