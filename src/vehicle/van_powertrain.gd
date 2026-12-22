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

const GEAR_LABELS := {-1: "R", 0: "N", 1: "1", 2: "2", 3: "3", 4: "4"}
const IDLE_RPM := 800.0
const REDLINE_RPM := 4200.0
const STALL_RPM := 700.0
const LIMITER_HYSTERESIS_RPM := 150.0

# --- явные игровые fallback трансмиссии (совпадают с базовой конфигурацией проекта,
#     не заводские данные; используются, если в VehicleSpec нет известного значения)
const FALLBACK_GEAR_RATIOS := {1: 3.78, 2: 2.60, 3: 1.55, 4: 1.00}
# Временный legacy-fallback для задней передачи: выведен из прежнего потолка 16 км/ч
# при 4200 об/мин для базовых r=0.36, главной пары 4.625 и раздатки 1.0; не заводское число.
const FALLBACK_REVERSE_RATIO := 7.7028456
const FALLBACK_TRANSFER_RATIO := 1.0
const FALLBACK_FINAL_DRIVE_RATIO := 4.625
const FALLBACK_WHEEL_RADIUS_M := 0.36
const FALLBACK_DRIVETRAIN_EFFICIENCY := 0.85
const FALLBACK_BRAKE_FRONT_BIAS := 0.5
const FALLBACK_CLUTCH_MAX_TORQUE_NM := 200.0
const CLUTCH_CAPACITY_EXPONENT := 1.5
const CLUTCH_SLIP_TOLERANCE_RPM := 80.0
const CLUTCH_LOCK_RATE := 18.0
const FALLBACK_ENGINE_INERTIA_KG_M2 := 0.20
const RPM_PER_RAD_S := 9.5492965855   # 60 / (2π): d(rpm)/dt = (dω/dt) * RPM_PER_RAD_S
const IDLE_P_GAIN_NM_PER_RPM := 0.10  # пропорциональная коррекция регулятора ХХ
const IDLE_MAX_TORQUE_NM := 120.0
const IDLE_BAND_RPM := 150.0          # полоса плавного включения регулятора ХХ выше цели
const IDLE_THROTTLE_BLEND_END := 0.10 # при большем газе регулятор ХХ не вмешивается
const CRANK_BASE := 1.35
const CRANK_COLD_EXTRA := 0.75
const TEMP_COLD := 0.10
const TEMP_READY := 0.40
const TEMP_OPERATING := 0.55
const HEAT_RATE_IDLE := 0.020
const HEAT_RATE_LOAD := 0.028

# --- изолированная модель крутящего момента (этап 3; игровые допущения, не заводские данные)
const ENGINE_FRICTION_BASE_NM := 10.0
const ENGINE_FRICTION_PER_RPM_NM := 0.0035
const ENGINE_PUMPING_LOSS_NM := 8.0
const COLD_TORQUE_FACTOR_MIN := 0.58
const COLD_LIGHT_THROTTLE_THRESHOLD := 0.45
const COLD_LIGHT_THROTTLE_FACTOR := 0.82
const COLD_LOSS_MULT := 1.25
const CHOKE_COLD_TORQUE_MIN := 0.82        # подсос на холодную поднимает минимальный момент
const CHOKE_WARM_OVERENRICH_FACTOR := 0.80 # переобогащение прогретого двигателя подсосом
const CHOKE_IDLE_EXTRA_RPM := 250.0        # повышенные обороты ХХ на подсосе (холодный)
# Fallback-кривая WOT, если в VehicleSpec нет известной/корректной кривой
# (совпадает с базовыми опорными точками проекта; не заводские данные).
const FALLBACK_TORQUE_CURVE_RPM := [2200.0, 2500.0, 4000.0]
const FALLBACK_TORQUE_CURVE_NM := [159.8, 159.8, 133.4]

# --- техническая спецификация экземпляра (ссылка, не копия; назначает Van)
var spec: VehicleSpec

