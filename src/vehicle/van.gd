class_name Van
extends VehicleBody3D
## Фургон «буханка»: физика VehicleBody3D, кабина от первого лица, фары,
## приборная панель, звук двигателя. Перед машины — локальная -Z.
## Силовая установка (двигатель, сцепление, КПП, стартер, тяга и тормоз) —
## в VanPowertrain, звук — в VanAudio; здесь кузов и визуал, органы управления,
## свет, дворники, дверь и водитель.

signal engine_started
signal engine_stopped
signal engine_stalled
signal warning(text: String)
signal gear_changed(gear: int)
signal clutch_changed(pressed: bool)
signal lights_changed(mode)

const VanBodyScript := preload("res://src/vehicle/van_body.gd")
const VanInteriorScript := preload("res://src/vehicle/van_interior.gd")
const DEFAULT_SPEC := preload("res://src/vehicle/specs/uaz_3741_base.tres")

const WHEEL_RADIUS := 0.36
const WHEEL_ATTACH_Y := 0.55
const TRACK_X := 0.84
const FRONT_Z := -1.28
const REAR_Z := 1.32

const REST_OFFSET := 0.052

# --- камера и обзор из кабины
const CAM_EYE := Vector3(-0.40, 1.50, -0.76)
const CAM_BASE_PITCH := -0.15
const CAM_PITCH_MIN := -0.70
const CAM_PITCH_MAX := 0.38
const CAM_YAW_LIMIT := 1.74
const LOOK_SENS := 0.0022

# --- управление / состояние
var controls_enabled := false
var look_enabled := false
var lights_mode := 0  # 0 — выкл, 1 — ближний, 2 — дальний
var wipers_on := true  # стеклоочистители (R — вкл/выкл)
var odometer: float:
	get: return _state.odometer_m
	set(v): _state.odometer_m = v
var key_state := 0  # 0 — ключи на панели, 1 — взяты, 2 — в замке зажигания
var parking_brake := false     # стояночный тормоз, пока игрок вне машины

# --- техническая спецификация модификации (только данные; в физике пока не используется)
@export var spec: VehicleSpec = DEFAULT_SPEC:
	set(value):
		spec = value if value != null else DEFAULT_SPEC
		if _state != null:
			_state.spec = spec
		if _powertrain != null:
			_powertrain.set_spec(spec)
		if _fuel != null:
			_fuel.setup_spec(spec)
		if _electrical != null:
			_electrical.setup_spec(spec)

# --- силовая установка, состояние, топливо, электрика и звук (отдельные компоненты)
var _state: VehicleState
var _powertrain := VanPowertrain.new()
var _lubrication := VanLubrication.new()
var _fuel := VanFuel.new()
var _electrical := VanElectrical.new()
var _audio: VanAudio

# --- визуальные величины и анимации
var _steer_vis := 0.0
var _wheel_spin := 0.0
var _cam_yaw := 0.0
var _cam_pitch := 0.0
var _wiper_pivots: Array[Node3D] = []
var _wiper_phase := 0.0
var _wiper_k := 0.0
var _freshener_pivot: Node3D
var _shake_t := 0.0

# --- узлы
var cab_camera: Camera3D
var _visual_root: Node3D
var _wheels: Array[VehicleWheel3D] = []
var _wheel_pivots: Array[Node3D] = []
var _wheel_spins: Array[Node3D] = []
var _steer_outer: Node3D
var _steer_spin: Node3D
var _needle: Node3D
var _needle_temp: Node3D
var _oil_lamp_mat: ShaderMaterial
var _oil_lamp_halo: MeshInstance3D
var _oil_lamp_shown := false
var _key_dash: Node3D
var _key_ign: Node3D
var _gear_pivot: Node3D
var _pedal_clutch: Node3D
var _pedal_brake: Node3D
var _pedal_gas: Node3D
var _driver: DriverBody
var _driver_door: Node3D
var _driver_door_holder: Node3D
var _door_open := 0.0          # 0 — дверь закрыта, 1 — открыта
var _door_target := 0.0
var _headlights: Array[SpotLight3D] = []
var _headlight_halos: Array[MeshInstance3D] = []
var _headlight_lens_mat: ShaderMaterial
var _tail_mat: ShaderMaterial
var _cab_light: OmniLight3D
var _cargo_light: OmniLight3D

# --- состояние силовой установки: доступно снаружи как раньше (van.engine_on, van.gear, ...)
var engine_on: bool:
	get: return _powertrain.engine_on
var forward_speed: float:
	get: return _powertrain.forward_speed
var speed_kmh: float:
	get: return _powertrain.speed_kmh
var gear: int:
	get: return _powertrain.gear
var clutch_pressed: bool:
	get: return _powertrain.clutch_pressed
var clutch_engaged: float:
	get: return _powertrain.clutch_engaged
var rpm: float:
	get: return _powertrain.rpm
var coolant_temp: float:
	get: return _powertrain.coolant_temp
var throttle_input: float:
	get: return _powertrain.throttle_input
var brake_input: float:
	get: return _powertrain.brake_input
var steer_input: float:
	get: return _powertrain.steer_input
var handbrake_on: bool:
	get: return _powertrain.handbrake_on
var transfer_mode: String:
	get: return _powertrain.transfer_mode
var choke_on: bool:
	get: return _powertrain.choke_on

# --- состояние системы смазки (VanLubrication)
var oil_level_l: float:
	get: return _lubrication.oil_level_l
	set(v): _lubrication.oil_level_l = v
var oil_level_frac: float:
	get: return _lubrication.oil_level_frac
var oil_pressure_bar: float:
	get: return _lubrication.oil_pressure_bar
var oil_temp_c: float:
	get: return _lubrication.oil_temp_c
var oil_lamp_on: bool:
	get: return _lubrication.low_pressure_lamp
var lubrication_state: int:
	get: return _lubrication.state
var oil_leak_rate: float:
	get: return _lubrication.leak_rate_l_per_s
	set(v): _lubrication.set_leak_rate(v)


func get_lubrication() -> VanLubrication:
	return _lubrication


func get_spec() -> VehicleSpec:
	return spec


func toggle_choke() -> bool:
	## Ручной подсос карбюратора (X): на холодную обогащает смесь и поднимает ХХ,
	## на прогретом двигателе даёт переобогащение и снижает момент.
	_powertrain.choke_on = not _powertrain.choke_on
	warning.emit("Подсос: " + ("включён" if _powertrain.choke_on else "выключен"))
	return _powertrain.choke_on


func cycle_transfer_mode() -> bool:
	## Переключить раздатку по кругу режимов из drive_modes (2H/4H/4L).
	var modes := PackedStringArray(["4H", "4L", "2H"])
	if spec != null and spec.is_known(&"drive_modes") and spec.drive_modes.size() > 0:
		modes = spec.drive_modes
	var idx := modes.find(_powertrain.transfer_mode)
	var next_mode: String = modes[(idx + 1) % modes.size()] if idx >= 0 else modes[0]
	if not _powertrain.set_transfer_mode(next_mode):
		return false
	warning.emit("Раздатка: %s" % next_mode)
	return true


func get_state() -> VehicleState:
	return _state


func get_powertrain() -> VanPowertrain:
	return _powertrain


func get_fuel() -> VanFuel:
	return _fuel


func get_electrical() -> VanElectrical:
	return _electrical


func _init() -> void:
	_state = VehicleState.new(spec)
	_powertrain.set_spec(spec)
	_fuel.setup_spec(spec)
	_electrical.setup_spec(spec)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_physics()
	_build_visuals()
	_build_camera()
	_build_audio()
	_refresh_key_visuals()
	set_lights(0)
	reset_look()


# ================================================================ ФИЗИКА
func _effective_wheel_radius_m() -> float:
	## Радиус колеса из спецификации; без известного значения — текущая константа Van.
	if spec != null and spec.is_known(&"wheel_radius_m") and spec.wheel_radius_m > 0.0:
		return spec.wheel_radius_m
	return WHEEL_RADIUS


