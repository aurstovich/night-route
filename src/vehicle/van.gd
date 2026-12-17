class_name Van
extends VehicleBody3D
## Фургон «буханка»: физика VehicleBody3D, кабина от первого лица, фары,
## приборная панель, звук двигателя. Перед машины — локальная -Z.

signal engine_started
signal engine_stopped
signal engine_stalled
signal warning(text: String)
signal gear_changed(gear: int)
signal clutch_changed(pressed: bool)
signal lights_changed(mode)

const WHEEL_RADIUS := 0.36
const WHEEL_ATTACH_Y := 0.55
const TRACK_X := 0.84
const FRONT_Z := -1.28
const REAR_Z := 1.32

const MAX_FORWARD_FORCE := 1300.0
const REVERSE_FORCE := 700.0
const SERVICE_BRAKE := 55.0
const HANDBRAKE_FORCE := 130.0
const TOP_SPEED_KMH := 68.0
const REST_OFFSET := 0.052

# --- МКПП и холодный пуск
const GEAR_MAX_KMH := {-1: 16.0, 1: 18.0, 2: 33.0, 3: 49.0, 4: 68.0}
const GEAR_FADE_KMH := {-1: 10.0, 1: 11.0, 2: 23.0, 3: 37.0, 4: 50.0}
const GEAR_FORCE_N := {-1: 900.0, 1: 1500.0, 2: 1050.0, 3: 780.0, 4: 600.0}
const GEAR_LABELS := {-1: "R", 0: "N", 1: "1", 2: "2", 3: "3", 4: "4"}
const IDLE_RPM := 800.0
const REDLINE_RPM := 4200.0
const STALL_RPM := 700.0
const CRANK_BASE := 1.35
const CRANK_COLD_EXTRA := 0.75
const TEMP_COLD := 0.10
const TEMP_READY := 0.40
const TEMP_OPERATING := 0.55
const HEAT_RATE_IDLE := 0.020
const HEAT_RATE_LOAD := 0.028

const CAM_EYE := Vector3(-0.40, 1.50, -0.76)
const CAM_BASE_PITCH := -0.15
const CAM_PITCH_MIN := -0.70
const CAM_PITCH_MAX := 0.38
const CAM_YAW_LIMIT := 1.74
const LOOK_SENS := 0.0022

# --- управление / состояние
var controls_enabled := false
var look_enabled := false
var engine_on := false
var lights_mode := 0  # 0 — выкл, 1 — ближний, 2 — дальний
var wipers_on := true  # стеклоочистители (R — вкл/выкл)
var forward_speed := 0.0  # м/с, + вперёд
var speed_kmh := 0.0
var odometer := 0.0
var throttle_input := 0.0  # газ 0..1
var brake_input := 0.0  # тормоз 0..1
var steer_input := 0.0
var handbrake_on := false

# --- трансмиссия, ключи, прогрев
var gear := 0  # -1 R, 0 N, 1..4
var clutch_pressed := false
var clutch_engaged := 0.0  # 0 = выжато, 1 = отпущено (сглажено)
var rpm := 0.0
var coolant_temp := TEMP_COLD
var key_state := 0  # 0 — ключи на панели, 1 — взяты, 2 — в замке зажигания

var _starting := false
var _start_timer := 0.0
var _reverse_mode := false
var _steer_vis := 0.0
var _wheel_spin := 0.0
var _cam_yaw := 0.0
var _cam_pitch := 0.0
var _was_skid := 0.0
var _assist_speed := 0.0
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
var _key_dash: Node3D
var _key_ign: Node3D
var _gear_pivot: Node3D
var _pedal_clutch: Node3D
var _pedal_brake: Node3D
var _pedal_gas: Node3D
var _headlights: Array[SpotLight3D] = []
var _headlight_halos: Array[MeshInstance3D] = []
var _headlight_lens_mat: ShaderMaterial
var _tail_mat: ShaderMaterial
var _cab_light: OmniLight3D