# --- состояние силовой установки
var engine_on := false
var starting := false
var start_timer := 0.0
var gear := 0                   # -1 R, 0 N, 1..4
var transfer_mode := "4H"       # выбранный режим раздатки (пока без органа управления; расчёт по карте Spec)
var limiter_active := false     # отсечка по максимальным оборотам (с гистерезисом)
var clutch_pressed := false
var clutch_engaged := 0.0       # 0 = выжато, 1 = отпущено (сглаженная позиция педали)
var clutch_capacity_nm := 0.0   # предельный момент сцепления при текущем положении педали, Н·м
var clutch_torque_nm := 0.0     # фактически переданный момент сцепления, Н·м (знак: тяга/торможение)
var clutch_slip_rpm := 0.0      # rpm - wheel_rpm (пробуксовка сцепления)
var clutch_slipping := false    # сцепление буксует (обороты не синхронизированы или момент у предельного)
var rpm := 0.0
var engine_torque_nm := 0.0     # результирующий момент двигателя с учётом ХХ, Н·м
var idle_torque_nm := 0.0       # вклад регулятора холостого хода, Н·м
var choke_on := false           # подсос карбюратора (ручной, X)
var coolant_temp := TEMP_COLD
var forward_speed := 0.0        # м/с, + вперёд
var speed_kmh := 0.0
var throttle_input := 0.0       # газ 0..1
var brake_input := 0.0          # тормоз 0..1
var steer_input := 0.0
var handbrake_on := false

# --- результат последнего шага update() (для VehicleBody3D в Van)
var drive_force := 0.0          # суммарная продольная сила на колёсах, Н: + вперёд
var brake_force := 4.0          # совместимое суммарное значение торможения (как раньше)
var brake_front_force := 0.0    # тормозное усилие на одно переднее колесо (шкала VehicleWheel3D.brake)
var brake_rear_force := 0.0     # тормозное усилие на одно заднее колесо
var steering_target := 0.0      # целевой угол руля, рад (положительный — влево)
var steering_rate := 3.4        # скорость доводки руля, рад/с


func is_cold() -> bool:
	return coolant_temp < TEMP_READY


func set_spec(vehicle_spec: VehicleSpec) -> void:
	## Van передаёт сюда ту же ссылку на спецификацию, что хранит у себя.
	spec = vehicle_spec


func get_spec() -> VehicleSpec:
	return spec


func get_idle_rpm() -> float:
	## Обороты холостого хода из спецификации; без известного значения — текущая константа.
	if spec != null and spec.is_known(&"engine_idle_rpm") and spec.engine_idle_rpm > 0.0:
		return spec.engine_idle_rpm
	return IDLE_RPM


func get_redline_rpm() -> float:
	## Максимальные обороты из спецификации; без известного значения — текущая константа.
	if spec != null and spec.is_known(&"engine_redline_rpm") and spec.engine_redline_rpm > 0.0:
		return spec.engine_redline_rpm
	return REDLINE_RPM


func get_gear_ratio(g: int) -> float:
	## Передаточное число КПП для передачи g (>0 — вперёд, -1 — задняя, 0 — нейтраль).
	## При отсутствии/UNKNOWN в Spec — явный fallback базовой конфигурации;
	## для задней передачи это временное legacy-число до подтверждения gearbox_reverse_ratio.
	if g == 0:
		return 0.0
	if g == -1:
		if spec != null and spec.is_known(&"gearbox_reverse_ratio") and spec.gearbox_reverse_ratio > 0.0:
			return spec.gearbox_reverse_ratio
		return FALLBACK_REVERSE_RATIO
	if g < 1 or g > 4:
		return 0.0
	if spec != null and spec.is_known(&"gearbox_gear_ratios") and g <= spec.gearbox_gear_ratios.size():
		var ratio := spec.gearbox_gear_ratios[g - 1]
		if not is_nan(ratio) and not is_inf(ratio) and ratio > 0.0:
			return ratio
	return float(FALLBACK_GEAR_RATIOS.get(g, 0.0))