func _build_physics() -> void:
	mass = 1500.0
	gravity_scale = 1.0
	linear_damp = 0.02
	angular_damp = 0.35
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.32, 0.03)
	collision_layer = 2
	collision_mask = 1
	can_sleep = false

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.60, 0.80, 4.42)
	col.shape = box
	col.position = Vector3(0.0, 1.24, -0.055)
	add_child(col)

	var defs := [
		{"pos": Vector3(-TRACK_X, WHEEL_ATTACH_Y, FRONT_Z), "steer": true, "fric": 4.0, "traction": true},
		{"pos": Vector3(TRACK_X, WHEEL_ATTACH_Y, FRONT_Z), "steer": true, "fric": 4.0, "traction": true},
		{"pos": Vector3(-TRACK_X, WHEEL_ATTACH_Y, REAR_Z), "steer": false, "fric": 4.0, "traction": true},
		{"pos": Vector3(TRACK_X, WHEEL_ATTACH_Y, REAR_Z), "steer": false, "fric": 4.0, "traction": true},
	]
	for d in defs:
		var w := VehicleWheel3D.new()
		w.position = d["pos"]
		w.wheel_radius = _effective_wheel_radius_m()
		w.wheel_rest_length = 0.30
		w.suspension_travel = 0.25
		w.suspension_stiffness = 50.0
		w.suspension_max_force = 6000.0
		w.damping_compression = 0.60
		w.damping_relaxation = 0.90
		w.wheel_friction_slip = float(d["fric"])
		w.wheel_roll_influence = 0.08
		w.use_as_traction = bool(d["traction"])
		w.use_as_steering = bool(d["steer"])
		add_child(w)
		_wheels.append(w)


func _physics_process(delta: float) -> void:
	# Органы управления читаются здесь и передаются в модель силовой установки.
	var crank_held := controls_enabled and Input.is_action_pressed("interact")
	var clutch_in := controls_enabled and Input.is_action_pressed("clutch")
	var clutch_before := _powertrain.clutch_pressed
	var ev := _powertrain.update(delta, _shake_t, linear_velocity.dot(-global_transform.basis.z),
		crank_held, controls_enabled,
		Input.get_action_strength("accel"), Input.get_action_strength("brake"),
		Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right"),
		Input.is_action_pressed("handbrake"), parking_brake, clutch_in)
	odometer += absf(_powertrain.forward_speed) * delta
	# Система смазки: обороты, состояние двигателя, зажигание (ключ в замке) и шаг физики
	_lubrication.update(delta, _powertrain.rpm, _powertrain.engine_on, key_state >= 2)
	# Топливо и электрика: расход, заряд АКБ, нагрузки (только архитектурно-игровые модели)
	_fuel.update(delta, _powertrain.engine_on, _powertrain.rpm, _powertrain.get_redline_rpm(),
		_powertrain.throttle_input, _powertrain.choke_on)
	_electrical.update(delta, _powertrain.engine_on, _powertrain.rpm, _powertrain.get_redline_rpm(),
		key_state >= 2, lights_mode, wipers_on, _powertrain.starting)
	if _powertrain.engine_on and not _fuel.has_fuel():
		_powertrain.stall()
		_on_powertrain_stalled()
		return
	if _powertrain.clutch_pressed != clutch_before:
		clutch_changed.emit(_powertrain.clutch_pressed)
	# Руль: угол доводится до целевого (при заглушенном двигателе — к нулю)
	steering = move_toward(steering, _powertrain.steering_target, _powertrain.steering_rate * delta)
	# События шага: двигатель схватился / заглох
	if ev["started"]:
		_audio.stop_crank()
		engine_started.emit()
	if ev["stalled"]:
		_on_powertrain_stalled()
		return
	# Единая раздача продольных сил на колёса: тяга/торможение двигателем — через
	# engine_force, тормоза — через brake; в тормозном режиме engine_force обнуляется
	# (Godot 4.7.2 игнорирует VehicleWheel3D.brake при ненулевом engine_force).
	_apply_wheel_forces(delta)
	# Лёгкая компенсация потери скорости в повороте: только продольная составляющая.
	_apply_cornering_assist(delta)


func _apply_drive_to_wheels(drive_total: float) -> void:
	## Суммарная продольная сила на колёсах, Н (+ вперёд). VehicleWheel3D.engine_force
	## задаётся на каждое колесо: в полном приводе (4H/4L) — по 1/4 на колесо (50/50 по осям),
	## в 2H — по 1/2 на задние колёса, передние отключены (engine_force = 0).
	## Низкоуровневый помощник: тормоза задаёт _apply_brakes_to_wheels(), а совместно
	## с обнулением тяги в тормозном режиме — _apply_wheel_forces().
	if _wheels.size() < 4:
		engine_force = -drive_total
		return
	# Сначала обнуляем engine_force кузова: его установка может распространяться на колёса,
	# поэтому индивидуальные engine_force колёс задаём после неё.
	engine_force = 0.0
	var front_fraction := _powertrain.get_front_drive_fraction()
	var rear_fraction := 1.0 - front_fraction
	_wheels[0].engine_force = -drive_total * front_fraction * 0.5
	_wheels[1].engine_force = -drive_total * front_fraction * 0.5
	_wheels[2].engine_force = -drive_total * rear_fraction * 0.5
	_wheels[3].engine_force = -drive_total * rear_fraction * 0.5


func _apply_brakes_to_wheels() -> void:
	## Тормоза по осям через VehicleWheel3D.brake: передние колёса — brake_front_force,
	## задние — brake_rear_force (ручник/паркинг — только задние). VehicleBody3D.brake
	## обнуляем до установки колёсных значений, чтобы он их не перезаписал; при отсутствии
	## четырёх колёс остаётся прежний общий body.brake.
	if _wheels.size() < 4:
		brake = _powertrain.brake_force
		return
	brake = 0.0
	_wheels[0].brake = _powertrain.brake_front_force
	_wheels[1].brake = _powertrain.brake_front_force
	_wheels[2].brake = _powertrain.brake_rear_force
	_wheels[3].brake = _powertrain.brake_rear_force


func _apply_wheel_forces(delta: float) -> void:
	## Раскладывает продольные силы VanPowertrain по колёсам с учётом особенности Godot 4.7.2:
	## VehicleWheel3D.brake учитывается только при engine_force == 0 (при ненулевом
	## engine_force импульс торможения не применяется). В обычном режиме тяга и торможение
	## двигателем идут через engine_force, а brake — базовое сопротивление/тормоза на
	## неведущих колёсах. Если нажат рабочий тормоз, ручник или стояночный тормоз,
	## engine_force на всех колёсах обнуляется (тормоз пересиливает тягу), а торможение
	## двигателем добавляется к brake ведущих колёс как импульс: F_торм_двиг · delta
	## (brake в Godot — предел импульса за шаг физики, а не сила в ньютонах).
	if _wheels.size() < 4:
		engine_force = -_powertrain.drive_force
		brake = _powertrain.brake_force
		return
	_apply_drive_to_wheels(_powertrain.drive_force)
	_apply_brakes_to_wheels()
	var braking_active := _powertrain.brake_input > 0.02 or _powertrain.handbrake_on or parking_brake
	if not braking_active:
		return
	for w in _wheels:
		w.engine_force = 0.0
	# Торможение двигателем — это отрицательный момент сцепления (независимо от знака
	# drive_force: в заднем ходу торможение двигателем даёт drive_force > 0).
	var engine_brake_force := 0.0
	if _powertrain.gear != 0 and _powertrain.clutch_torque_nm < -0.001:
		engine_brake_force = absf(_powertrain.drive_force)
	if engine_brake_force > 0.0:
		var engine_brake_impulse := engine_brake_force * delta
		var front_fraction := _powertrain.get_front_drive_fraction()
		var rear_fraction := 1.0 - front_fraction
		var front_extra := engine_brake_impulse * front_fraction * 0.5
		var rear_extra := engine_brake_impulse * rear_fraction * 0.5
		_wheels[0].brake += front_extra
		_wheels[1].brake += front_extra
		_wheels[2].brake += rear_extra
		_wheels[3].brake += rear_extra


