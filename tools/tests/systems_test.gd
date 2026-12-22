extends SceneTree
## Проверка топливной системы (VanFuel), электрики (VanElectrical) и подсоса карбюратора
## в VanPowertrain (этап 9):
##  1) VanFuel: ёмкость из Spec/fallback, полный бак, отсутствие расхода при заглушенном
##     двигателе, расход на ХХ/под нагрузкой, множитель подсоса, опустошение бака;
##  2) VanElectrical: ёмкость из Spec/fallback, полный заряд, разряд нагрузками на
##     заглушенном двигателе, заряд генератором, пусковой ток стартера, порог прокрутки;
##  3) подсос в VanPowertrain: холодный момент выше, прогретый — ниже (переобогащение),
##     повышенный холодный ХХ, сброс в reset_cold();
##  4) совместный шаг VanFuel + VanElectrical на 60 Гц.
## Запуск: godot --headless --path . -s res://tools/tests/systems_test.gd

const SPEC_PATH := "res://src/vehicle/specs/uaz_3741_base.tres"
const DT := 1.0 / 60.0


func _initialize() -> void:
	_run.call_deferred()


func _near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps


func _run() -> void:
	var ok := true
	var base := load(SPEC_PATH) as VehicleSpec
	if base == null:
		print("[SYSTEMS] FAIL: не удалось загрузить ", SPEC_PATH)
		quit(1)
		return

	# 1. Топливо
	var fuel := VanFuel.new()
	fuel.setup_spec(base)
	var p1a: bool = _near(fuel.tank_capacity_l, 42.0) and _near(fuel.fuel_level_l, 42.0) \
		and _near(fuel.get_fraction(), 1.0) and fuel.has_fuel()
	var unknown_fuel := VanFuel.new()
	unknown_fuel.setup_spec(VehicleSpec.new())
	var p1b: bool = _near(unknown_fuel.tank_capacity_l, VanFuel.FALLBACK_TANK_CAPACITY_L) \
		and _near(unknown_fuel.fuel_level_l, VanFuel.FALLBACK_TANK_CAPACITY_L)
	fuel.update(60.0, false, 0.0, 4200.0, 0.0, false)
	var p1c: bool = fuel.flow_lph == 0.0 and _near(fuel.fuel_level_l, 42.0)
	fuel.update(60.0, true, 800.0, 4200.0, 0.0, false)
	var idle_used := 42.0 - fuel.fuel_level_l
	var p1d: bool = _near(fuel.flow_lph, VanFuel.IDLE_FLOW_LPH, 0.01) \
		and _near(idle_used, VanFuel.IDLE_FLOW_LPH / 60.0, 0.0005)
	fuel.reset_full()
	fuel.update(60.0, true, 4200.0, 4200.0, 1.0, false)
	var load_used := 42.0 - fuel.fuel_level_l
	var p1e: bool = fuel.flow_lph > VanFuel.FULL_LOAD_FLOW_LPH * 0.9 and load_used > idle_used * 5.0
	fuel.reset_full()
	fuel.update(60.0, true, 4200.0, 4200.0, 1.0, true)
	var p1f: bool = _near(fuel.flow_lph, VanFuel.FULL_LOAD_FLOW_LPH * VanFuel.CHOKE_FLOW_MULT, 0.01)
	fuel.set_level(0.001)
	fuel.update(10.0, true, 800.0, 4200.0, 0.0, false)
	var p1g: bool = fuel.fuel_level_l == 0.0 and not fuel.has_fuel()
	fuel.update(10.0, true, 800.0, 4200.0, 0.0, false)
	p1g = p1g and fuel.flow_lph == 0.0
	print("[SYSTEMS] fuel: cap=%.1f idle_used60=%.4f load_used60=%.4f choke_flow=%.2f empty=%s" % [fuel.tank_capacity_l, idle_used, load_used, fuel.flow_lph, str(p1g)])
	ok = ok and p1a and p1b and p1c and p1d and p1e and p1f and p1g

	# 2. Электрика
	var el := VanElectrical.new()
	el.setup_spec(base)
	var p2a: bool = _near(el.battery_capacity_ah, 60.0) and _near(el.state_of_charge(), 1.0) \
		and el.can_crank() and el.voltage_v >= 12.5
	var unknown_el := VanElectrical.new()
	unknown_el.setup_spec(VehicleSpec.new())
	var p2b: bool = _near(unknown_el.battery_capacity_ah, VanElectrical.FALLBACK_BATTERY_CAPACITY_AH)
	# заглушен, ключ в замке, дальний свет и дворники: 2+12+4=18 А
	el.update(3600.0, false, 0.0, 4200.0, true, 2, true, false)
	var p2c: bool = _near(el.battery_charge_ah, 60.0 - 18.0, 0.01) \
		and _near(el.load_current_a, 18.0, 0.001) and el.charge_current_a == 0.0 \
		and el.voltage_v < 12.8 and el.voltage_v > 11.8
	# двигатель работает на ХХ, ближний свет: нагрузка 2+8=10 А, генератор 25 А → заряд +15 А
	el.reset_full()
	el.update(60.0, true, 800.0, 4200.0, true, 1, false, false)
	var p2d: bool = _near(el.battery_charge_ah, 60.0, 0.001) or el.battery_charge_ah >= 60.0
	# проверим заряд на неполной АКБ
	var gen_idle := lerpf(VanElectrical.ALTERNATOR_IDLE_A, VanElectrical.ALTERNATOR_MAX_A, 800.0 / 4200.0)
	var expected_charge := 30.0 + (gen_idle - 10.0) * 60.0 / 3600.0
	el.battery_charge_ah = 30.0
	el.update(60.0, true, 800.0, 4200.0, true, 1, false, false)
	var p2e: bool = _near(el.battery_charge_ah, expected_charge, 0.005) \
		and _near(el.charge_current_a, gen_idle, 0.01) and el.voltage_v >= VanElectrical.VOLTAGE_RUNNING_MIN
	# стартер: 120+2=122 А, напряжение проседает
	el.reset_full()
	el.update(DT, false, 0.0, 4200.0, true, 0, false, true)
	var p2f: bool = _near(el.load_current_a, 122.0, 0.001) and el.voltage_v < 12.0 \
		and el.battery_charge_ah < 60.0
	el.battery_charge_ah = 3.0
	var p2g: bool = not el.can_crank()
	print("[SYSTEMS] electrical: cap=%.0f off18A_1h_soc=%.2f gen_idle=%.2f charge_60s=+%.2f starter_load=122A voltage_drop=%s low_blocked=%s flags=%s" % [el.battery_capacity_ah, 42.0 / 60.0, gen_idle, expected_charge - 30.0, str(p2f), str(p2g), str(p2a and p2b and p2c and p2d and p2e and p2f and p2g)])
	ok = ok and p2a and p2b and p2c and p2d and p2e and p2f and p2g

	# 3. Подсос карбюратора в VanPowertrain
	var pt := VanPowertrain.new()
	pt.set_spec(base)
	var cold_no := pt.calculate_engine_torque_nm(1500.0, 1.0, VanPowertrain.TEMP_COLD, false)
	var cold_choke := pt.calculate_engine_torque_nm(1500.0, 1.0, VanPowertrain.TEMP_COLD, true)
	var warm_no := pt.calculate_engine_torque_nm(2350.0, 1.0, 0.55, false)
	var warm_choke := pt.calculate_engine_torque_nm(2350.0, 1.0, 0.55, true)
	var p3a: bool = cold_choke > cold_no + 10.0 and warm_choke < warm_no - 10.0
	# холодный ХХ с подсосом: цель 800 + 250 = 1050 об/мин
	var idle_choke := VanPowertrain.new()
	idle_choke.set_spec(base)
	idle_choke.reset_cold()
	idle_choke.debug_set_running()
	idle_choke.choke_on = true
	idle_choke.coolant_temp = VanPowertrain.TEMP_COLD
	idle_choke.rpm = 800.0
	for _i in 360:
		idle_choke.update(DT, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, false, false)
	var cold_idle_rpm := idle_choke.rpm
	var p3b: bool = idle_choke.engine_on and _near(cold_idle_rpm, 1050.0, 5.0)
	idle_choke.reset_cold()
	var p3c: bool = not idle_choke.choke_on
	print("[SYSTEMS] choke: cold_torque %.1f->%.1f warm_torque %.1f->%.1f cold_idle=%.1f reset=%s" % [cold_no, cold_choke, warm_no, warm_choke, cold_idle_rpm, str(p3c)])
	ok = ok and p3a and p3b and p3c

	# 4. Совместный шаг 60 Гц: двигатель работает, топливо расходуется, АКБ под зарядом
	var f4 := VanFuel.new()
	f4.setup_spec(base)
	var e4 := VanElectrical.new()
	e4.setup_spec(base)
	for _i in 600:
		f4.update(DT, true, 2000.0, 4200.0, 0.5, false)
		e4.update(DT, true, 2000.0, 4200.0, true, 1, true, false)
	var p4: bool = f4.fuel_level_l < 42.0 and f4.fuel_level_l > 41.9 \
		and e4.battery_charge_ah >= 60.0 - 0.0001 and e4.voltage_v >= VanElectrical.VOLTAGE_RUNNING_MIN
	print("[SYSTEMS] combined 10s: fuel=%.4f L volt=%.2f" % [f4.fuel_level_l, e4.voltage_v])
	ok = ok and p4

	print("[SYSTEMS] RESULT ok=", ok)
	quit(0 if ok else 1)