func get_transfer_ratio(mode: String = "") -> float:
	## Передаточное число раздатки для режима (по умолчанию — активный transfer_mode).
	## При отсутствии/UNKNOWN карты в Spec или неизвестном режиме — явный fallback 1.0.
	var selected := mode if mode != "" else transfer_mode
	if spec != null and spec.is_known(&"transfer_mode_ratios") and spec.transfer_mode_ratios.has(selected):
		var value: Variant = spec.transfer_mode_ratios[selected]
		if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT:
			var ratio := float(value)
			if not is_nan(ratio) and not is_inf(ratio) and ratio > 0.0:
				return ratio
	return FALLBACK_TRANSFER_RATIO


func get_final_drive_ratio() -> float:
	## Главная пара: задний мост, при отсутствии — передний, затем fallback базовой конфигурации.
	if spec != null:
		if spec.is_known(&"rear_final_drive_ratio") and spec.rear_final_drive_ratio > 0.0:
			return spec.rear_final_drive_ratio
		if spec.is_known(&"front_final_drive_ratio") and spec.front_final_drive_ratio > 0.0:
			return spec.front_final_drive_ratio
	return FALLBACK_FINAL_DRIVE_RATIO


func get_wheel_radius_m() -> float:
	## Радиус колеса из спецификации; без известного значения — fallback 0.36 м.
	if spec != null and spec.is_known(&"wheel_radius_m") and spec.wheel_radius_m > 0.0:
		return spec.wheel_radius_m
	return FALLBACK_WHEEL_RADIUS_M


func get_drivetrain_efficiency() -> float:
	## Общий КПД трансмиссии из спецификации (0..1); без известного значения — fallback 0.85.
	if spec != null and spec.is_known(&"drivetrain_efficiency") \
			and spec.drivetrain_efficiency > 0.0 and spec.drivetrain_efficiency <= 1.0:
		return spec.drivetrain_efficiency
	return FALLBACK_DRIVETRAIN_EFFICIENCY


func get_brake_front_bias() -> float:
	## Доля тормозного усилия рабочей системы на переднюю ось (0..1); без данных — 0.5.
	if spec != null and spec.is_known(&"brake_front_bias") \
			and spec.brake_front_bias > 0.0 and spec.brake_front_bias <= 1.0:
		return spec.brake_front_bias
	return FALLBACK_BRAKE_FRONT_BIAS


func get_clutch_max_torque_nm() -> float:
	## Максимальный момент сцепления из спецификации; без известного значения — fallback 200 Н·м.
	if spec != null and spec.is_known(&"clutch_max_torque_nm") and spec.clutch_max_torque_nm > 0.0:
		return spec.clutch_max_torque_nm
	return FALLBACK_CLUTCH_MAX_TORQUE_NM


func get_engine_inertia_kg_m2() -> float:
	## Момент инерции вращающихся масс двигателя из спецификации; без известного значения — fallback 0.20.
	if spec != null and spec.is_known(&"engine_inertia_kg_m2") and spec.engine_inertia_kg_m2 > 0.0:
		return spec.engine_inertia_kg_m2
	return FALLBACK_ENGINE_INERTIA_KG_M2


func set_transfer_mode(mode: String) -> bool:
	## Переключить режим раздатки (2H/4H/4L — из drive_modes спецификации).
	## Возвращает false, если режим пустой или не поддерживается.
	if mode == "":
		return false
	if spec != null and spec.is_known(&"drive_modes") and spec.drive_modes.size() > 0:
		if not spec.drive_modes.has(mode):
			return false
	elif mode != "2H" and mode != "4H" and mode != "4L":
		return false
	transfer_mode = mode
	return true


func is_front_axle_driven() -> bool:
	## Подключён ли передний мост в активном режиме раздатки.
	## При отсутствии/UNKNOWN данных — как прежде, полный привод (передний мост подключён).
	if spec != null and spec.is_known(&"transfer_front_modes") and spec.transfer_front_modes.size() > 0:
		return spec.transfer_front_modes.has(transfer_mode)
	return true


func get_front_drive_fraction() -> float:
	## Доля тяги на передний мост: 0.5 в полном приводе (симметрично), 0.0 при 2H.
	return 0.5 if is_front_axle_driven() else 0.0