func _on_powertrain_stalled() -> void:
	## Двигатель заглох (бросили сцепление на малых оборотах и т. п.).
	_audio.on_stall()
	_wiper_phase = 0.0
	set_lights(0)
	engine_stopped.emit()
	engine_stalled.emit()
	warning.emit("Двигатель заглох!")


func _apply_cornering_assist(_delta: float) -> void:
	var throttle_on := throttle_input > 0.05 and gear > 0 and clutch_engaged > 0.5 and not handbrake_on
	if not throttle_on or forward_speed < 2.0 or absf(linear_velocity.y) > 1.5:
		return
	if absf(steering) < 0.035:
		return
	# В повороте под газом чуть добавляем тягу вдоль курса, чтобы шины не «съедали»
	# скорость. Импульс и траектория не трогаются — только продольная сила.
	var extra := 160.0 * absf(steering) / 0.25 * throttle_input
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() > 0.01:
		apply_central_force(fwd.normalized() * extra)


func reset_motion() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	engine_force = 0.0
	brake = 0.0
	if _wheels.size() < 4:
		brake = 10.0
	for w in _wheels:
		w.engine_force = 0.0
		w.brake = 10.0
	steering = 0.0
	_powertrain.forward_speed = 0.0


func teleport(xform: Transform3D) -> void:
	## Надёжная перестановка физического тела (сброс на трассу, старт заезда).
	global_transform = xform
	global_position = xform.origin
	reset_motion()
	var rid := get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, xform)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	_wheel_spin = 0.0
	_steer_vis = 0.0
	reset_look()


