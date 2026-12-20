class_name VanPowertrain
extends RefCounted
## Физическая модель силовой установки «буханки»: двигатель (обороты, прогрев,
## холодный пуск, заглохание), сцепление, механическая КПП (передаточные числа,
## потолки скорости и тяга по передачам), стартер, расчёт продольной силы и
## тормоза. Не читает ввод, не работает со звуком и визуалом: Van передаёт сюда
## органы управления и скорость кузова, а получает обороты, силы, состояние и
## события шага («завёлся» / «заглох»). Константы подобраны под текущие ощущения
## управления — менять их без необходимости не нужно.

const SERVICE_BRAKE := 55.0
const HANDBRAKE_FORCE := 130.0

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

# --- состояние силовой установки
var engine_on := false
var starting := false
var start_timer := 0.0
var gear := 0                   # -1 R, 0 N, 1..4
var clutch_pressed := false
var clutch_engaged := 0.0       # 0 = выжато, 1 = отпущено (сглажено)
var rpm := 0.0
var coolant_temp := TEMP_COLD
var forward_speed := 0.0        # м/с, + вперёд
var speed_kmh := 0.0
var throttle_input := 0.0       # газ 0..1
var brake_input := 0.0          # тормоз 0..1
var steer_input := 0.0
var handbrake_on := false

# --- результат последнего шага update() (для VehicleBody3D в Van)
var drive_force := 0.0          # тяга вдоль курса: + вперёд (engine_force = -drive_force)
var brake_force := 4.0
var steering_target := 0.0      # целевой угол руля, рад (положительный — влево)
var steering_rate := 3.4        # скорость доводки руля, рад/с


func is_cold() -> bool:
	return coolant_temp < TEMP_READY


func reset_cold() -> void:
	## Сброс в состояние «холодная машина»: двигатель заглушен, передачи нет.
	engine_on = false
	starting = false
	start_timer = 0.0
	gear = 0
	clutch_pressed = false
	clutch_engaged = 0.0
	rpm = 0.0
	throttle_input = 0.0
	brake_input = 0.0
	steer_input = 0.0
	handbrake_on = false
	coolant_temp = TEMP_COLD
	drive_force = 0.0
	brake_force = 4.0


func debug_set_running() -> void:
	## Для отладочных кадров/скриптов: машина уже прогрета и заведена.
	engine_on = true
	starting = false
	start_timer = 0.0
	coolant_temp = TEMP_OPERATING
	gear = 0
	clutch_pressed = false
	clutch_engaged = 1.0
	rpm = IDLE_RPM


func force_neutral() -> bool:
	## Поставить рычаг КПП в нейтраль. Возвращает true, если передача была включена.
	if gear == 0:
		return false
	gear = 0
	return true


func begin_start() -> bool:
	## Поворот ключа: стартер крутит, двигатель схватывается не сразу.
	## Проверки ключа/сцепления — на стороне Van; здесь только состояние агрегата.
	if engine_on or starting:
		return false
	starting = true
	var cold_k := clampf((TEMP_READY - coolant_temp) / (TEMP_READY - TEMP_COLD), 0.0, 1.0)
	start_timer = CRANK_BASE + CRANK_COLD_EXTRA * cold_k
	return true


func stop() -> bool:
	## Заглушить двигатель. Возвращает true, если двигатель работал (или крутил стартер).
	var was_on := engine_on or starting
	engine_on = false
	starting = false
	start_timer = 0.0
	return was_on


func stall() -> bool:
	## Заглох. Возвращает true, если двигатель действительно работал.
	if not engine_on:
		return false
	engine_on = false
	starting = false
	start_timer = 0.0
	return true


func check_shift(g: int, speed_kmh_now: float, forward_speed_now: float, clutch_ok: bool) -> String:
	## Проверка возможности включить передачу (g: -1 R, 0 N, 1..4).
	## Возвращает текст ошибки или "" (пустая строка — можно переключать).
	if g != -1 and (g < 0 or g > 4):
		return ""
	if g == gear:
		return ""
	if not clutch_ok:
		return "Выжмите сцепление (Shift)"
	if starting:
		return ""
	if g == -1 and forward_speed_now > 3.0:
		return "Остановитесь, чтобы включить заднюю"
	if g > 0 and forward_speed_now < -3.0:
		return "Остановитесь, чтобы включить передачу вперёд"
	if g > 0 and speed_kmh_now > float(GEAR_MAX_KMH[g]) + 3.0:
		return "Слишком быстро для передачи %d" % g
	return ""


func update(delta: float, t: float, fwd_speed_now: float, crank_held: bool, controls_on: bool,
		throttle: float, brake_in: float, steer_in: float, handbrake_in: bool,
		parking: bool, clutch_in: bool) -> Dictionary:
	## Один шаг физики. t — время для вибрации на холодную и при прокрутке стартером.
	## Возвращает события шага: {"started": bool, "stalled": bool}.
	var ev := {"started": false, "stalled": false}
	# Стартер: прокрутка до схватывания; ключ отпущен — стартер останавливается
	if starting:
		if not crank_held:
			starting = false
			start_timer = 0.0
			rpm = 0.0
		else:
			start_timer -= delta
			rpm = lerpf(rpm, 240.0 + sin(t * 37.0) * 30.0, 1.0 - exp(-10.0 * delta))
			if start_timer <= 0.0:
				starting = false
				engine_on = true
				rpm = 1600.0
				ev["started"] = true

	forward_speed = fwd_speed_now
	speed_kmh = forward_speed * 3.6

	# Сцепление: зажато = разомкнуто, момент на колёса не идёт
	clutch_pressed = clutch_in
	var eng_target := 0.0 if (clutch_pressed or not controls_on) else 1.0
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
		drive_force = 0.0
		brake_force = HANDBRAKE_FORCE if parking else 24.0
		steering_target = 0.0
		steering_rate = 3.0
		if not controls_on or not starting:
			throttle_input = 0.0
			brake_input = 0.0
			steer_input = 0.0
			handbrake_on = false
		if not starting:
			rpm = lerpf(rpm, 0.0, 1.0 - exp(-6.0 * delta))
		return ev

	# --- Ввод (в кабине)
	if controls_on:
		throttle_input = throttle
		brake_input = brake_in
		steer_input = steer_in
		handbrake_on = handbrake_in
	else:
		throttle_input = 0.0
		brake_input = 0.0
		steer_input = 0.0
		handbrake_on = false

	# Руль: положительное steering = влево
	var speed_ratio := clampf(speed_kmh / 60.0, 0.0, 1.0)
	var max_steer := lerpf(0.38, 0.09, speed_ratio)
	steering_target = steer_input * max_steer
	steering_rate = 2.6 if absf(steer_input) > 0.05 else 3.4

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
			stall()
			ev["stalled"] = true
			return ev
		if wheel_rpm < stall_rpm:
			if throttle_input < need_throttle:
				stall()
				ev["stalled"] = true
				return ev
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
		rpm += sin(t * 21.0) * 55.0 * delta
	rpm = clampf(rpm, 0.0, REDLINE_RPM * 1.03)

	# Тяга и тормоза
	var drive := 0.0
	var brk := 4.0
	if parking or handbrake_on:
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
	drive_force = drive
	brake_force = brk
	return ev