func get_total_ratio(g: int) -> float:
	## Суммарное передаточное отношение КПП * раздатка * главная пара (без знака направления).
	var gear_ratio := get_gear_ratio(g)
	if gear_ratio <= 0.0:
		return 0.0
	return gear_ratio * get_transfer_ratio() * get_final_drive_ratio()


func get_engine_rpm_for_gear(g: int, forward_speed_now: float, clamp_to_redline: bool = true) -> float:
	## Теоретические обороты двигателя при движении со скоростью forward_speed_now (м/с)
	## на передаче g при замкнутом сцеплении:
	##   v_колеса = v * dir; ω_колеса = v_колеса / r; n_e = ω_колеса * i_общ * 60 / (2π).
	## Для задней передачи без известного gearbox_reverse_ratio действует
	## FALLBACK_REVERSE_RATIO (см. get_gear_ratio(-1)).
	## clamp_to_redline=false используется проверкой переключения (защита от перекрута).
	if g == 0:
		return 0.0
	if g != -1 and (g < 1 or g > 4):
		return 0.0
	var dir := 1.0 if g > 0 else -1.0
	var v_in_gear := forward_speed_now * dir
	var total_ratio := get_total_ratio(g)
	if total_ratio <= 0.0:
		return 0.0
	var wheel_omega := maxf(v_in_gear, 0.0) / get_wheel_radius_m()
	var engine_rpm := wheel_omega * total_ratio * 60.0 / (2.0 * PI)
	if clamp_to_redline:
		return clampf(engine_rpm, 0.0, get_redline_rpm())
	return maxf(engine_rpm, 0.0)


func has_torque_curve() -> bool:
	## Есть ли в спецификации корректная и известная кривая момента (обе оси, по возрастанию).
	if spec == null:
		return false
	if not spec.is_known(&"engine_torque_curve_rpm") or not spec.is_known(&"engine_torque_curve_nm"):
		return false
	var rpms := spec.engine_torque_curve_rpm
	var torques := spec.engine_torque_curve_nm
	if rpms.is_empty() or rpms.size() != torques.size():
		return false
	for i in rpms.size():
		var r := rpms[i]
		var torque := torques[i]
		if is_nan(r) or is_inf(r) or r <= 0.0:
			return false
		if is_nan(torque) or is_inf(torque) or torque < 0.0:
			return false
		if i > 0 and r <= rpms[i - 1]:
			return false
	return true


func get_wot_torque_nm(rpm_now: float) -> float:
	## Момент при полностью открытом дросселе (Н·м): из известной/корректной кривой
	## VehicleSpec, иначе — явный fallback базовой кривой проекта.
	## Между точками — линейная интерполяция; вне диапазона пока берётся ближайшее
	## крайнее значение (кривая в Spec ещё не расширена до ХХ и максимальных оборотов).
	var rpms: PackedFloat32Array
	var torques: PackedFloat32Array
	if has_torque_curve():
		rpms = spec.engine_torque_curve_rpm
		torques = spec.engine_torque_curve_nm
	else:
		rpms = PackedFloat32Array(FALLBACK_TORQUE_CURVE_RPM)
		torques = PackedFloat32Array(FALLBACK_TORQUE_CURVE_NM)
	var n := maxf(rpm_now, 0.0)
	if n <= rpms[0]:
		return torques[0]
	var last := rpms.size() - 1
	if n >= rpms[last]:
		return torques[last]
	for i in range(1, rpms.size()):
		if n <= rpms[i]:
			var k := (n - rpms[i - 1]) / (rpms[i] - rpms[i - 1])
			return lerpf(torques[i - 1], torques[i], k)
	return torques[last]


func get_wot_power_kw(rpm_now: float) -> float:
	## Мощность при полностью открытом дросселе: P[кВт] = T[Н·м] * n[об/мин] / 9549.
	return get_wot_torque_nm(rpm_now) * maxf(rpm_now, 0.0) / 9549.0