# ================================================================ ВИЗУАЛ
func _build_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "Visual"
	_visual_root.position = Vector3(0.0, -REST_OFFSET, 0.0)
	add_child(_visual_root)
	var root := _visual_root

	# --- материалы
	var paint_col := Color(0.34, 0.40, 0.16)
	var paint := Models.c(paint_col)
	var paint_dark := Models.c(paint_col.darkened(0.18))
	var rust := Models.c(Color(0.20, 0.135, 0.095))
	var black := Models.c(Color(0.04, 0.04, 0.045))
	var dark_metal := Models.c(Color(0.14, 0.15, 0.155))

	# --- кузов «буханки» (процедурный, по изученной модели uaz-452-bukhanka):
	# округлый нос и кабина, гнутая крыша с багажником-решёткой, арки, стёкла в
	# резиновых рамках, серые двери, фары/решётка/эмблема, зеркала, задние двери
	_headlight_lens_mat = MatLib.unlit_color(Color(1.0, 0.86, 0.62), 0.06)
	_headlight_lens_mat = _headlight_lens_mat.duplicate() as ShaderMaterial
	var body_data: Dictionary = VanBodyScript.build(root, _headlight_lens_mat)
	_tail_mat = body_data.get("tail_mat") as ShaderMaterial
	_driver_door = body_data.get("driver_door") as Node3D
	_driver_door_holder = body_data.get("driver_door_holder") as Node3D
	# «дворники» на лобовом стекле (анимированные, качаются по стеклу)
	var wiper_x := [0.30, -0.14]
	for i in 2:
		var wp := Node3D.new()
		wp.position = Vector3(wiper_x[i], 1.128, -2.024)
		wp.rotation.z = 1.42
		root.add_child(wp)
		MeshKit.box(wp, Vector3(0.018, 0.64, 0.018), Vector3(0, 0.32, 0), black)
		MeshKit.box(wp, Vector3(0.045, 0.46, 0.010), Vector3(-0.016, 0.42, -0.012), Models.c(Color(0.035, 0.035, 0.04)))
		MeshKit.cyl(wp, 0.022, 0.026, 0.03, Vector3(0, 0, 0.01), dark_metal, Vector3(PI * 0.5, 0, 0), 8)
		_wiper_pivots.append(wp)

	# --- салон «буханки» по референсу УАЗ-452
	var paint_in := paint                                     # металл салона в цвет кузова (олива)
	var paint_in_dark := paint_dark
	var plastic_black := Models.c(Color(0.045, 0.045, 0.05))
	var plastic_dark := Models.c(Color(0.085, 0.085, 0.088))
	var chrome_dull := Models.c(Color(0.36, 0.37, 0.36))
	var pad_mat := Models.c(Color(0.09, 0.09, 0.098))
	var seat_vinyl := Models.m("seat_vinyl.png", {"vertex_color": false, "color": Color(0.95, 0.95, 0.97)})
	var seat_fabric := Models.m("seat_fabric.png", {"vertex_color": false, "color": Color(0.96, 0.96, 0.98)})
	var carpet_tex := Models.m("carpet_grey.png", {"vertex_color": false, "color": Color(0.92, 0.92, 0.94)})
	var piping := Models.c(Color(0.58, 0.59, 0.58))

	# внутренний кузов «буханки»: металлические панели в цвет кузова с рёбрами
	# жёсткости, потолок с поперечными рёбрами, перегородка с раздвижным окном,
	# грузовой отсек с арками, лавками и окнами задних дверей, обивка дверей,
	# пороги и коврики (отдельный модуль; обивка водительской двери едет с полотном)
	VanInteriorScript.build(root, _driver_door_holder)

	# зеркало заднего вида
	MeshKit.box(root, Vector3(0.26, 0.085, 0.04), Vector3(0, 1.775, -1.80), plastic_black)
	MeshKit.quad(root, Vector2(0.22, 0.058), Vector3(0, 1.775, -1.778), MatLib.glass(Color(0.35, 0.45, 0.55, 0.45), 0.8))
	# плафоны потолочные: в кабине (между рёбрами потолка) и в грузовом отсеке
	var dome_lens := MatLib.unlit_color(Color(1.0, 0.86, 0.62), 0.55)
	for dz in [-0.88, 1.11]:
		MeshKit.box(root, Vector3(0.19, 0.03, 0.10), Vector3(0, 1.842, dz), plastic_dark)
		MeshKit.box(root, Vector3(0.15, 0.035, 0.065), Vector3(0, 1.839, dz), dome_lens)
	# ёлочка-ароматизатор на нитке у зеркала (покачивается в поворотах)
	_freshener_pivot = Node3D.new()
	_freshener_pivot.position = Vector3(0.0, 1.735, -1.80)
	root.add_child(_freshener_pivot)
	MeshKit.box(_freshener_pivot, Vector3(0.006, 0.15, 0.006), Vector3(0, -0.075, 0), dark_metal)
	MeshKit.box(_freshener_pivot, Vector3(0.115, 0.105, 0.018), Vector3(0, -0.20, 0), Models.c(Color(0.10, 0.34, 0.19)), Vector3(0, 0, 0.785))
	MeshKit.box(_freshener_pivot, Vector3(0.088, 0.088, 0.018), Vector3(0, -0.265, 0), Models.c(Color(0.07, 0.25, 0.14)), Vector3(0, 0, 0.785))
	MeshKit.box(_freshener_pivot, Vector3(0.064, 0.064, 0.018), Vector3(0, -0.325, 0), Models.c(Color(0.10, 0.34, 0.19)), Vector3(0, 0, 0.785))
	MeshKit.box(_freshener_pivot, Vector3(0.022, 0.045, 0.02), Vector3(0, -0.365, 0), Models.c(Color(0.24, 0.16, 0.10)))

	# --- торпедо в цвет кузова: верхняя полка, приподнятый горб, губа и лицевая панель
	MeshKit.box(root, Vector3(1.76, 0.040, 0.50), Vector3(0, 1.172, -1.74), paint_in)
	MeshKit.cyl(root, 0.020, 0.024, 0.014, Vector3(0.02, 1.198, -1.60), paint_in_dark, Vector3.ZERO, 10)
	MeshKit.box(root, Vector3(1.74, 0.065, 0.035), Vector3(0, 1.148, -1.487), paint_in)
	MeshKit.box(root, Vector3(1.74, 0.33, 0.04), Vector3(0, 1.02, -1.52), paint_in)
	MeshKit.box(root, Vector3(1.74, 0.13, 0.09), Vector3(0, 0.795, -1.545), paint_in_dark)

	# --- центральный приборный щиток (фотореференс; увеличен ради читаемых цифр)
	MeshKit.box(root, Vector3(0.42, 0.232, 0.050), Vector3(0.045, 1.072, -1.479), plastic_black)
	var cluster_quad := MeshKit.quad(root, Vector2(0.40, 0.225), Vector3(0.045, 1.072, -1.452), MatLib.unlit_tex("cluster_uaz.png", 0.96))
	cluster_quad.name = "DashPanel"
	# стрелка спидометра (центр шкалы в текстуре 1024x576: 286, 288)
	var panel_cx := 0.045
	var panel_cy := 1.072
	var spd_px := Vector3(panel_cx + (286.0 / 1024.0 - 0.5) * 0.40, panel_cy + (0.5 - 288.0 / 576.0) * 0.225, -1.434)
	_needle = Node3D.new()
	_needle.position = spd_px
	root.add_child(_needle)
	MeshKit.box(_needle, Vector3(0.008, 0.084, 0.004), Vector3(0, 0.039, 0), MatLib.unlit_color(Color(1.0, 0.56, 0.22), 1.25))
	MeshKit.box(_needle, Vector3(0.020, 0.020, 0.007), Vector3(0, 0, 0), plastic_black)
	_needle.rotation.z = deg_to_rad(135.0)
	# стрелка температуры (прогрев): центр датчика в текстуре 1024x576: 916, 130
	var temp_px := Vector3(panel_cx + (916.0 / 1024.0 - 0.5) * 0.40, panel_cy + (0.5 - 130.0 / 576.0) * 0.225, -1.434)
	_needle_temp = Node3D.new()
	_needle_temp.position = temp_px
	root.add_child(_needle_temp)
	MeshKit.box(_needle_temp, Vector3(0.006, 0.026, 0.004), Vector3(0, 0.011, 0), MatLib.unlit_color(Color(0.96, 0.94, 0.86), 1.15))
	MeshKit.box(_needle_temp, Vector3(0.012, 0.012, 0.006), Vector3(0, 0, 0), plastic_black)
	_needle_temp.rotation.z = deg_to_rad(-262.5)
	# контрольная лампа давления масла — поверх красной лампы на щитке
	# (в текстуре 1024x576 центр лампы: 882, 460)
	var oil_px := Vector3(panel_cx + (882.0 / 1024.0 - 0.5) * 0.40, panel_cy + (0.5 - 460.0 / 576.0) * 0.225, -1.450)
	_oil_lamp_mat = MatLib.unlit_color(Color(0.13, 0.03, 0.02), 1.0)
	_oil_lamp_mat = _oil_lamp_mat.duplicate() as ShaderMaterial
	MeshKit.cyl(root, 0.0142, 0.0142, 0.0016, oil_px, _oil_lamp_mat, Vector3(PI * 0.5, 0, 0), 16)
	_oil_lamp_halo = MeshKit.make_halo(root, oil_px + Vector3(0, 0, 0.004), Color(1.0, 0.16, 0.08, 0.85), 0.075)
	_oil_lamp_halo.visible = false

	# --- прикуриватель справа от щитка
	MeshKit.cyl(root, 0.024, 0.026, 0.026, Vector3(0.292, 1.062, -1.489), plastic_black, Vector3(PI * 0.5, 0, 0), 10)
	MeshKit.cyl(root, 0.015, 0.017, 0.034, Vector3(0.292, 1.062, -1.487), chrome_dull, Vector3(PI * 0.5, 0, 0), 8)

	# --- блок клавиш под щитком и замок зажигания
	for si in 5:
		var swx := 0.035 - 0.076 + float(si) * 0.038
		MeshKit.box(root, Vector3(0.032, 0.028, 0.020), Vector3(swx, 0.952, -1.490), plastic_black)
		MeshKit.box(root, Vector3(0.024, 0.010, 0.004), Vector3(swx, 0.960, -1.4795), plastic_dark)
	MeshKit.cyl(root, 0.020, 0.022, 0.014, Vector3(0.035, 0.902, -1.492), plastic_dark, Vector3(PI * 0.5, 0, 0), 10)
	MeshKit.cyl(root, 0.014, 0.015, 0.026, Vector3(0.035, 0.902, -1.486), plastic_black, Vector3(PI * 0.5, 0, 0), 10)
	MeshKit.box(root, Vector3(0.004, 0.016, 0.004), Vector3(0.035, 0.902, -1.472), MatLib.lit_color(Color(0.30, 0.30, 0.29)))

	# ключи от зажигания: поначалу лежат на торпедо, после — торчат из замка
	var key_tag_mat := Models.c(Color(0.74, 0.30, 0.12))
	_key_dash = Node3D.new()
	_key_dash.position = Vector3(0.335, 1.200, -1.60)
	_key_dash.rotation.y = 0.5
	root.add_child(_key_dash)
	MeshKit.box(_key_dash, Vector3(0.052, 0.014, 0.032), Vector3(0, 0, 0), plastic_black)
	MeshKit.box(_key_dash, Vector3(0.040, 0.012, 0.046), Vector3(0.004, 0, -0.044), key_tag_mat)
	MeshKit.box(_key_dash, Vector3(0.014, 0.010, 0.058), Vector3(0, 0, 0.042), chrome_dull)
	MeshKit.torus(_key_dash, 0.016, 0.023, Vector3(-0.006, 0.002, -0.022), chrome_dull, Vector3.ZERO, 10, 4)
	_key_ign = Node3D.new()
	_key_ign.position = Vector3(0.035, 0.902, -1.472)
	_key_ign.rotation.y = 0.22
	root.add_child(_key_ign)
	MeshKit.box(_key_ign, Vector3(0.032, 0.052, 0.016), Vector3(0, 0, 0.040), plastic_black)
	MeshKit.box(_key_ign, Vector3(0.010, 0.030, 0.034), Vector3(0, 0, 0.020), chrome_dull)
	MeshKit.torus(_key_ign, 0.014, 0.020, Vector3(0, -0.042, 0.040), chrome_dull, Vector3(PI * 0.5, 0, 0), 10, 4)
	MeshKit.box(_key_ign, Vector3(0.026, 0.040, 0.008), Vector3(0.014, -0.072, 0.040), key_tag_mat, Vector3(0, 0, 0.25))

	# --- бардачок справа (в цвет кузова, с утопленной рамкой и кнопкой)
	MeshKit.box(root, Vector3(0.36, 0.135, 0.010), Vector3(0.505, 1.065, -1.496), paint_in_dark)
	MeshKit.box(root, Vector3(0.335, 0.112, 0.014), Vector3(0.505, 1.065, -1.491), paint_in)
	MeshKit.box(root, Vector3(0.285, 0.066, 0.006), Vector3(0.505, 1.065, -1.479), paint_in)
	MeshKit.cyl(root, 0.011, 0.013, 0.022, Vector3(0.505, 1.103, -1.470), plastic_black, Vector3(PI * 0.5, 0, 0), 8)

	# --- дефростеры на полке торпедо у лобового (решётки обдува стекла)
	for dx in [-0.52, 0.0, 0.52]:
		MeshKit.box(root, Vector3(0.24, 0.006, 0.06), Vector3(dx, 1.194, -1.925), plastic_black)
		for k in 3:
			MeshKit.box(root, Vector3(0.20, 0.006, 0.008), Vector3(dx, 1.198, -1.944 + float(k) * 0.019), plastic_dark)
	# --- поручень пассажира на лицевой панели справа от бардачка
	MeshKit.box(root, Vector3(0.026, 0.15, 0.026), Vector3(0.78, 1.075, -1.466), plastic_black)
	for gy in [1.02, 1.13]:
		MeshKit.cyl(root, 0.012, 0.014, 0.034, Vector3(0.78, gy, -1.488), plastic_dark, Vector3(PI * 0.5, 0, 0), 8)
	# --- блок управления отопителем под щитком (рычаги) и решётка обдува у пассажира
	MeshKit.box(root, Vector3(0.125, 0.060, 0.012), Vector3(0.205, 0.905, -1.495), plastic_black)
	for hx in [0.175, 0.215, 0.250]:
		MeshKit.box(root, Vector3(0.016, 0.030, 0.014), Vector3(hx, 0.902, -1.484), plastic_dark)
	MeshKit.box(root, Vector3(0.010, 0.010, 0.008), Vector3(0.175, 0.912, -1.478), chrome_dull)
	MeshKit.box(root, Vector3(0.22, 0.075, 0.012), Vector3(0.505, 0.885, -1.494), plastic_black)
	for k in 3:
		MeshKit.box(root, Vector3(0.19, 0.010, 0.008), Vector3(0.505, 0.862 + float(k) * 0.023, -1.485), plastic_dark)

	# розетка рулевой колонки на панели
	MeshKit.box(root, Vector3(0.11, 0.11, 0.02), Vector3(-0.44, 0.978, -1.494), plastic_black)
	# --- руль «буханки»: тонкий обод, широкая накладка с эмблемой «УАЗ», две спицы
	_steer_outer = Node3D.new()
	_steer_outer.position = Vector3(-0.44, 1.08, -1.30)
	_steer_outer.rotation.x = deg_to_rad(62.0)
	root.add_child(_steer_outer)
	_steer_spin = Node3D.new()
	_steer_outer.add_child(_steer_spin)
	MeshKit.torus(_steer_spin, 0.180, 0.210, Vector3.ZERO, plastic_black, Vector3.ZERO, 18, 6)
	# накладка ступицы (ось руля — локальная +Y): мягкая скруглённая подушка
	var pad_back := MeshKit.cyl(_steer_spin, 0.054, 0.054, 0.050, Vector3(0, 0.012, 0), pad_mat, Vector3.ZERO, 14)
	pad_back.scale = Vector3(1.80, 1.0, 1.0)
	var pad_front := MeshKit.cyl(_steer_spin, 0.044, 0.044, 0.040, Vector3(0, 0.048, 0), pad_mat, Vector3.ZERO, 14)
	pad_front.scale = Vector3(1.72, 1.0, 1.0)
	MeshKit.quad(_steer_spin, Vector2(0.150, 0.075), Vector3(0, 0.0695, 0), MatLib.lit_tex("wheel_pad.png", {"vertex_color": false, "color": Color(0.62, 0.62, 0.62)}), Vector3(-PI * 0.5, 0, 0))
	# спицы (широкие, к ободу)
	MeshKit.box(_steer_spin, Vector3(0.085, 0.030, 0.062), Vector3(-0.136, 0.010, 0.0), pad_mat)
	MeshKit.box(_steer_spin, Vector3(0.085, 0.030, 0.062), Vector3(0.136, 0.010, 0.0), pad_mat)
	# кожух колонки, ступица и подрулевые переключатели
	MeshKit.cyl(_steer_outer, 0.050, 0.070, 0.42, Vector3(0, -0.215, 0), plastic_dark, Vector3.ZERO, 10)
	MeshKit.cyl(_steer_outer, 0.072, 0.086, 0.10, Vector3(0, -0.045, 0), plastic_black, Vector3.ZERO, 10)
	MeshKit.box(_steer_outer, Vector3(0.17, 0.026, 0.026), Vector3(-0.125, -0.105, 0.0), plastic_black, Vector3(0, 0, 0.22))
	MeshKit.box(_steer_outer, Vector3(0.155, 0.026, 0.026), Vector3(0.115, -0.105, 0.0), plastic_black, Vector3(0, 0, -0.22))

	# --- педали (сцепление, тормоз, газ): видны при взгляде вниз и нажимаются
	var pedal_rubber := Models.c(Color(0.085, 0.085, 0.09))
	var pedal_strip := Models.c(Color(0.03, 0.03, 0.034))
	_pedal_clutch = _make_pedal(root, Vector3(-0.60, 0.985, -1.385), Vector2(0.080, 0.108), pedal_rubber, pedal_strip, chrome_dull)
	_pedal_brake = _make_pedal(root, Vector3(-0.475, 0.985, -1.385), Vector2(0.095, 0.120), pedal_rubber, pedal_strip, chrome_dull)
	_pedal_gas = _make_pedal(root, Vector3(-0.335, 0.965, -1.385), Vector2(0.062, 0.142), pedal_rubber, pedal_strip, chrome_dull)

	# --- моторный кожух с серым ковром (сдвинут далеко назад, между сиденьями:
	#     перед рычагами остаётся широкая свободная площадка пола)
	MeshKit.box(root, Vector3(0.39, 0.235, 0.76), Vector3(0.01, 0.8625, -0.54), paint_in)      # горб: y 0.745..0.98, z -0.92..-0.16
	MeshKit.box(root, Vector3(0.415, 0.020, 0.78), Vector3(0.01, 0.978, -0.54), paint_in_dark)  # буртик
	MeshKit.box(root, Vector3(0.39, 0.022, 0.74), Vector3(0.01, 0.990, -0.54), carpet_tex)      # ковёр сверху (верх 1.001)
	MeshKit.box(root, Vector3(0.39, 0.11, 0.20), Vector3(0.01, 0.795, -1.03), paint_in)         # передняя часть под склоном
	# наклонный передний склон кожуха, обтянутый ковром (от площадки пола вверх к горбу)
	MeshKit.box(root, Vector3(0.39, 0.022, 0.235), Vector3(0.01, 0.9175, -1.01), carpet_tex, Vector3(-0.6435, 0, 0))
	# ковёр на задней стенке кожуха
	MeshKit.box(root, Vector3(0.39, 0.25, 0.022), Vector3(0.01, 0.865, -0.152), carpet_tex)

	# --- рычаги: компактные, короткие, растут с пола на свободной площадке перед кожухом
	# (меньше и ниже прежних, с уменьшенными шарами; рычаг КПП сдвинут правее, в связку
	# с раздаткой и третьим рычагом, чтобы рука водителя проходила мимо и не задевала их)
	MeshKit.cyl(root, 0.016, 0.022, 0.018, Vector3(-0.060, 0.7765, -1.415), plastic_black, Vector3.ZERO, 8)
	_gear_pivot = Node3D.new()
	_gear_pivot.position = Vector3(-0.060, 0.778, -1.415)
	root.add_child(_gear_pivot)
	MeshKit.cyl(_gear_pivot, 0.006, 0.008, 0.389, Vector3(-0.00585, 0.1551, 0.1173), paint_in, Vector3(0.6475, 0, 0.0301), 6)
	MeshKit.sphere(_gear_pivot, 0.027, Vector3(-0.0109, 0.3073, 0.2317), plastic_black, 10, 6)
	# рычаг раздатки: по центру, тонкий и короткий, в чёрном гофрированном чехле у пола
	MeshKit.cyl(root, 0.006, 0.0075, 0.3218, Vector3(0.0258, 0.9164, -1.3183), paint_in, Vector3(0.5335, 0, -0.036), 6)
	MeshKit.cyl(root, 0.017, 0.028, 0.080, Vector3(0.0216, 0.8167, -1.3771), plastic_black, Vector3(0.5335, 0, -0.036), 8)
	MeshKit.cyl(root, 0.013, 0.018, 0.042, Vector3(0.0234, 0.8598, -1.3517), plastic_dark, Vector3(0.5335, 0, -0.036), 8)
	MeshKit.sphere(root, 0.022, Vector3(0.0315, 1.0523, -1.2380), plastic_black, 10, 6)
	# тонкий рычаг справа, с лёгким наклоном вправо
	MeshKit.cyl(root, 0.005, 0.006, 0.3654, Vector3(0.0838, 0.9224, -1.3082), paint_in, Vector3(0.6587, 0, -0.0205), 6)
	MeshKit.cyl(root, 0.011, 0.015, 0.016, Vector3(0.08, 0.775, -1.42), plastic_black, Vector3.ZERO, 8)
	MeshKit.sphere(root, 0.019, Vector3(0.0874, 1.0645, -1.1982), plastic_black, 8, 5)

	# --- сиденья: чёрный дерматин с серой тканевой вставкой, боковыми валиками,
	#     скруглёнными краями и светлым кантом
	for sx in [-0.44, 0.46]:
		var fsx3: float = float(sx)
		# салазки и основание
		MeshKit.box(root, Vector3(0.045, 0.028, 0.46), Vector3(fsx3 - 0.155, 0.779, -0.62), chrome_dull)
		MeshKit.box(root, Vector3(0.045, 0.028, 0.46), Vector3(fsx3 + 0.155, 0.779, -0.62), chrome_dull)
		MeshKit.box(root, Vector3(0.28, 0.10, 0.36), Vector3(fsx3, 0.815, -0.62), plastic_dark)
		# подушка: дерматин, скруглённый передний край, боковые валики
		MeshKit.box(root, Vector3(0.48, 0.125, 0.47), Vector3(fsx3, 0.928, -0.625), seat_vinyl)
		MeshKit.cyl(root, 0.062, 0.062, 0.48, Vector3(fsx3, 0.928, -0.86), seat_vinyl, Vector3(0.0, 0.0, PI * 0.5), 10)
		MeshKit.box(root, Vector3(0.055, 0.155, 0.45), Vector3(fsx3 - 0.2125, 0.935, -0.625), seat_vinyl)
		MeshKit.box(root, Vector3(0.055, 0.155, 0.45), Vector3(fsx3 + 0.2125, 0.935, -0.625), seat_vinyl)
		# тканевая вставка и кант
		MeshKit.box(root, Vector3(0.33, 0.030, 0.35), Vector3(fsx3, 0.996, -0.60), seat_fabric)
		MeshKit.box(root, Vector3(0.018, 0.014, 0.43), Vector3(fsx3 - 0.175, 1.008, -0.62), piping)
		MeshKit.box(root, Vector3(0.018, 0.014, 0.43), Vector3(fsx3 + 0.175, 1.008, -0.62), piping)
		MeshKit.box(root, Vector3(0.37, 0.014, 0.018), Vector3(fsx3, 1.008, -0.805), piping)
		# спинка: дерматин, боковые валики, скруглённый верх, тканевая вставка
		var back := Node3D.new()
		back.position = Vector3(fsx3, 1.27, -0.36)
		back.rotation.x = 0.12
		root.add_child(back)
		MeshKit.box(back, Vector3(0.48, 0.66, 0.105), Vector3.ZERO, seat_vinyl)
		MeshKit.cyl(back, 0.052, 0.052, 0.48, Vector3(0.0, 0.33, 0.0), seat_vinyl, Vector3(0.0, 0.0, PI * 0.5), 10)
		MeshKit.box(back, Vector3(0.055, 0.60, 0.125), Vector3(-0.2125, -0.01, -0.012), seat_vinyl)
		MeshKit.box(back, Vector3(0.055, 0.60, 0.125), Vector3(0.2125, -0.01, -0.012), seat_vinyl)
		MeshKit.box(back, Vector3(0.33, 0.54, 0.022), Vector3(0, 0.02, -0.062), seat_fabric)
		MeshKit.box(back, Vector3(0.018, 0.62, 0.016), Vector3(-0.175, 0.0, -0.068), piping)
		MeshKit.box(back, Vector3(0.018, 0.62, 0.016), Vector3(0.175, 0.0, -0.068), piping)
		MeshKit.box(back, Vector3(0.37, 0.016, 0.016), Vector3(0, 0.325, -0.068), piping)
		MeshKit.box(back, Vector3(0.37, 0.016, 0.016), Vector3(0, -0.325, -0.068), piping)

	# --- тело водителя: сидит за рулём, руки на ободе (вращаются с рулём),
	#     правая рука переключает рычаг КПП, ноги нажимают педали
	_driver = DriverBody.new()
	_driver.name = "DriverBody"
	root.add_child(_driver)
	_driver.setup(_steer_outer, _steer_spin, _gear_pivot, _pedal_clutch, _pedal_brake, _pedal_gas)
	_driver.set_first_person(cab_camera != null and cab_camera.current)

	# колёса (визуальные)
	var wheel_r := _effective_wheel_radius_m()
	var wheel_defs := [
		Vector3(-TRACK_X, wheel_r, FRONT_Z), Vector3(TRACK_X, wheel_r, FRONT_Z),
		Vector3(-TRACK_X, wheel_r, REAR_Z), Vector3(TRACK_X, wheel_r, REAR_Z),
	]
	for i in wheel_defs.size():
		var pivot := Node3D.new()
		pivot.position = wheel_defs[i]
		root.add_child(pivot)
		var spin := Node3D.new()
		pivot.add_child(spin)
		VanBodyScript.build_wheel(spin)
		_wheel_pivots.append(pivot)
		_wheel_spins.append(spin)

	# --- фары (источники света) и ореолы
	for sx in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.position = Vector3(sx * 0.545, 0.850, -2.44)
		spot.light_color = Color(1.0, 0.84, 0.60)
		spot.light_energy = 0.0
		spot.spot_range = 58.0
		spot.spot_angle = 34.0
		spot.spot_attenuation = 0.7
		spot.spot_angle_attenuation = 0.9
		spot.light_volumetric_fog_energy = 2.8
		spot.light_specular = 0.0
		spot.shadow_enabled = true
		spot.visible = false
		root.add_child(spot)
		_headlights.append(spot)
		var halo := MeshKit.make_halo(root, Vector3(sx * 0.545, 0.845, -2.41), Color(1.0, 0.80, 0.50, 0.85), 1.25)
		halo.visible = false
		_headlight_halos.append(halo)

	# свет в кабине (подсветка приборов)
	_cab_light = OmniLight3D.new()
	_cab_light.position = Vector3(0.0, 1.50, -0.95)
	_cab_light.light_color = Color(0.86, 0.88, 0.74)
	_cab_light.light_energy = 0.48
	_cab_light.omni_range = 2.9
	_cab_light.omni_attenuation = 1.45
	_cab_light.light_volumetric_fog_energy = 0.0
	_cab_light.shadow_enabled = false
	_cab_light.light_specular = 0.0
	root.add_child(_cab_light)
	# свет в грузовом отсеке (тёплый, тусклее кабинного)
	_cargo_light = OmniLight3D.new()
	_cargo_light.position = Vector3(0.0, 1.48, 1.10)
	_cargo_light.light_color = Color(0.90, 0.89, 0.78)
	_cargo_light.light_energy = 0.36
	_cargo_light.omni_range = 2.9
	_cargo_light.omni_attenuation = 1.45
	_cargo_light.light_volumetric_fog_energy = 0.0
	_cargo_light.shadow_enabled = false
	_cargo_light.light_specular = 0.0
	root.add_child(_cargo_light)


