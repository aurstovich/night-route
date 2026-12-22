class_name VanFuel
extends RefCounted
## Топливная система (этап 9): уровень топлива в баке и расход.
## Не читает ввод и не работает со сценой: Van передаёт обороты, газ и состояние подсоса.
## Ёмкость бака берётся из VehicleSpec (fallback 42 л), расход — игровые допущения.

const FALLBACK_TANK_CAPACITY_L := 42.0
const IDLE_FLOW_LPH := 0.8             # расход на холостых, л/ч
const FULL_LOAD_FLOW_LPH := 12.0       # расход при полной нагрузке, л/ч
const CHOKE_FLOW_MULT := 1.35          # обогащение смеси подсосом
const ENGINE_IDLE_RPM := 800.0         # опорные обороты ХХ для расчёта нагрузки

var tank_capacity_l := FALLBACK_TANK_CAPACITY_L
var fuel_level_l := FALLBACK_TANK_CAPACITY_L
var flow_lph := 0.0                    # текущий расход, л/ч


func _init() -> void:
	reset_full()


func setup_spec(spec: VehicleSpec) -> void:
	## Ёмкость бака из спецификации; при отсутствии/UNKNOWN — fallback 42 л.
	var capacity := FALLBACK_TANK_CAPACITY_L
	if spec != null and spec.is_known(&"fuel_tank_capacity_l") and spec.fuel_tank_capacity_l > 0.0:
		capacity = spec.fuel_tank_capacity_l
	var was_full := fuel_level_l >= tank_capacity_l - 0.001
	tank_capacity_l = capacity
	if was_full:
		fuel_level_l = capacity
	else:
		fuel_level_l = clampf(fuel_level_l, 0.0, capacity)


func reset_full() -> void:
	fuel_level_l = tank_capacity_l
	flow_lph = 0.0


func has_fuel() -> bool:
	return fuel_level_l > 0.0


func set_level(liters: float) -> void:
	fuel_level_l = clampf(liters, 0.0, tank_capacity_l)


func get_fraction() -> float:
	return clampf(fuel_level_l / maxf(tank_capacity_l, 0.001), 0.0, 1.0)


func update(delta: float, engine_on: bool, rpm_now: float, redline_rpm: float, throttle: float, choke_on: bool) -> void:
	## Шаг расхода топлива. При заглушенном двигателе или пустом баке расхода нет.
	flow_lph = 0.0
	if not engine_on or fuel_level_l <= 0.0:
		return
	var rpm_k := clampf((rpm_now - ENGINE_IDLE_RPM) / maxf(redline_rpm - ENGINE_IDLE_RPM, 1.0), 0.0, 1.0)
	var load_k := clampf(throttle * 0.65 + rpm_k * 0.35, 0.0, 1.0)
	flow_lph = lerpf(IDLE_FLOW_LPH, FULL_LOAD_FLOW_LPH, load_k)
	if choke_on:
		flow_lph *= CHOKE_FLOW_MULT
	fuel_level_l = maxf(fuel_level_l - flow_lph / 3600.0 * maxf(delta, 0.0), 0.0)