func calculate_engine_torque_nm(rpm_now: float, throttle_now: float, coolant_temp_now: float = -1.0, choke_enabled: bool = false) -> float:
	## Результирующий момент двигателя (Н·м), используется в update() для тяги.
	## Модель: при полном прогреве и полном дросселе момент равен кривой WOT (из Spec
	## или fallback); при закрытии дросселя часть момента заменяется потерями
	## (трение + насосные), поэтому при малом газе момент может быть отрицательным
	## (торможение двигателем). На холодную доступный момент снижается, потери растут
	## (игровые допущения). Подсос на холодную уменьшает холодный провал, а на прогретом
	## двигателе даёт переобогащение и снижает момент. Регулятор ХХ — в _idle_torque_nm().
	var throttle := clampf(throttle_now, 0.0, 1.0)
	var temp := coolant_temp_now
	if temp < 0.0:
		temp = coolant_temp
	var warm_k := clampf((temp - TEMP_COLD) / (TEMP_READY - TEMP_COLD), 0.0, 1.0)
	var cold := temp < TEMP_READY
	var temp_factor := lerpf(COLD_TORQUE_FACTOR_MIN, 1.0, warm_k)
	if cold:
		if choke_enabled:
			temp_factor = maxf(temp_factor, lerpf(CHOKE_COLD_TORQUE_MIN, 1.0, warm_k))
		elif throttle < COLD_LIGHT_THROTTLE_THRESHOLD:
			temp_factor *= COLD_LIGHT_THROTTLE_FACTOR
	elif choke_enabled:
		temp_factor *= CHOKE_WARM_OVERENRICH_FACTOR
	var wot_torque := get_wot_torque_nm(rpm_now)
	var friction_loss := ENGINE_FRICTION_BASE_NM + ENGINE_FRICTION_PER_RPM_NM * maxf(rpm_now, 0.0)
	var total_loss := (friction_loss + ENGINE_PUMPING_LOSS_NM) * lerpf(COLD_LOSS_MULT, 1.0, warm_k)
	return wot_torque * throttle * temp_factor - total_loss * (1.0 - throttle)


func _idle_torque_nm(rpm_now: float, temp_now: float, throttle_now: float) -> float:
	## Регулятор холостого хода: feedforward на потери + пропорциональная коррекция к цели ХХ.
	## Действует только при малом газе и вблизи/ниже цели ХХ; выше полосы IDLE_BAND_RPM
	## не вмешивается, поэтому торможение двигателем на оборотах выше ХХ сохраняется.
	if throttle_now >= IDLE_THROTTLE_BLEND_END:
		return 0.0
	var idle_target := get_idle_rpm()
	if choke_on and temp_now < TEMP_READY:
		idle_target += CHOKE_IDLE_EXTRA_RPM
	if rpm_now > idle_target + IDLE_BAND_RPM:
		return 0.0
	var loss_torque := maxf(-calculate_engine_torque_nm(rpm_now, 0.0, temp_now), 0.0)
	var correction := (idle_target - rpm_now) * IDLE_P_GAIN_NM_PER_RPM
	var raw_torque := clampf(loss_torque + correction, 0.0, IDLE_MAX_TORQUE_NM)
	var throttle_blend := clampf(1.0 - throttle_now / IDLE_THROTTLE_BLEND_END, 0.0, 1.0)
	var band_blend := clampf(1.0 - (rpm_now - idle_target) / IDLE_BAND_RPM, 0.0, 1.0)
	return raw_torque * throttle_blend * band_blend


func _compute_wheel_brake_forces(handbrake_active: bool, service_input: float, base_brake: float) -> void:
	## Распределение тормозов по осям: handbrake/parking — только задние колёса
	## (механический трансмиссионный стояночный тормоз), рабочая система — по bias
	## из Spec (суммарно как прежний body.brake: 4 колёса × service_input × SERVICE_BRAKE),
	## иначе базовое сопротивление/торможение поровну на все колёса.
	if handbrake_active:
		brake_front_force = 0.0
		brake_rear_force = HANDBRAKE_FORCE
	elif service_input > 0.02:
		var per_wheel := service_input * SERVICE_BRAKE
		var front_bias := get_brake_front_bias()
		brake_front_force = 2.0 * per_wheel * front_bias
		brake_rear_force = 2.0 * per_wheel * (1.0 - front_bias)
	else:
		brake_front_force = base_brake
		brake_rear_force = base_brake