func _make_pedal(parent: Node3D, pos: Vector3, pad_size: Vector2, pad_mat: Material, strip_mat: Material, arm_mat: Material) -> Node3D:
	## Педаль на шарнире: поворот pivot.rotation.x «нажимает» её от водителя к щиту.
	var pivot := Node3D.new()
	pivot.position = pos
	pivot.rotation.x = 0.18
	parent.add_child(pivot)
	# рычаг вверх к кронштейну под торпедо
	MeshKit.box(pivot, Vector3(0.016, 0.15, 0.016), Vector3(0, -0.005, -0.010), arm_mat, Vector3(0.18, 0, 0))
	# площадка педали (лицом к водителю)
	MeshKit.box(pivot, Vector3(pad_size.x, pad_size.y, 0.016), Vector3(0, -0.11, 0.012), pad_mat, Vector3(-0.22, 0, 0))
	# резиновые полоски на площадке
	for k in 3:
		var ly := -0.11 - pad_size.y * 0.27 + float(k) * pad_size.y * 0.27
		MeshKit.box(pivot, Vector3(pad_size.x * 0.82, 0.011, 0.007), Vector3(0, ly, 0.024), strip_mat, Vector3(-0.22, 0, 0))
	return pivot


func _build_camera() -> void:
	cab_camera = Camera3D.new()
	cab_camera.name = "CabCamera"
	cab_camera.position = CAM_EYE
	cab_camera.fov = 72.0
	cab_camera.near = 0.045
	cab_camera.far = 160.0
	cab_camera.current = false
	_visual_root.add_child(cab_camera)


