class_name VanLubrication
extends RefCounted
## Система смазки двигателя «буханки» (первый этап): уровень масла, его расход и
## утечки, собственная температура масла (греется и остывает медленнее
## охлаждающей жидкости), давление масла и контрольная лампа низкого давления.
## Не читает ввод и не работает со звуком/визуалом: Van передаёт сюда обороты,
## состояние двигателя и зажигания и шаг физики. Все численные параметры —
## условные игровые константы, подобранные под ощущения, а не заводские
## характеристики конкретного двигателя.

enum State { OFF, NORMAL, LOW_LEVEL, LOW_PRESSURE, CRITICAL }

# --- номинал и границы уровня масла
const OIL_CAPACITY_L := 5.0              # номинальный объём масла, л
const LEVEL_OK_FRAC := 0.35              # ниже — уровень уже низкий
const LEVEL_CRITICAL_FRAC := 0.12        # ниже — маслоприёмник хватает воздух

# --- расход и утечки
const OIL_CONSUMPTION_L_PER_S := 0.00006 # угар на работающем двигателе, л/с (база)
const OIL_CONSUMPTION_IDLE_K := 0.6      # доля угара на холостых
const OIL_CONSUMPTION_LOAD_K := 0.8      # добавка угара под нагрузкой

# --- температура масла (отдельная от охлаждающей жидкости)
const OIL_TEMP_AMBIENT_C := -12.0        # холодная ночь, °C
const OIL_TEMP_OPERATING_C := 90.0       # рабочая температура, °C
const OIL_TEMP_LOAD_EXTRA_C := 10.0      # добавка под нагрузкой, °C
const OIL_HEAT_RATE_IDLE_C := 1.1        # нагрев на холостых, °C/с
const OIL_HEAT_RATE_LOAD_C := 1.9        # нагрев под нагрузкой, °C/с
const OIL_COOL_RATE_C := 0.12            # остывание на заглушенном двигателе, °C/с

# --- давление масла (условные бары)
const PRESSURE_MAX_BAR := 4.8            # ограничение редукционного клапана
const PRESSURE_PER_RPM_BAR := 0.0013     # подача насоса: бар на оборот (горячее масло)
const VISCOSITY_COLD_MULT := 2.3         # во сколько гуще холодное масло
const PRESSURE_RESPONSE := 4.0           # 1/с, скорость отклика давления
const CONDITION_MIN_FACTOR := 0.35       # множитель давления при condition = 0

# --- контрольная лампа давления масла (с гистерезисом)
const LOW_PRESSURE_ON_BAR := 0.55        # ниже — лампа загорается
const LOW_PRESSURE_OFF_BAR := 0.80       # выше — лампа гаснет

# --- состояние системы смазки
var nominal_volume_l := OIL_CAPACITY_L   # номинальный объём, л
var oil_level_l := OIL_CAPACITY_L:       # текущий уровень, л (0..номинал)
	set(v):
		oil_level_l = clampf(v, 0.0, nominal_volume_l)
var oil_temp_c := OIL_TEMP_AMBIENT_C     # температура масла, °C
var oil_pressure_bar := 0.0              # текущее давление масла, бар
var leak_rate_l_per_s := 0.0             # заданная утечка, л/с (для будущих этапов)
var condition := 1.0:                    # исправность системы: 1 — норма, 0 — износ
	set(v):
		condition = clampf(v, 0.0, 1.0)
var low_pressure_lamp := false           # контрольная лампа низкого давления
var state: int = State.OFF               # состояние системы смазки

var oil_level_frac: float:
	get: return clampf(oil_level_l / maxf(nominal_volume_l, 0.001), 0.0, 1.0)


func _init() -> void:
	reset_cold()


func reset_cold() -> void:
	## Сброс в исходное состояние: полный уровень, холодное масло, давления нет.
	leak_rate_l_per_s = 0.0
	condition = 1.0
	oil_level_l = nominal_volume_l
	oil_temp_c = OIL_TEMP_AMBIENT_C
	oil_pressure_bar = 0.0
	low_pressure_lamp = false
	state = State.OFF


func debug_set_running() -> void:
	## Для отладочных кадров/скриптов: прогретое масло, двигатель на холостых.
	leak_rate_l_per_s = 0.0
	condition = 1.0
	oil_level_l = nominal_volume_l
	oil_temp_c = OIL_TEMP_OPERATING_C
	oil_pressure_bar = _target_pressure(VanPowertrain.IDLE_RPM)
	low_pressure_lamp = false
	state = State.NORMAL


