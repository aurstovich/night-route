class_name VanElectrical
extends RefCounted
## Электрическая система (этап 9): АКБ, стартер, генератор и основные нагрузки.
## Ёмкость АКБ берётся из VehicleSpec (fallback 60 А·ч); токи и пороги — игровые допущения.

const FALLBACK_BATTERY_CAPACITY_AH := 60.0
const IGNITION_LOAD_A := 2.0
const LIGHTS_LOW_A := 8.0
const LIGHTS_HIGH_A := 12.0
const WIPERS_LOAD_A := 4.0
const STARTER_CURRENT_A := 120.0
const ALTERNATOR_IDLE_A := 25.0
const ALTERNATOR_MAX_A := 55.0
const CRANK_MIN_SOC := 0.10
const VOLTAGE_OFF_MIN := 11.8
const VOLTAGE_OFF_MAX := 12.8
const VOLTAGE_RUNNING_MIN := 13.8
const VOLTAGE_RUNNING_MAX := 14.4

var battery_capacity_ah := FALLBACK_BATTERY_CAPACITY_AH
var battery_health := 1.0
var battery_charge_ah := FALLBACK_BATTERY_CAPACITY_AH
var voltage_v := VOLTAGE_OFF_MAX
var load_current_a := 0.0
var charge_current_a := 0.0
var cranking := false


func _init() -> void:
	reset_full()


func setup_spec(spec: VehicleSpec) -> void:
	## Ёмкость АКБ из спецификации; при отсутствии/UNKNOWN — fallback 60 А·ч.
	var capacity := FALLBACK_BATTERY_CAPACITY_AH
	if spec != null and spec.is_known(&"battery_capacity_ah") and spec.battery_capacity_ah > 0.0:
		capacity = spec.battery_capacity_ah
	var was_full := battery_charge_ah >= battery_capacity_ah - 0.001
	battery_capacity_ah = capacity
	if was_full:
		battery_charge_ah = capacity
	else:
		battery_charge_ah = clampf(battery_charge_ah, 0.0, max_charge_ah())


func reset_full() -> void:
	battery_health = 1.0
	battery_charge_ah = battery_capacity_ah
	voltage_v = VOLTAGE_OFF_MAX
	load_current_a = 0.0
	charge_current_a = 0.0
	cranking = false


func max_charge_ah() -> float:
	return battery_capacity_ah * maxf(battery_health, 0.0)


func state_of_charge() -> float:
	return clampf(battery_charge_ah / maxf(max_charge_ah(), 0.001), 0.0, 1.0)


func can_crank() -> bool:
	return state_of_charge() >= CRANK_MIN_SOC


func update(delta: float, engine_on: bool, rpm_now: float, redline_rpm: float,
		key_on: bool, lights_mode: int, wipers_on: bool, starting_now: bool) -> void:
	## Шаг заряда/разряда АКБ и оценки напряжения.
	cranking = starting_now
	var load := 0.0
	if key_on:
		load += IGNITION_LOAD_A
		if lights_mode == 1:
			load += LIGHTS_LOW_A
		elif lights_mode >= 2:
			load += LIGHTS_HIGH_A
		if wipers_on:
			load += WIPERS_LOAD_A
		if starting_now:
			load += STARTER_CURRENT_A
	load_current_a = load
	var generated := 0.0
	if engine_on and not starting_now:
		var rpm_k := clampf(rpm_now / maxf(redline_rpm, 1.0), 0.0, 1.0)
		generated = lerpf(ALTERNATOR_IDLE_A, ALTERNATOR_MAX_A, rpm_k)
	charge_current_a = generated
	var net_a := generated - load
	battery_charge_ah = clampf(battery_charge_ah + net_a * maxf(delta, 0.0) / 3600.0, 0.0, max_charge_ah())
	var soc := state_of_charge()
	if starting_now:
		voltage_v = lerpf(10.2, 12.0, soc)
	elif engine_on and generated >= load:
		var rpm_k2 := clampf(rpm_now / maxf(redline_rpm, 1.0), 0.0, 1.0)
		voltage_v = lerpf(VOLTAGE_RUNNING_MIN, VOLTAGE_RUNNING_MAX, rpm_k2)
	else:
		voltage_v = lerpf(VOLTAGE_OFF_MIN, VOLTAGE_OFF_MAX, soc)