func reset_cold() -> void:
	## Сброс в состояние «холодная машина»: двигатель заглушен, передачи нет.
	engine_on = false
	starting = false
	start_timer = 0.0
	gear = 0
	transfer_mode = "4H"
	limiter_active = false
	choke_on = false
	clutch_pressed = false
	clutch_engaged = 0.0
	clutch_capacity_nm = 0.0
	clutch_torque_nm = 0.0
	clutch_slip_rpm = 0.0
	clutch_slipping = false
	rpm = 0.0
	engine_torque_nm = 0.0
	idle_torque_nm = 0.0
	throttle_input = 0.0
	brake_input = 0.0
	steer_input = 0.0
	handbrake_on = false
	coolant_temp = TEMP_COLD
	drive_force = 0.0
	brake_force = 4.0
	brake_front_force = 0.0
	brake_rear_force = 0.0


func debug_set_running() -> void:
	## Для отладочных кадров/скриптов: машина уже прогрета и заведена.
	engine_on = true
	starting = false
	start_timer = 0.0
	coolant_temp = TEMP_OPERATING
	gear = 0
	transfer_mode = "4H"
	limiter_active = false
	choke_on = false
	clutch_pressed = false
	clutch_engaged = 1.0
	clutch_capacity_nm = 0.0
	clutch_torque_nm = 0.0
	clutch_slip_rpm = 0.0
	clutch_slipping = false
	rpm = IDLE_RPM
	engine_torque_nm = 0.0
	idle_torque_nm = 0.0
	brake_front_force = 0.0
	brake_rear_force = 0.0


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
	limiter_active = false
	clutch_capacity_nm = 0.0
	clutch_torque_nm = 0.0
	clutch_slip_rpm = 0.0
	clutch_slipping = false
	engine_torque_nm = 0.0
	idle_torque_nm = 0.0
	brake_front_force = 0.0
	brake_rear_force = 0.0
	return was_on


func stall() -> bool:
	## Заглох. Возвращает true, если двигатель действительно работал.
	if not engine_on:
		return false
	engine_on = false
	starting = false
	start_timer = 0.0
	limiter_active = false
	clutch_capacity_nm = 0.0
	clutch_torque_nm = 0.0
	clutch_slip_rpm = 0.0
	clutch_slipping = false
	engine_torque_nm = 0.0
	idle_torque_nm = 0.0
	brake_front_force = 0.0
	brake_rear_force = 0.0
	return true