func _build_audio() -> void:
	_audio = VanAudio.new()
	_audio.name = "Audio"
	add_child(_audio)
	_audio.setup()


func apply_look(relative: Vector2) -> void:
	## Обзор мышью из кабины (вызывается из Main, т.к. мир лежит в SubViewport).
	if not look_enabled or cab_camera == null or not cab_camera.current:
		return
	_cam_yaw -= relative.x * LOOK_SENS * Settings.mouse_sensitivity
	_cam_pitch -= relative.y * LOOK_SENS * Settings.mouse_sensitivity
	_cam_yaw = clampf(_cam_yaw, -CAM_YAW_LIMIT, CAM_YAW_LIMIT)
	_cam_pitch = clampf(_cam_pitch, CAM_PITCH_MIN, CAM_PITCH_MAX)
	_apply_cam_look()


func reset_look() -> void:
	_cam_yaw = 0.0
	_cam_pitch = 0.0
	_apply_cam_look()


func _apply_cam_look() -> void:
	_update_camera_shake(0.0)


func _update_camera_shake(delta: float) -> void:
	## Микровибрация кабины на ходу и на холостых (не мешает обзору мышью).
	if cab_camera == null:
		return
	_shake_t += delta
	var amp := 0.0
	if engine_on:
		amp = 0.20 + clampf(absf(forward_speed) / 10.0, 0.0, 1.0) * 0.80 + clampf((rpm - VanPowertrain.IDLE_RPM) / 3200.0, 0.0, 0.35)
	elif _powertrain.starting:
		amp = 0.27
	var t := _shake_t
	var px := (sin(t * 13.3) * 0.0011 + sin(t * 7.1 + 1.2) * 0.0008) * amp
	var py := (sin(t * 17.1 + 0.6) * 0.0018 + sin(t * 5.3) * 0.0010) * amp
	var pz := sin(t * 23.7 + 2.0) * 0.0012 * amp
	cab_camera.position = CAM_EYE + Vector3(px, py, pz)
	cab_camera.rotation = Vector3(
		CAM_BASE_PITCH + _cam_pitch + sin(t * 11.9 + 0.3) * 0.0016 * amp,
		_cam_yaw + sin(t * 9.7 + 1.1) * 0.0018 * amp,
		sin(t * 6.3) * 0.0015 * amp)