var _engine_loop: AudioStreamPlayer
var _engine_sub: AudioStreamPlayer
var _engine_start_sfx: AudioStreamPlayer
var _engine_stop_sfx: AudioStreamPlayer
var _tire_loop: AudioStreamPlayer
var _cabin_loop: AudioStreamPlayer
var _wiper_player: AudioStreamPlayer
var _crank_player: AudioStreamPlayer
var _key_player: AudioStreamPlayer
var _audio_speed_smooth := 0.0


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
	box.size = Vector3(1.60, 0.80, 4.20)
	col.shape = box
	col.position = Vector3(0.0, 1.24, 0.0)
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
		w.wheel_radius = WHEEL_RADIUS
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
	# Стартер: прокрутка до схватывания (на холодную дольше)
	if _starting:
		if not (controls_enabled and Input.is_action_pressed("interact")):
			# ключ отпущен — стартер останавливается
			_starting = false
			_start_timer = 0.0
			rpm = 0.0
			if _crank_player != null:
				_crank_player.stop()
		else:
			_start_timer -= delta
			rpm = lerpf(rpm, 240.0 + sin(_shake_t * 37.0) * 30.0, 1.0 - exp(-10.0 * delta))
			if _start_timer <= 0.0:
				_starting = false
				engine_on = true
				rpm = 1600.0
				if _crank_player != null:
					_crank_player.stop()
				engine_started.emit()

	forward_speed = linear_velocity.dot(-global_transform.basis.z)
	speed_kmh = forward_speed * 3.6
	odometer += absf(forward_speed) * delta

	# Сцепление: зажато = разомкнуто, момент на колёса не идёт
	var want_clutch := controls_enabled and Input.is_action_pressed("clutch")
	if want_clutch != clutch_pressed:
		clutch_pressed = want_clutch
		clutch_changed.emit(clutch_pressed)
	var eng_target := 0.0 if (want_clutch or not controls_enabled) else 1.0
	var eng_rate := 16.0 if eng_target < clutch_engaged else 4.2
	clutch_engaged = move_toward(clutch_engaged, eng_target, eng_rate * delta)

	# Температура охлаждающей жидкости: прогрев и остывание
	if engine_on:
		var load_k := clampf(throttle_input, 0.0, 1.0) * 0.5 + clampf(absf(forward_speed) / 12.0, 0.0, 1.0) * 0.5
		var heat := lerpf(HEAT_RATE_IDLE, HEAT_RATE_LOAD, load_k)
		if speed_kmh > 25.0:
			heat *= 0.78
		coolant_temp = clampf(coolant_temp + heat * delta, 0.04, 1.0)
	else:
		coolant_temp = clampf(coolant_temp - 0.002 * delta, 0.04, 1.0)

	if not engine_on:
		engine_force = 0.0
		brake = 24.0
		steering = move_toward(steering, 0.0, 3.0 * delta)
		if not controls_enabled or not _starting:
			throttle_input = 0.0
			brake_input = 0.0
			steer_input = 0.0
			handbrake_on = false
		if not _starting:
			rpm = lerpf(rpm, 0.0, 1.0 - exp(-6.0 * delta))
		return

	# --- Ввод
	if controls_enabled:
		throttle_input = Input.get_action_strength("accel")
		brake_input = Input.get_action_strength("brake")
		steer_input = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
		handbrake_on = Input.is_action_pressed("handbrake")
	else:
		throttle_input = 0.0
		brake_input = 0.0
		steer_input = 0.0
		handbrake_on = false

	# Руль: положительное steering = влево
	var speed_ratio := clampf(speed_kmh / 60.0, 0.0, 1.0)
	var max_steer := lerpf(0.38, 0.09, speed_ratio)
	var steer_target := steer_input * max_steer
	var steer_rate := 2.6 if absf(steer_input) > 0.05 else 3.4
	steering = move_toward(steering, steer_target, steer_rate * delta)

	# --- Коробка передач, сцепление, двигатель
	var gk := absi(gear)
	var g_dir := 0.0
	if gear > 0:
		g_dir = 1.0
	elif gear == -1:
		g_dir = -1.0
	var cold := coolant_temp < TEMP_READY
	var warm_k := clampf((coolant_temp - TEMP_COLD) / (TEMP_READY - TEMP_COLD), 0.0, 1.0)
	var speed_in_gear := forward_speed * 3.6 * g_dir if gk > 0 else 0.0
	var wheel_rpm := 0.0
	if gk > 0:
		wheel_rpm = clampf(maxf(speed_in_gear, 0.0) / float(GEAR_MAX_KMH[gear]) * REDLINE_RPM, 0.0, REDLINE_RPM)
	var stall_rpm := STALL_RPM * (1.3 if cold else 1.0)
	var need_throttle := (0.22 if (gk == 1 or gear == -1) else 0.5) + (0.12 if cold else 0.0)
	# Сцепление отпущено на передаче, а оборотов мало: либо буксует (с газом), либо глохнет
	var launching := false
	if gk > 0 and clutch_engaged > 0.45:
		if speed_in_gear < -1.5 and absf(forward_speed) > 2.0:
			_stall_engine()
			return
		if wheel_rpm < stall_rpm:
			if throttle_input < need_throttle:
				_stall_engine()
				return
			launching = true

	# Обороты двигателя
	var target_rpm := IDLE_RPM
	if gk == 0 or clutch_engaged <= 0.08:
		target_rpm = IDLE_RPM + throttle_input * (REDLINE_RPM - IDLE_RPM) * 0.9
	elif launching:
		# пробуксовка сцепления при трогании
		target_rpm = maxf(IDLE_RPM + throttle_input * 1250.0, wheel_rpm + 250.0)
	else:
		target_rpm = maxf(wheel_rpm, IDLE_RPM * 0.55)
	var rpm_rate := 7.5 if target_rpm > rpm else 4.5
	rpm = lerpf(rpm, target_rpm, 1.0 - exp(-rpm_rate * delta))
	if cold and rpm < IDLE_RPM * 1.5:
		rpm += sin(_shake_t * 21.0) * 55.0 * delta
	rpm = clampf(rpm, 0.0, REDLINE_RPM * 1.03)

	# Тяга и тормоза
	var drive := 0.0
	var brk := 4.0
	if handbrake_on:
		brk = HANDBRAKE_FORCE
	elif brake_input > 0.02:
		brk = brake_input * SERVICE_BRAKE
	elif gk > 0 and clutch_engaged > 0.5 and throttle_input < 0.05:
		brk = 6.5  # торможение двигателем
	if gk > 0 and clutch_engaged > 0.02 and speed_in_gear >= -2.0:
		var max_kmh := float(GEAR_MAX_KMH[gear])
		var fade_kmh := float(GEAR_FADE_KMH[gear])
		var fade := 1.0
		if speed_in_gear > fade_kmh:
			fade = clampf(1.0 - (speed_in_gear - fade_kmh) / (max_kmh - fade_kmh), 0.05, 1.0)
		if speed_in_gear >= max_kmh:
			fade = 0.0
		var cold_factor := lerpf(0.58, 1.0, warm_k)
		if cold and throttle_input < 0.45:
			cold_factor *= 0.82
		drive = g_dir * throttle_input * float(GEAR_FORCE_N[gear]) * fade * cold_factor * clutch_engaged
		if launching:
			drive *= 0.85
	engine_force = -drive
	brake = brk

	# Лёгкая компенсация потери скорости в повороте: только продольная составляющая.
	_apply_cornering_assist(delta)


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
	brake = 10.0
	steering = 0.0
	_reverse_mode = false
	forward_speed = 0.0
	_assist_speed = 0.0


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
	var glass_dark := Models.c(Color(0.028, 0.04, 0.055), {"emission": Color(0.04, 0.055, 0.075), "emission_energy": 0.16})
	var snow_mat := Models.m("snowbank.png", {"color": Color(0.80, 0.84, 0.93)})
	var glass := MatLib.glass(Color(0.28, 0.36, 0.48, 0.10), 0.35)

	# --- кузов
	# нижняя часть (более широкая и длинная — «нос» выступает вперёд);
	# собирается из панелей без верхней грани, чтобы из кабины не просвечивал кузов
	MeshKit.box(root, Vector3(0.06, 0.62, 4.30), Vector3(-0.93, 0.72, 0.0), paint)
	MeshKit.box(root, Vector3(0.06, 0.62, 4.30), Vector3(0.93, 0.72, 0.0), paint)
	MeshKit.box(root, Vector3(1.92, 0.62, 0.06), Vector3(0, 0.72, -2.12), paint)
	MeshKit.box(root, Vector3(1.92, 0.62, 0.06), Vector3(0, 0.72, 2.12), paint)
	MeshKit.box(root, Vector3(1.92, 0.06, 4.30), Vector3(0, 0.44, 0.0), paint_dark)
	for sx in [-1.0, 1.0]:
		var fsx: float = float(sx)
		MeshKit.box(root, Vector3(0.055, 0.17, 4.22), Vector3(fsx * 0.962, 0.47, 0.0), rust)
		MeshKit.box(root, Vector3(0.03, 0.055, 4.24), Vector3(fsx * 0.948, 1.035, 0.0), paint_dark)
	# верхняя часть (кабина + грузовой отсек)
	MeshKit.box(root, Vector3(1.84, 0.88, 4.10), Vector3(0, 1.47, 0.05), paint)
	# крыша и снег
	MeshKit.box(root, Vector3(1.80, 0.13, 4.04), Vector3(0, 1.965, 0.05), paint_dark)
	MeshKit.box(root, Vector3(1.66, 0.075, 3.76), Vector3(0.02, 2.065, 0.10), snow_mat)
	MeshKit.box(root, Vector3(1.25, 0.06, 2.9), Vector3(-0.1, 2.12, -0.15), snow_mat)
	# передний бампер
	MeshKit.box(root, Vector3(2.04, 0.16, 0.13), Vector3(0, 0.52, -2.215), dark_metal)
	MeshKit.box(root, Vector3(1.0, 0.08, 0.04), Vector3(0, 0.66, -2.165), black)
	# решётка радиатора
	MeshKit.box(root, Vector3(0.86, 0.26, 0.04), Vector3(0, 1.0, -2.155), black)
	for i in 3:
		MeshKit.box(root, Vector3(0.76, 0.035, 0.03), Vector3(0, 0.92 + float(i) * 0.08, -2.175), dark_metal)
	# фары: окантовка + линзы (линза общая на обе)
	_headlight_lens_mat = MatLib.unlit_color(Color(1.0, 0.86, 0.62), 0.06)
	_headlight_lens_mat = _headlight_lens_mat.duplicate() as ShaderMaterial
	for sx in [-1.0, 1.0]:
		MeshKit.cyl(root, 0.15, 0.15, 0.05, Vector3(sx * 0.63, 1.0, -2.165), dark_metal, Vector3(PI * 0.5, 0, 0), 10)
		MeshKit.cyl(root, 0.118, 0.118, 0.045, Vector3(sx * 0.63, 1.0, -2.185), _headlight_lens_mat, Vector3(PI * 0.5, 0, 0), 10)
		# поворотники
		MeshKit.box(root, Vector3(0.14, 0.07, 0.04), Vector3(sx * 0.74, 0.83, -2.16), MatLib.unlit_color(Color(1.0, 0.55, 0.15), 0.25))
	# номер
	MeshKit.quad(root, Vector2(0.40, 0.115), Vector3(0, 0.52, -2.285), MatLib.unlit_tex("plate.png", 0.55), Vector3(0, PI, 0))
	# низ передних крыльев/арки
	for sx in [-1.0, 1.0]:
		MeshKit.box(root, Vector3(0.06, 0.16, 0.95), Vector3(sx * 0.965, 0.52, -1.28), rust)

	# --- стёкла (внешние тёмные панели; односторонние — изнутри не видны)
	# лобовое
	MeshKit.quad(root, Vector2(1.66, 0.72), Vector3(0, 1.48, -1.985), glass_dark, Vector3(0, PI, 0))
	MeshKit.quad(root, Vector2(1.64, 0.70), Vector3(0, 1.48, -1.998), glass, Vector3(0, PI, 0))
	# боковые окна (3 на борт)
	var side_windows := [
		{"z": -1.03, "w": 0.92, "h": 0.54},
		{"z": 0.04, "w": 0.78, "h": 0.54},
		{"z": 1.25, "w": 0.86, "h": 0.54},
	]
	for sx in [-1.0, 1.0]:
		var rot_y := -PI * 0.5 if sx < 0.0 else PI * 0.5  # лицом наружу
		for sw in side_windows:
			var cx: float = sx * 0.926
			MeshKit.quad(root, Vector2(sw["w"], sw["h"]), Vector3(cx, 1.51, sw["z"]), glass_dark, Vector3(0, rot_y, 0))
		# прозрачное стекло в передней двери (видно из кабины)
		MeshKit.quad(root, Vector2(0.96, 0.56), Vector3(sx * 0.90, 1.53, -1.03), glass, Vector3(0, rot_y, 0))
		# молдинг и ручки
		MeshKit.box(root, Vector3(0.015, 0.055, 4.18), Vector3(sx * 0.964, 1.045, 0.0), paint_dark)
		MeshKit.box(root, Vector3(0.02, 1.06, 0.022), Vector3(sx * 0.964, 0.98, -0.47), paint_dark)
		MeshKit.box(root, Vector3(0.035, 0.035, 0.14), Vector3(sx * 0.972, 1.10, -0.62), dark_metal)
		# зеркало боковое
		MeshKit.box(root, Vector3(0.05, 0.05, 0.18), Vector3(sx * 1.0, 1.44, -1.72), dark_metal)
		MeshKit.box(root, Vector3(0.07, 0.17, 0.11), Vector3(sx * 1.06, 1.47, -1.75), black)
	# задние окна и двери
	for sx in [-1.0, 1.0]:
		MeshKit.quad(root, Vector2(0.60, 0.48), Vector3(sx * 0.42, 1.52, 2.156), glass_dark)
	MeshKit.box(root, Vector3(0.02, 1.44, 0.02), Vector3(0, 1.32, 2.152), paint_dark)
	MeshKit.box(root, Vector3(2.0, 0.15, 0.11), Vector3(0, 0.50, 2.20), dark_metal)
	MeshKit.quad(root, Vector2(0.40, 0.115), Vector3(0, 0.68, 2.162), MatLib.unlit_tex("plate.png", 0.35))
	_tail_mat = MatLib.unlit_color(Color(0.95, 0.16, 0.10), 0.3)
	_tail_mat = _tail_mat.duplicate() as ShaderMaterial
	for sx in [-1.0, 1.0]:
		MeshKit.box(root, Vector3(0.14, 0.10, 0.035), Vector3(sx * 0.78, 0.86, 2.162), _tail_mat)
	# «дворники» на лобовом стекле (анимированные, качаются по стеклу)
	var wiper_x := [-0.45, 0.15]
	for i in 2:
		var wp := Node3D.new()
		wp.position = Vector3(wiper_x[i], 1.13, -2.006)
		wp.rotation.z = 1.42
		root.add_child(wp)
		MeshKit.box(wp, Vector3(0.018, 0.46, 0.018), Vector3(0, 0.23, 0), black)
		MeshKit.box(wp, Vector3(0.040, 0.36, 0.010), Vector3(-0.014, 0.27, -0.013), Models.c(Color(0.035, 0.035, 0.04)))
		_wiper_pivots.append(wp)

	# --- салон «буханки» по референсу УАЗ-452
	var paint_in := paint                                     # металл салона в цвет кузова (олива)
	var paint_in_dark := paint_dark
	var plastic_black := Models.c(Color(0.045, 0.045, 0.05))
	var plastic_dark := Models.c(Color(0.085, 0.085, 0.088))
	var chrome_dull := Models.c(Color(0.36, 0.37, 0.36))
	var headliner_mat := Models.c(Color(0.44, 0.44, 0.42))
	var pad_mat := Models.c(Color(0.09, 0.09, 0.098))
	var door_vinyl := Models.c(Color(0.135, 0.145, 0.155))    # серые дверные карты
	var door_vinyl_dark := Models.c(Color(0.105, 0.112, 0.12))
	var seat_vinyl := Models.m("seat_vinyl.png", {"vertex_color": false, "color": Color(0.95, 0.95, 0.97)})
	var seat_fabric := Models.m("seat_fabric.png", {"vertex_color": false, "color": Color(0.96, 0.96, 0.98)})
	var carpet_tex := Models.m("carpet_grey.png", {"vertex_color": false, "color": Color(0.92, 0.92, 0.94)})
	var floor_tex := Models.m("floor_rubber.png", {"vertex_color": false})
	var piping := Models.c(Color(0.58, 0.59, 0.58))

	# пол, потолок, задняя перегородка
	MeshKit.box(root, Vector3(1.80, 0.05, 2.20), Vector3(0, 0.74, -0.85), floor_tex)
	MeshKit.box(root, Vector3(1.72, 0.06, 2.40), Vector3(0, 1.878, -0.78), headliner_mat)
	MeshKit.box(root, Vector3(1.74, 1.04, 0.07), Vector3(0, 1.27, 0.36), paint_in)

	# боковины кабины: серые дверные карты + кузовной металл стоек
	for sx in [-1.0, 1.0]:
		var fsx: float = float(sx)
		var xw: float = fsx * 0.895
		# дверная карта (тёмно-серый винил) с выштамповкой
		MeshKit.box(root, Vector3(0.045, 0.53, 1.38), Vector3(xw, 0.985, -1.13), door_vinyl)
		MeshKit.box(root, Vector3(0.022, 0.30, 1.16), Vector3(xw + fsx * 0.028, 0.975, -1.10), door_vinyl_dark)
		# подоконник в цвет кузова
		MeshKit.box(root, Vector3(0.07, 0.05, 1.32), Vector3(xw, 1.255, -1.15), paint_in)
		# передний угол (между стойкой и окном двери)
		MeshKit.box(root, Vector3(0.06, 1.17, 0.42), Vector3(xw, 1.305, -1.77), paint_in)
		# центральная стойка
		MeshKit.box(root, Vector3(0.07, 1.17, 0.18), Vector3(xw, 1.305, -0.45), paint_in)
		# верхняя перекладина над окном
		MeshKit.box(root, Vector3(0.06, 0.11, 1.12), Vector3(xw, 1.865, -1.14), paint_in)
		# задняя часть борта (грузовой отсек)
		MeshKit.box(root, Vector3(0.06, 1.17, 2.85), Vector3(xw, 1.305, 0.94), paint_in)
		# форточка передней двери
		MeshKit.box(root, Vector3(0.028, 0.56, 0.028), Vector3(fsx * 0.886, 1.53, -1.40), plastic_black)
		MeshKit.box(root, Vector3(0.034, 0.045, 0.07), Vector3(fsx * 0.884, 1.30, -1.40), plastic_black)
		# ручка двери (скоба на ножках)
		MeshKit.box(root, Vector3(0.05, 0.032, 0.17), Vector3(fsx * 0.850, 1.145, -1.02), plastic_black)
		MeshKit.box(root, Vector3(0.04, 0.045, 0.035), Vector3(fsx * 0.868, 1.17, -1.085), plastic_dark)
		MeshKit.box(root, Vector3(0.04, 0.045, 0.035), Vector3(fsx * 0.868, 1.17, -0.955), plastic_dark)
		# стеклоподъёмник
		MeshKit.cyl(root, 0.026, 0.026, 0.03, Vector3(fsx * 0.856, 1.085, -0.66), plastic_dark, Vector3(0, 0, PI * 0.5), 8)
		MeshKit.box(root, Vector3(0.028, 0.024, 0.105), Vector3(fsx * 0.850, 1.072, -0.612), plastic_black, Vector3(0.4, 0, 0))
		MeshKit.sphere(root, 0.025, Vector3(fsx * 0.842, 1.058, -0.562), plastic_black, 8, 5)

	# передние стойки, козырёк крыши и резиновый уплотнитель лобового
	for sx in [-1.0, 1.0]:
		var fsx2: float = float(sx)
		MeshKit.box(root, Vector3(0.10, 1.16, 0.10), Vector3(fsx2 * 0.87, 1.31, -1.93), paint_in)
		MeshKit.box(root, Vector3(0.06, 1.12, 0.07), Vector3(fsx2 * 0.887, 1.33, -1.845), paint_in)
		MeshKit.box(root, Vector3(0.030, 0.74, 0.03), Vector3(fsx2 * 0.828, 1.48, -1.972), plastic_black)
	MeshKit.box(root, Vector3(1.80, 0.075, 0.11), Vector3(0, 1.892, -1.93), paint_in)
	MeshKit.box(root, Vector3(1.70, 0.040, 0.05), Vector3(0, 1.838, -1.962), plastic_black)
	# зеркало заднего вида
	MeshKit.box(root, Vector3(0.26, 0.085, 0.04), Vector3(0, 1.775, -1.80), plastic_black)
	MeshKit.quad(root, Vector2(0.22, 0.058), Vector3(0, 1.775, -1.778), MatLib.glass(Color(0.35, 0.45, 0.55, 0.45), 0.8))
	# плафон потолочный
	MeshKit.box(root, Vector3(0.19, 0.03, 0.09), Vector3(0, 1.845, -0.78), plastic_dark)
	MeshKit.box(root, Vector3(0.15, 0.035, 0.06), Vector3(0, 1.842, -0.78), MatLib.unlit_color(Color(1.0, 0.86, 0.62), 0.55))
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

	# розетка рулевой колонки на панели
	MeshKit.box(root, Vector3(0.11, 0.11, 0.02), Vector3(-0.44, 0.978, -1.494), plastic_black)
	# блок отопителя под торпедо справа, у моторного щита (светлый пластик)
	var heater_plastic := Models.c(Color(0.46, 0.47, 0.45))
	MeshKit.box(root, Vector3(0.23, 0.16, 0.18), Vector3(0.70, 0.86, -1.43), heater_plastic)
	MeshKit.box(root, Vector3(0.25, 0.03, 0.20), Vector3(0.70, 0.945, -1.43), heater_plastic)
	MeshKit.cyl(root, 0.040, 0.040, 0.03, Vector3(0.655, 0.875, -1.328), plastic_dark, Vector3(PI * 0.5, 0, 0), 10)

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

	# --- рычаги: тонкие, растут с пола на свободной площадке перед кожухом
	# рычаг КПП: слева, высокий, с чёрным шаром (ходит по схеме передач)
	MeshKit.cyl(root, 0.022, 0.028, 0.020, Vector3(-0.135, 0.775, -1.415), plastic_black, Vector3.ZERO, 8)
	_gear_pivot = Node3D.new()
	_gear_pivot.position = Vector3(-0.135, 0.778, -1.415)
	root.add_child(_gear_pivot)
	MeshKit.cyl(_gear_pivot, 0.008, 0.011, 0.4979, Vector3(-0.0075, 0.1985, 0.150), paint_in, Vector3(0.6475, 0, 0.0301), 6)
	MeshKit.sphere(_gear_pivot, 0.034, Vector3(-0.014, 0.394, 0.297), plastic_black, 10, 6)
	# рычаг раздатки: по центру, тонкий, в чёрном гофрированном чехле у пола
	MeshKit.cyl(root, 0.008, 0.0105, 0.4172, Vector3(0.0275, 0.9575, -1.294), paint_in, Vector3(0.5335, 0, -0.036), 6)
	MeshKit.cyl(root, 0.020, 0.034, 0.085, Vector3(0.0216, 0.8167, -1.377), plastic_black, Vector3(0.5335, 0, -0.036), 8)
	MeshKit.cyl(root, 0.015, 0.021, 0.045, Vector3(0.0234, 0.8597, -1.352), plastic_dark, Vector3(0.5335, 0, -0.036), 8)
	MeshKit.sphere(root, 0.028, Vector3(0.035, 1.139, -1.187), plastic_black, 10, 6)
	# тонкий рычаг справа, с лёгким наклоном вправо
	MeshKit.cyl(root, 0.006, 0.008, 0.487, Vector3(0.085, 0.9705, -1.271), paint_in, Vector3(0.6587, 0, -0.0205), 6)
	MeshKit.cyl(root, 0.014, 0.019, 0.018, Vector3(0.08, 0.774, -1.42), plastic_black, Vector3.ZERO, 8)
	MeshKit.sphere(root, 0.024, Vector3(0.090, 1.165, -1.120), plastic_black, 8, 5)

	# --- сиденья: чёрный дерматин с серой тканевой вставкой и светлым кантом
	for sx in [-0.44, 0.46]:
		var fsx3: float = float(sx)
		MeshKit.box(root, Vector3(0.34, 0.09, 0.34), Vector3(fsx3, 0.80, -0.62), plastic_dark)
		# подушка
		MeshKit.box(root, Vector3(0.48, 0.14, 0.50), Vector3(fsx3, 0.935, -0.62), seat_vinyl)
		MeshKit.box(root, Vector3(0.33, 0.028, 0.36), Vector3(fsx3, 1.004, -0.60), seat_fabric)
		MeshKit.box(root, Vector3(0.018, 0.014, 0.44), Vector3(fsx3 - 0.175, 1.007, -0.62), piping)
		MeshKit.box(root, Vector3(0.018, 0.014, 0.44), Vector3(fsx3 + 0.175, 1.007, -0.62), piping)
		# спинка
		var back := Node3D.new()
		back.position = Vector3(fsx3, 1.27, -0.36)
		back.rotation.x = 0.12
		root.add_child(back)
		MeshKit.box(back, Vector3(0.48, 0.70, 0.12), Vector3.ZERO, seat_vinyl)
		MeshKit.box(back, Vector3(0.33, 0.56, 0.022), Vector3(0, 0.01, 0.066), seat_fabric)
		MeshKit.box(back, Vector3(0.018, 0.64, 0.016), Vector3(-0.175, 0.0, 0.068), piping)
		MeshKit.box(back, Vector3(0.018, 0.64, 0.016), Vector3(0.175, 0.0, 0.068), piping)
		MeshKit.box(back, Vector3(0.37, 0.016, 0.016), Vector3(0, 0.325, 0.068), piping)

	# колёса (визуальные)
	var wheel_defs := [
		Vector3(-TRACK_X, WHEEL_RADIUS, FRONT_Z), Vector3(TRACK_X, WHEEL_RADIUS, FRONT_Z),
		Vector3(-TRACK_X, WHEEL_RADIUS, REAR_Z), Vector3(TRACK_X, WHEEL_RADIUS, REAR_Z),
	]
	for i in wheel_defs.size():
		var pivot := Node3D.new()
		pivot.position = wheel_defs[i]
		root.add_child(pivot)
		var spin := Node3D.new()
		pivot.add_child(spin)
		MeshKit.cyl(spin, WHEEL_RADIUS, WHEEL_RADIUS, 0.24, Vector3.ZERO, black, Vector3(0, 0, PI * 0.5), 12)
		MeshKit.cyl(spin, 0.17, 0.17, 0.25, Vector3.ZERO, Models.c(Color(0.24, 0.25, 0.26)), Vector3(0, 0, PI * 0.5), 10)
		MeshKit.box(spin, Vector3(0.26, 0.055, 0.08), Vector3.ZERO, dark_metal)
		_wheel_pivots.append(pivot)
		_wheel_spins.append(spin)

	# --- фары (источники света) и ореолы
	for sx in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.position = Vector3(sx * 0.60, 1.02, -2.28)
		spot.light_color = Color(1.0, 0.84, 0.60)
		spot.light_energy = 0.0
		spot.spot_range = 42.0
		spot.spot_angle = 30.0
		spot.spot_attenuation = 0.9
		spot.spot_angle_attenuation = 1.1
		spot.light_volumetric_fog_energy = 1.8
		spot.light_specular = 0.0
		spot.shadow_enabled = false
		spot.visible = false
		root.add_child(spot)
		_headlights.append(spot)
		var halo := MeshKit.make_halo(root, Vector3(sx * 0.63, 1.0, -2.27), Color(1.0, 0.80, 0.50, 0.85), 1.35)
		halo.visible = false
		_headlight_halos.append(halo)

	# свет в кабине (подсветка приборов)
	_cab_light = OmniLight3D.new()
	_cab_light.position = Vector3(0.0, 1.66, -0.95)
	_cab_light.light_color = Color(0.86, 0.88, 0.74)
	_cab_light.light_energy = 0.8
	_cab_light.omni_range = 2.7
	_cab_light.omni_attenuation = 1.6
	_cab_light.light_volumetric_fog_energy = 0.0
	_cab_light.shadow_enabled = false
	_cab_light.light_specular = 0.0
	root.add_child(_cab_light)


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
	_engine_loop = _make_player(AudioLib.sfx("engine_loop.wav", true), "engine_loop")
	_engine_sub = _make_player(AudioLib.sfx("engine_loop.wav", true), "engine_sub")
	_engine_start_sfx = _make_player(AudioLib.sfx("engine_start.wav"), "engine_start")
	_engine_stop_sfx = _make_player(AudioLib.sfx("engine_stop.wav"), "engine_stop")
	_tire_loop = _make_player(AudioLib.sfx("tire_snow_loop.wav", true), "tire_snow")
	_cabin_loop = _make_player(AudioLib.sfx("cabin_rattle_loop.wav", true), "cabin_rattle")
	_wiper_player = _make_player(AudioLib.sfx("wiper_sweep.wav"), "wiper")
	_crank_player = _make_player(AudioLib.sfx("engine_crank.wav", true), "engine_crank")
	_key_player = _make_player(AudioLib.sfx("key_jingle.wav"), "key_jingle")
	for p in [_engine_loop, _engine_sub, _tire_loop, _cabin_loop]:
		if p != null and p.stream != null:
			p.volume_db = -60.0