func set_leak_rate(rate_l_per_s: float) -> void:
	## Задать утечку масла, л/с (0 — утечки нет).
	leak_rate_l_per_s = maxf(rate_l_per_s, 0.0)


func update(delta: float, rpm_now: float, engine_on_now: bool, ignition_on: bool) -> void:
	## Один шаг физики: расход и утечки, нагрев/остывание масла, давление и лампа.
	## ignition_on — зажигание включено (ключ в замке): при заглушенном двигателе
	## лампа горит как проверка исправности, без зажигания — погашена.
	var dt := maxf(delta, 0.0)
	var rpm := maxf(rpm_now, 0.0)
	var load_k := 0.0
	if engine_on_now:
		load_k = clampf((rpm - VanPowertrain.IDLE_RPM) / (VanPowertrain.REDLINE_RPM - VanPowertrain.IDLE_RPM), 0.0, 1.0)
		# Угар масла на работающем двигателе (чуть больше под нагрузкой)
		var burn := OIL_CONSUMPTION_L_PER_S * (OIL_CONSUMPTION_IDLE_K + OIL_CONSUMPTION_LOAD_K * load_k) * dt
		oil_level_l = oil_level_l - burn
	# Заданная утечка действует независимо от того, работает ли двигатель
	if leak_rate_l_per_s > 0.0:
		oil_level_l = oil_level_l - leak_rate_l_per_s * dt

	# Собственная температура масла: греется и остывает медленнее охлаждающей жидкости
	if engine_on_now:
		var target_t := OIL_TEMP_OPERATING_C + OIL_TEMP_LOAD_EXTRA_C * load_k
		var heat_rate := lerpf(OIL_HEAT_RATE_IDLE_C, OIL_HEAT_RATE_LOAD_C, load_k)
		oil_temp_c = move_toward(oil_temp_c, target_t, heat_rate * dt)
	else:
		oil_temp_c = move_toward(oil_temp_c, OIL_TEMP_AMBIENT_C, OIL_COOL_RATE_C * dt)

	# Давление масла: цель зависит от оборотов, температуры, уровня и состояния системы
	var target_p := _target_pressure(rpm) if engine_on_now else 0.0
	oil_pressure_bar = lerpf(oil_pressure_bar, target_p, 1.0 - exp(-PRESSURE_RESPONSE * dt))
	if oil_pressure_bar < 0.001:
		oil_pressure_bar = 0.0

	_update_lamp(engine_on_now, ignition_on)
	state = _derive_state(engine_on_now)


func _target_pressure(rpm_now: float) -> float:
	## Целевое давление: насос гонит тем больше, чем выше обороты и гуще масло;
	## редукционный клапан ограничивает максимум; низкий уровень и износ снижают.
	var temp_k := clampf((oil_temp_c - OIL_TEMP_AMBIENT_C) / (OIL_TEMP_OPERATING_C - OIL_TEMP_AMBIENT_C), 0.0, 1.0)
	var visc_k := lerpf(VISCOSITY_COLD_MULT, 1.0, temp_k)
	var pump_p := minf(PRESSURE_MAX_BAR, PRESSURE_PER_RPM_BAR * maxf(rpm_now, 0.0) * visc_k)
	var level_k := 1.0
	var frac := oil_level_frac
	if frac < LEVEL_OK_FRAC:
		level_k = smoothstep(LEVEL_CRITICAL_FRAC, LEVEL_OK_FRAC, frac)
	var cond_k := lerpf(CONDITION_MIN_FACTOR, 1.0, condition)
	return pump_p * level_k * cond_k


func _update_lamp(engine_on_now: bool, ignition_on: bool) -> void:
	## Логика контрольной лампы: зажигание выключено — погашена; зажигание
	## включено, а двигатель не работает — горит (давления нет); на работающем
	## двигателе — с гистерезисом, чтобы не мигала от малых колебаний давления.
	if not ignition_on:
		low_pressure_lamp = false
	elif not engine_on_now:
		low_pressure_lamp = true
	elif low_pressure_lamp:
		if oil_pressure_bar >= LOW_PRESSURE_OFF_BAR:
			low_pressure_lamp = false
	elif oil_pressure_bar < LOW_PRESSURE_ON_BAR:
		low_pressure_lamp = true


func _derive_state(engine_on_now: bool) -> int:
	if not engine_on_now:
		return State.OFF
	var frac := oil_level_frac
	if frac <= LEVEL_CRITICAL_FRAC:
		return State.CRITICAL
	if low_pressure_lamp:
		return State.LOW_PRESSURE
	if frac < LEVEL_OK_FRAC:
		return State.LOW_LEVEL
	return State.NORMAL