func set_cab_mode(active: bool) -> void:
	if cab_camera != null:
		cab_camera.current = active
	if _cab_light != null:
		_cab_light.visible = active
	if _cargo_light != null:
		_cargo_light.visible = active
	if _driver != null:
		_driver.set_first_person(active)


# ================================================================ ДВИГАТЕЛЬ И ТРАНСМИССИЯ
func is_cold() -> bool:
	return _powertrain.is_cold()


func get_status() -> Dictionary:
	return {
		"engine_on": _powertrain.engine_on,
		"cranking": _powertrain.starting,
		"gear": _powertrain.gear,
		"clutch_pressed": _powertrain.clutch_pressed,
		"rpm": _powertrain.rpm,
		"temp": _powertrain.coolant_temp,
		"cold": is_cold(),
		"key_state": key_state,
		"oil_pressure": _lubrication.oil_pressure_bar,
		"oil_temp": _lubrication.oil_temp_c,
		"oil_level": _lubrication.oil_level_l,
		"oil_lamp": _lubrication.low_pressure_lamp,
		"transfer_mode": _powertrain.transfer_mode,
		"choke": _powertrain.choke_on,
		"fuel_level": _fuel.fuel_level_l,
		"fuel_capacity": _fuel.tank_capacity_l,
		"battery_voltage": _electrical.voltage_v,
		"battery_percent": _electrical.state_of_charge() * 100.0,
	}


func get_driver_debug() -> Dictionary:
	## Для тестов и отладочных кадров: положения кистей, стоп, шара рычага.
	return _driver.debug_state() if _driver != null else {}


# ================================================================ ДВЕРЬ И ПОСАДКА
func set_driver_door(open: bool) -> void:
	## Открыть/закрыть водительскую дверь (анимация — в _process, звук — здесь).
	var target := 1.0 if open else 0.0
	if target == _door_target:
		return
	_door_target = target
	_audio.play_door(open)


func snap_driver_door() -> void:
	## Мгновенно поставить дверь в целевое положение (сброс рейса, меню).
	_door_open = _door_target
	if _driver_door != null:
		_driver_door.rotation.y = -deg_to_rad(64.0) * smoothstep(0.0, 1.0, _door_open)


func get_door_open() -> float:
	return _door_open


func set_driver_visible(v: bool) -> void:
	if _driver != null:
		_driver.visible = v


func is_driver_visible() -> bool:
	return _driver != null and _driver.visible


func force_neutral() -> void:
	## Поставить рычаг КПП в нейтраль (при выходе из машины).
	if _powertrain.force_neutral():
		gear_changed.emit(gear)


func _refresh_key_visuals() -> void:
	if _key_dash != null:
		_key_dash.visible = (key_state == 0)
	if _key_ign != null:
		_key_ign.visible = (key_state >= 2)


func prepare_cold_start() -> void:
	## Сброс всего в состояние «холодная машина, ключи на торпедо».
	_state.reset_trip()
	_powertrain.reset_cold()
	_lubrication.reset_cold()
	key_state = 0
	_refresh_key_visuals()
	_audio.stop_all_for_cold_start()
	_wiper_phase = 0.0
	gear_changed.emit(gear)


func debug_set_running() -> void:
	## Для отладочных кадров/скриптов: машина уже прогрета, заправлена и заведена.
	key_state = 2
	_refresh_key_visuals()
	_powertrain.debug_set_running()
	_lubrication.debug_set_running()
	_fuel.reset_full()
	_electrical.reset_full()


func take_keys() -> bool:
	if key_state != 0:
		return false
	key_state = 1
	_refresh_key_visuals()
	_audio.play_key(1.0)
	return true


func insert_key() -> bool:
	if key_state != 1:
		return false
	key_state = 2
	_refresh_key_visuals()
	_audio.play_key(1.18)
	return true


func shift_to(g: int) -> String:
	## Попытка включить передачу (g: -1 R, 0 N, 1..4). Возвращает текст ошибки или "".
	if g != -1 and (g < 0 or g > 4):
		return ""
	if g == gear:
		return ""
	var clutch_ok := controls_enabled and Input.is_action_pressed("clutch")
	var msg := _powertrain.check_shift(g, speed_kmh, forward_speed, clutch_ok)
	if msg != "":
		warning.emit(msg)
		return msg
	if _powertrain.starting:
		return ""
	if _driver != null:
		_driver.play_gear_shift(g)
	_powertrain.gear = g
	gear_changed.emit(gear)
	return ""


func start_engine() -> bool:
	## Поворот ключа: стартер крутит, двигатель схватывается не сразу.
	if engine_on or _powertrain.starting:
		return false
	if key_state < 2:
		warning.emit("Сначала вставьте ключ в зажигание")
		return false
	if not _fuel.has_fuel():
		warning.emit("Нет топлива")
		return false
	if not _electrical.can_crank():
		warning.emit("Аккумулятор разряжен")
		return false
	if gear != 0 and not (controls_enabled and Input.is_action_pressed("clutch")):
		warning.emit("Выжмите сцепление (Shift), чтобы завестись")
		return false
	if not _powertrain.begin_start():
		return false
	_audio.play_crank()
	return true