func _make_player(stream: AudioStream, node_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = "SFX"
	p.stream = stream
	p.volume_db = 0.0
	add_child(p)
	p.add_to_group("pausable_audio")
	return p


# ================================================================ УПРАВЛЕНИЕ
# ================================================================ УПРАВЛЕНИЕ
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
		amp = 0.20 + clampf(absf(forward_speed) / 10.0, 0.0, 1.0) * 0.80 + clampf((rpm - IDLE_RPM) / 3200.0, 0.0, 0.35)
	elif _starting:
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


# ================================================================ ДВИГАТЕЛЬ И ТРАНСМИССИЯ
func is_cold() -> bool:
	return coolant_temp < TEMP_READY


func get_status() -> Dictionary:
	return {
		"engine_on": engine_on,
		"cranking": _starting,
		"gear": gear,
		"clutch_pressed": clutch_pressed,
		"rpm": rpm,
		"temp": coolant_temp,
		"cold": is_cold(),
		"key_state": key_state,
	}


func _refresh_key_visuals() -> void:
	if _key_dash != null:
		_key_dash.visible = (key_state == 0)
	if _key_ign != null:
		_key_ign.visible = (key_state >= 2)


func prepare_cold_start() -> void:
	## Сброс всего в состояние «холодная машина, ключи на торпедо».
	engine_on = false
	_starting = false
	_start_timer = 0.0
	gear = 0
	clutch_pressed = false
	clutch_engaged = 0.0
	rpm = 0.0
	throttle_input = 0.0
	brake_input = 0.0
	steer_input = 0.0
	handbrake_on = false
	coolant_temp = TEMP_COLD
	key_state = 0
	_refresh_key_visuals()
	for p in [_engine_loop, _engine_sub, _tire_loop, _cabin_loop, _wiper_player, _crank_player]:
		if p != null:
			p.stop()
	_wiper_phase = 0.0
	gear_changed.emit(gear)


func debug_set_running() -> void:
	## Для отладочных кадров/скриптов: машина уже прогрета и заведена.
	key_state = 2
	_refresh_key_visuals()
	engine_on = true
	_starting = false
	_start_timer = 0.0
	coolant_temp = TEMP_OPERATING
	gear = 0
	clutch_pressed = false
	clutch_engaged = 1.0
	rpm = IDLE_RPM


func take_keys() -> bool:
	if key_state != 0:
		return false
	key_state = 1
	_refresh_key_visuals()
	if _key_player != null and _key_player.stream != null:
		_key_player.pitch_scale = 1.0
		_key_player.play()
	return true


func insert_key() -> bool:
	if key_state != 1:
		return false
	key_state = 2
	_refresh_key_visuals()
	if _key_player != null and _key_player.stream != null:
		_key_player.pitch_scale = 1.18
		_key_player.play()
	return true


func shift_to(g: int) -> String:
	## Попытка включить передачу (g: -1 R, 0 N, 1..4). Возвращает текст ошибки или "".
	if g != -1 and (g < 0 or g > 4):
		return ""
	if g == gear:
		return ""
	if not (controls_enabled and Input.is_action_pressed("clutch")):
		var msg := "Выжмите сцепление (Shift)"
		warning.emit(msg)
		return msg
	if _starting:
		return ""
	if g == -1 and forward_speed > 3.0:
		var msg2 := "Остановитесь, чтобы включить заднюю"
		warning.emit(msg2)
		return msg2
	if g > 0 and forward_speed < -3.0:
		var msg3 := "Остановитесь, чтобы включить передачу вперёд"
		warning.emit(msg3)
		return msg3
	if g > 0 and speed_kmh > float(GEAR_MAX_KMH[g]) + 3.0:
		var msg4 := "Слишком быстро для передачи %d" % g
		warning.emit(msg4)
		return msg4
	gear = g
	gear_changed.emit(gear)
	return ""


func start_engine() -> bool:
	## Поворот ключа: стартер крутит, двигатель схватывается не сразу.
	if engine_on or _starting:
		return false
	if key_state < 2:
		warning.emit("Сначала вставьте ключ в зажигание")
		return false
	if gear != 0 and not (controls_enabled and Input.is_action_pressed("clutch")):
		warning.emit("Выжмите сцепление (Shift), чтобы завестись")
		return false
	_starting = true
	var cold_k := clampf((TEMP_READY - coolant_temp) / (TEMP_READY - TEMP_COLD), 0.0, 1.0)
	_start_timer = CRANK_BASE + CRANK_COLD_EXTRA * cold_k
	if _crank_player != null and _crank_player.stream != null:
		_crank_player.play()
	return true


func stop_engine() -> void:
	var was_on := engine_on or _starting
	engine_on = false
	_starting = false
	_start_timer = 0.0
	if _crank_player != null:
		_crank_player.stop()
	for p in [_engine_loop, _engine_sub, _tire_loop, _cabin_loop, _wiper_player]:
		if p != null:
			p.stop()
	_wiper_phase = 0.0
	if was_on and _engine_stop_sfx != null and _engine_stop_sfx.stream != null:
		_engine_stop_sfx.play()
	set_lights(0)
	if was_on:
		engine_stopped.emit()


func _stall_engine() -> void:
	## Двигатель заглох (бросили сцепление на малых оборотах и т. п.).
	if not engine_on:
		return
	engine_on = false
	_starting = false
	_start_timer = 0.0
	if _engine_loop != null:
		_engine_loop.stop()
	if _engine_sub != null:
		_engine_sub.stop()
	if _tire_loop != null:
		_tire_loop.stop()
	if _cabin_loop != null:
		_cabin_loop.stop()
	_wiper_phase = 0.0
	if _engine_stop_sfx != null and _engine_stop_sfx.stream != null:
		_engine_stop_sfx.play()
	set_lights(0)
	engine_stopped.emit()
	engine_stalled.emit()
	warning.emit("Двигатель заглох!")


func is_starting() -> bool:
	return _starting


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
			var tilt := deg_to_rad(-4.6) if m == 1 else deg_to_rad(-1.8)
			spot.rotation = Vector3(tilt, sx * 0.055, 0.0)
			spot.light_energy = 11.0 if m == 1 else 18.0
			spot.spot_range = 42.0 if m == 1 else 64.0
			spot.spot_angle = 32.0 if m == 1 else 28.0
			spot.light_volumetric_fog_energy = 1.5 if m == 1 else 2.3
			spot.light_color = Color(1.0, 0.84, 0.60) if m == 1 else Color(1.0, 0.90, 0.72)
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
	elif _wiper_player != null:
		_wiper_player.stop()


# ================================================================ ПРОЦЕСС
func _process(delta: float) -> void:
	# Анимация колёс и руля
	var target_steer_vis := steering if engine_on else 0.0
	_steer_vis = lerpf(_steer_vis, target_steer_vis, 1.0 - exp(-12.0 * delta))
	if _wheel_pivots.size() >= 4:
		_wheel_spin += forward_speed * delta / WHEEL_RADIUS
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
		var key_turn := -0.55 if _starting else 0.0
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
	# Рычаг КПП: ходит по схеме передач (N — нейтраль, 1/2 — вперёд, 3/4 — назад, R — вправо-назад)
	if _gear_pivot != null:
		var gt := Vector3.ZERO
		match gear:
			1:
				gt = Vector3(-0.10, 0.0, 0.085)
			2:
				gt = Vector3(-0.10, 0.0, -0.085)
			3:
				gt = Vector3(0.075, 0.0, 0.085)
			4:
				gt = Vector3(0.075, 0.0, -0.085)
			-1:
				gt = Vector3(0.06, 0.0, -0.15)
		var gr := 1.0 - exp(-14.0 * delta)
		_gear_pivot.rotation.x = lerpf(_gear_pivot.rotation.x, gt.x, gr)
		_gear_pivot.rotation.z = lerpf(_gear_pivot.rotation.z, gt.z, gr)
	# Подсветка кабины: горит, когда активна
	if _cab_light != null and cab_camera != null:
		_cab_light.visible = cab_camera.current or engine_on
	_update_wipers(delta)
	_update_freshener(delta)
	_update_camera_shake(delta)
	_update_audio(delta)


func _update_wipers(delta: float) -> void:
	if _wiper_pivots.is_empty():
		return
	var k_target := 0.0
	if engine_on and wipers_on:
		var prev := _wiper_phase
		_wiper_phase = fmod(_wiper_phase + delta / 1.35, 1.0)
		# звук взмаха — когда дворники трогаются с места
		if prev < 0.07 and _wiper_phase >= 0.07:
			if _wiper_player != null and _wiper_player.stream != null:
				_wiper_player.play()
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
	_audio_speed_smooth = lerpf(_audio_speed_smooth, absf(forward_speed), 1.0 - exp(-4.0 * delta))
	if _crank_player != null and _crank_player.stream != null:
		if _starting:
			if not _crank_player.playing:
				_crank_player.play()
		elif _crank_player.playing:
			_crank_player.stop()
	if _engine_loop != null and _engine_loop.stream != null:
		if engine_on:
			if not _engine_loop.playing:
				_engine_loop.play()
			if _engine_sub != null and _engine_sub.stream != null and not _engine_sub.playing:
				_engine_sub.play()
			var rn := clampf(rpm / REDLINE_RPM, 0.0, 1.0)
			var pitch := 0.62 + rn * 1.05 + throttle_input * 0.05
			if is_cold() and rpm < 1400.0:
				pitch += sin(_shake_t * 17.0) * 0.012
			_engine_loop.pitch_scale = clampf(pitch, 0.55, 1.85)
			var vol := lerpf(-16.0, -5.5, clampf(rn * 0.7 + throttle_input * 0.4, 0.0, 1.0))
			if is_cold():
				vol -= 1.5
			_engine_loop.volume_db = lerpf(_engine_loop.volume_db, vol, 1.0 - exp(-8.0 * delta))
			if _engine_sub != null and _engine_sub.stream != null:
				_engine_sub.pitch_scale = _engine_loop.pitch_scale * 0.5
				_engine_sub.volume_db = lerpf(_engine_sub.volume_db, vol - 7.0, 1.0 - exp(-8.0 * delta))
		else:
			_engine_loop.volume_db = lerpf(_engine_loop.volume_db, -50.0, 1.0 - exp(-10.0 * delta))
			if _engine_loop.volume_db < -45.0 and _engine_loop.playing:
				_engine_loop.stop()
			if _engine_sub != null:
				_engine_sub.volume_db = lerpf(_engine_sub.volume_db, -50.0, 1.0 - exp(-10.0 * delta))
				if _engine_sub.volume_db < -45.0 and _engine_sub.playing:
					_engine_sub.stop()
	if _tire_loop != null and _tire_loop.stream != null:
		if engine_on and _audio_speed_smooth > 1.0:
			if not _tire_loop.playing:
				_tire_loop.play()
			var k := clampf(_audio_speed_smooth / 16.0, 0.0, 1.0)
			_tire_loop.volume_db = lerpf(_tire_loop.volume_db, lerpf(-26.0, -11.0, k), 1.0 - exp(-6.0 * delta))
			_tire_loop.pitch_scale = 0.85 + 0.3 * k
		elif _tire_loop.playing:
			_tire_loop.volume_db = lerpf(_tire_loop.volume_db, -50.0, 1.0 - exp(-8.0 * delta))
			if _tire_loop.volume_db < -45.0:
				_tire_loop.stop()
	# Тихий скрип пластика салона на ходу
	if _cabin_loop != null and _cabin_loop.stream != null:
		if engine_on and _audio_speed_smooth > 1.5:
			if not _cabin_loop.playing:
				_cabin_loop.play()
			var ck := clampf(_audio_speed_smooth / 14.0, 0.0, 1.0)
			var cvol := lerpf(-31.0, -19.0, ck) + absf(steer_input) * 1.5
			_cabin_loop.volume_db = lerpf(_cabin_loop.volume_db, cvol, 1.0 - exp(-5.0 * delta))
			_cabin_loop.pitch_scale = 0.88 + 0.28 * ck
		elif _cabin_loop.playing:
			_cabin_loop.volume_db = lerpf(_cabin_loop.volume_db, -52.0, 1.0 - exp(-8.0 * delta))
			if _cabin_loop.volume_db < -46.0:
				_cabin_loop.stop()