func check_shift(g: int, _speed_kmh_now: float, forward_speed_now: float, clutch_ok: bool) -> String:
	## Проверка возможности включить передачу (g: -1 R, 0 N, 1..4).
	## Возвращает текст ошибки или "" (пустая строка — можно переключать).
	## Защита от перекрута считается по передаточным отношениям и максимальным оборотам,
	## а не по прежним потолкам скорости; _speed_kmh_now оставлен для совместимости сигнатуры.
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
	if g != 0:
		var target_rpm := get_engine_rpm_for_gear(g, forward_speed_now, false)
		if target_rpm > get_redline_rpm():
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
		var hb_off := parking
		brake_force = HANDBRAKE_FORCE if hb_off else 24.0
		_compute_wheel_brake_forces(hb_off, 0.0, 24.0)
		steering_target = 0.0
		steering_rate = 3.0
		limiter_active = false
		clutch_capacity_nm = 0.0
		clutch_torque_nm = 0.0
		clutch_slip_rpm = 0.0
		clutch_slipping = false
		engine_torque_nm = 0.0
		idle_torque_nm = 0.0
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
	var speed_in_gear := forward_speed * 3.6 * g_dir if gk > 0 else 0.0
	var wheel_rpm := 0.0
	if gk > 0:
		wheel_rpm = get_engine_rpm_for_gear(gear, forward_speed)
	var stall_rpm := STALL_RPM * (1.3 if cold else 1.0)
	var need_throttle := (0.22 if (gk == 1 or gear == -1) else 0.5) + (0.12 if cold else 0.0)
	# Сцепление отпущено на передаче, а оборотов мало: либо буксует (с газом), либо глохнет
	if gk > 0 and clutch_engaged > 0.45:
		if speed_in_gear < -1.5 and absf(forward_speed) > 2.0:
			stall()
			ev["stalled"] = true
			return ev
		if wheel_rpm < stall_rpm and throttle_input < need_throttle:
			stall()
			ev["stalled"] = true
			return ev

	# Отсечка по максимальным оборотам с гистерезисом (топливо/искра не моделируются:
	# при активной отсечке горючая составляющая момента снимается).
	var redline := get_redline_rpm()
	if rpm >= redline or wheel_rpm >= redline:
		limiter_active = true
	elif rpm <= redline - LIMITER_HYSTERESIS_RPM and wheel_rpm <= redline - LIMITER_HYSTERESIS_RPM:
		limiter_active = false

	# Момент двигателя: газ/температура/потери + регулятор холостого хода.
	var torque_throttle := 0.0 if limiter_active else throttle_input
	var combustion_torque := calculate_engine_torque_nm(rpm, torque_throttle, coolant_temp, choke_on)
	idle_torque_nm = _idle_torque_nm(rpm, coolant_temp, throttle_input)
	var net_engine_torque := combustion_torque + idle_torque_nm
	engine_torque_nm = net_engine_torque

	# Сцепление, обороты (инерция / замкнутое сцепление) и тяга.
	clutch_capacity_nm = get_clutch_max_torque_nm() * pow(clutch_engaged, CLUTCH_CAPACITY_EXPONENT)
	clutch_torque_nm = 0.0
	clutch_slip_rpm = 0.0
	clutch_slipping = false
	var drive := 0.0
	var inertia_factor := RPM_PER_RAD_S / get_engine_inertia_kg_m2()
	var clutch_connected := gk > 0 and clutch_engaged > 0.02
	if not clutch_connected:
		# Нейтраль или разомкнутое сцепление: свободное вращение по балансу моментов.
		rpm += net_engine_torque * inertia_factor * delta
	else:
		var transmitted_torque := clampf(net_engine_torque, -clutch_capacity_nm, clutch_capacity_nm)
		clutch_torque_nm = transmitted_torque
		var launch_slip := wheel_rpm < stall_rpm
		if launch_slip:
			# Пробуксовка сцепления при трогании/малой скорости: обороты меняются по
			# разности момента двигателя и момента, переданного через сцепление.
			rpm += (net_engine_torque - transmitted_torque) * inertia_factor * delta
		else:
			# Выше порога заглохания сцепление замкнуто: обороты задаются колёсами.
			var lock_blend := 1.0 - exp(-CLUTCH_LOCK_RATE * delta)
			rpm = lerpf(rpm, wheel_rpm, lock_blend)
		var total_ratio := get_total_ratio(gear)
		if total_ratio > 0.0:
			drive = g_dir * transmitted_torque * total_ratio * get_drivetrain_efficiency() / get_wheel_radius_m()
	if cold and rpm < IDLE_RPM * 1.5:
		rpm += sin(t * 21.0) * 55.0 * delta
	rpm = clampf(rpm, 0.0, redline * 1.03)
	if clutch_connected:
		clutch_slip_rpm = rpm - wheel_rpm
		clutch_slipping = absf(clutch_slip_rpm) > CLUTCH_SLIP_TOLERANCE_RPM \
			or absf(net_engine_torque) > clutch_capacity_nm + 0.01

	# Тормоза: сервисный/ручник/базовое сопротивление; торможение двигателем — в drive_force.
	var handbrake_braking := parking or handbrake_on
	var brk := 4.0
	if handbrake_braking:
		brk = HANDBRAKE_FORCE
	elif brake_input > 0.02:
		brk = brake_input * SERVICE_BRAKE
	_compute_wheel_brake_forces(handbrake_braking, brake_input, 4.0)
	drive_force = drive
	brake_force = brk
	return ev