func stop_engine() -> void:
	var was_on := _powertrain.stop()
	_audio.stop_crank()
	_audio.stop_running_loops()
	_wiper_phase = 0.0
	if was_on:
		_audio.play_engine_stop()
	set_lights(0)
	if was_on:
		engine_stopped.emit()


func is_starting() -> bool:
	return _powertrain.starting


# ================================================================ СВЕТ
func set_lights(mode: int) -> void:
	var m := clampi(mode, 0, 2)
	lights_mode = m
	var on := m > 0
	for i in _headlights.size():
		var spot := _headlights[i]
		var sx := -1.0 if i == 0 else 1.0
		spot.visible = on
		if on:
			var low := m == 1
			var tilt := deg_to_rad(-3.2) if low else deg_to_rad(-1.0)
			spot.rotation = Vector3(tilt, sx * 0.02, 0.0)
			spot.light_energy = 28.0 if low else 38.0
			spot.spot_range = 58.0 if low else 82.0
			spot.spot_angle = 34.0 if low else 30.0
			spot.spot_attenuation = 0.7 if low else 0.8
			spot.light_volumetric_fog_energy = 2.8 if low else 3.6
			spot.light_color = Color(1.0, 0.84, 0.60) if low else Color(1.0, 0.90, 0.72)
	if _headlight_lens_mat != null:
		_headlight_lens_mat.set_shader_parameter("energy", 3.4 if on else 0.05)
	for h in _headlight_halos:
		h.visible = on
	if _tail_mat != null:
		_tail_mat.set_shader_parameter("energy", 1.2 if on else 0.3)
	lights_changed.emit(m)


func toggle_lights() -> void:
	set_lights(2 if lights_mode == 1 else 1)


func toggle_wipers() -> void:
	## Включить / выключить дворники. При включении взмах начинается с парковки.
	wipers_on = not wipers_on
	if wipers_on:
		_wiper_phase = 0.0
	else:
		_audio.stop_wiper()


# ================================================================ ПРОЦЕСС
func _process(delta: float) -> void:
	# Анимация колёс и руля
	var target_steer_vis := steering if engine_on else 0.0
	_steer_vis = lerpf(_steer_vis, target_steer_vis, 1.0 - exp(-12.0 * delta))
	if _wheel_pivots.size() >= 4:
		_wheel_spin += forward_speed * delta / _effective_wheel_radius_m()
		_wheel_pivots[0].rotation.y = _steer_vis
		_wheel_pivots[1].rotation.y = _steer_vis
		for sp in _wheel_spins:
			sp.rotation.x = -_wheel_spin
	if _steer_spin != null:
		_steer_spin.rotation.y = _steer_vis / 0.38 * 2.2
	if _needle != null:
		var k := clampf(speed_kmh / 90.0, 0.0, 1.0)
		_needle.rotation.z = deg_to_rad(135.0) - k * deg_to_rad(270.0)
	if _needle_temp != null:
		_needle_temp.rotation.z = deg_to_rad(-240.0 - coolant_temp * 225.0)
	if _key_ign != null:
		var key_turn := -0.55 if _powertrain.starting else 0.0
		_key_ign.rotation.z = lerpf(_key_ign.rotation.z, key_turn, 1.0 - exp(-14.0 * delta))
	# Педали: сцепление (Shift), тормоз (S), газ (W) — визуально нажимаются
	if _pedal_clutch != null:
		var c_vis := 1.0 if (controls_enabled and Input.is_action_pressed("clutch")) else 0.0
		var b_vis := Input.get_action_strength("brake") if controls_enabled else 0.0
		var g_vis := Input.get_action_strength("accel") if controls_enabled else 0.0
		var pr := 1.0 - exp(-18.0 * delta)
		_pedal_clutch.rotation.x = lerpf(_pedal_clutch.rotation.x, 0.18 + c_vis * 0.36, pr)
		_pedal_brake.rotation.x = lerpf(_pedal_brake.rotation.x, 0.18 + clampf(b_vis, 0.0, 1.0) * 0.32, pr)
		_pedal_gas.rotation.x = lerpf(_pedal_gas.rotation.x, 0.18 + clampf(g_vis, 0.0, 1.0) * 0.30, pr)
	# Водительская дверь: плавно открывается и закрывается (петля у передней кромки)
	if _driver_door != null:
		if _door_open != _door_target:
			_door_open = move_toward(_door_open, _door_target, delta / 0.55)
		_driver_door.rotation.y = -deg_to_rad(64.0) * smoothstep(0.0, 1.0, _door_open)
	# Тело водителя: руки на руле (вращаются с рулём), переключение передачи
	# правой рукой (рычаг КПП ходит по схеме передач), ноги нажимают педали
	if _driver != null:
		_driver.update_driver(delta, _steer_vis, gear)
	# Подсветка кабины: горит, когда активна
	if _cab_light != null and cab_camera != null:
		_cab_light.visible = cab_camera.current or engine_on
	if _cargo_light != null and cab_camera != null:
		_cargo_light.visible = cab_camera.current or engine_on
	_update_wipers(delta)
	_update_freshener(delta)
	_update_camera_shake(delta)
	_update_audio(delta)
	_update_oil_lamp()


func _update_oil_lamp() -> void:
	## Контрольная лампа давления масла на щитке: тёмный светофильтр или яркая
	## красная лампа с ореолом (по состоянию VanLubrication).
	if _oil_lamp_mat == null:
		return
	var on := _lubrication.low_pressure_lamp
	if on == _oil_lamp_shown:
		return
	_oil_lamp_shown = on
	_oil_lamp_mat.set_shader_parameter("albedo_color", Color(1.0, 0.16, 0.08) if on else Color(0.13, 0.03, 0.02))
	_oil_lamp_mat.set_shader_parameter("energy", 2.6 if on else 1.0)
	if _oil_lamp_halo != null:
		_oil_lamp_halo.visible = on


func _update_wipers(delta: float) -> void:
	if _wiper_pivots.is_empty():
		return
	var k_target := 0.0
	if engine_on and wipers_on:
		var prev := _wiper_phase
		_wiper_phase = fmod(_wiper_phase + delta / 1.35, 1.0)
		# звук взмаха — когда дворники трогаются с места
		if prev < 0.07 and _wiper_phase >= 0.07:
			_audio.play_wiper()
		var p := _wiper_phase
		if p < 0.13:
			k_target = 0.0
		elif p < 0.50:
			k_target = smoothstep(0.13, 0.50, p)
		elif p < 0.62:
			k_target = 1.0
		else:
			k_target = 1.0 - smoothstep(0.62, 0.95, p)
	# Плавная доводка: при выключении щётки возвращаются на парковку, а не прыгают.
	_wiper_k = lerpf(_wiper_k, k_target, 1.0 - exp(-14.0 * delta))
	if absf(_wiper_k - k_target) < 0.002:
		_wiper_k = k_target
	for wp in _wiper_pivots:
		wp.rotation.z = 1.42 - _wiper_k * 1.16


func _update_freshener(delta: float) -> void:
	if _freshener_pivot == null:
		return
	var spd_k := 0.35 + 0.65 * clampf(absf(forward_speed) / 8.0, 0.0, 1.0)
	var target_z := clampf(-steering * 1.7, -0.55, 0.55) * spd_k
	var target_x := clampf(-throttle_input * 0.28 * (1.0 if forward_speed >= -0.3 else -1.0), -0.32, 0.32) * spd_k
	var t := _shake_t
	var sway := sin(t * 2.3) * 0.045 + sin(t * 3.9 + 0.7) * 0.022
	_freshener_pivot.rotation.z = lerp_angle(_freshener_pivot.rotation.z, target_z + sway, 1.0 - exp(-4.5 * delta))
	_freshener_pivot.rotation.x = lerp_angle(_freshener_pivot.rotation.x, target_x + sway * 0.4, 1.0 - exp(-4.5 * delta))


func _update_audio(delta: float) -> void:
	_audio.update(delta, _shake_t, engine_on, _powertrain.starting, rpm, throttle_input, is_cold(), forward_speed, steer_input)
