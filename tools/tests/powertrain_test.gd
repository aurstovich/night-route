extends SceneTree
## Проверка подключения VehicleSpec к VanPowertrain (этап 2) и изолированной
## модели крутящего момента (этап 3):
##  1) без спецификации get_idle_rpm()/get_redline_rpm() возвращают текущие константы;
##  2) базовая спецификация uaz_3741_base.tres передаётся по ссылке и даёт 800/4200;
##  3) известные значения из другой спецификации читаются без копирования;
##  4) заполненные, но UNKNOWN-поля игнорируются (fallback на константы);
##  5) set_spec(null) возвращает fallback;
##  6) передача спецификации не меняет состояние и расчётные поля VanPowertrain;
##  7) кривая WOT: интерполяция опорных точек, крайние значения, мощность P=T*n/9549;
##  8) момент двигателя: газ, температура, потери, отрицательный момент на сбросе газа,
##     отсутствие побочных эффектов для состояния VanPowertrain;
##  9) без известной/корректной кривой действует fallback базовой кривой; своя и битая кривая обрабатываются;
## 10) передаточные числа КПП/раздатки/главной пары, радиус, КПД и суммарное отношение из Spec;
## 11) теоретические обороты по скорости и отношениям (4H/4L, нейтраль, задний ход);
## 12) известная другая спецификация и fallback при UNKNOWN/отсутствии отношений;
## 13) update() реально использует новую связь оборотов со скоростью и отношениями;
## 14) тяга из момента (F = T_e * i_общ * КПД / r), отрицательный момент на сбросе
##     газа = торможение двигателем, отсечка по максимальным оборотам с гистерезисом;
## 15) сцепление: ёмкость/предельный момент, пробуксовка, ограничение момента при неполном
##     включении, fallback максимального момента;
## 16) check_shift(): защита от перекрута по отношениям/максимальным оборотам, сцепление,
##     задний ход, понижающая 4L;
## 17) режимы раздатки 2H/4H/4L: допустимость, доля тяги на передний мост, fallback;
## 18) инерция двигателя: геттер/fallback, устойчивый ХХ (регулятор ХХ), свободная раскрутка
##     и отсечка, холодная раскрутка медленнее;
## 19) инерция при пробуксовке сцепления и торможение двигателем на разных передачах;
## 20) нагрев ОЖ при работе на холостых и отсутствие самопроизвольного заглохания;
## 21) тормоза по осям: распределение рабочей системы по brake_front_bias, ручник/паркинг
##     только на задние колёса, базовое сопротивление и тормоз заглушенного двигателя.
## Запуск: godot --headless --path . -s res://tools/tests/powertrain_test.gd

const SPEC_PATH := "res://src/vehicle/specs/uaz_3741_base.tres"


func _initialize() -> void:
	_run.call_deferred()


func _near(a: float, b: float, eps: float = 0.01) -> bool:
	return absf(a - b) <= eps


func _run() -> void:
	var ok := true
	var base := load(SPEC_PATH) as VehicleSpec
	if base == null:
		print("[POWERTRAIN] FAIL: не удалось загрузить ", SPEC_PATH)
		quit(1)
		return

	# 1. Без спецификации — текущие константы
	var pt := VanPowertrain.new()
	var p1: bool = pt.spec == null and pt.get_spec() == null \
		and pt.get_idle_rpm() == VanPowertrain.IDLE_RPM \
		and pt.get_redline_rpm() == VanPowertrain.REDLINE_RPM
	print("[POWERTRAIN] no_spec: idle=%.0f redline=%.0f" % [pt.get_idle_rpm(), pt.get_redline_rpm()])
	ok = ok and p1

	# 6a. Исходное состояние до/после set_spec не меняется
	pt.reset_cold()
	pt.debug_set_running()
	var rpm_before := pt.rpm
	var coolant_before := pt.coolant_temp
	var gear_before := pt.gear
	var clutch_before := pt.clutch_engaged
	var engine_before := pt.engine_on
	pt.set_spec(base)
	var p6a: bool = pt.rpm == rpm_before and pt.coolant_temp == coolant_before \
		and pt.gear == gear_before and pt.clutch_engaged == clutch_before and pt.engine_on == engine_before
	print("[POWERTRAIN] set_spec_no_side_effects: rpm=%.1f temp=%.2f gear=%d clutch=%.2f engine=%s unchanged=%s" % [pt.rpm, pt.coolant_temp, pt.gear, pt.clutch_engaged, str(pt.engine_on), str(p6a)])
	ok = ok and p6a

	# 2. Базовая спецификация: та же ссылка, значения из .tres
	var p2: bool = pt.spec == base and pt.get_spec() == base \
		and pt.get_idle_rpm() == 800.0 and pt.get_redline_rpm() == 4200.0
	print("[POWERTRAIN] base_spec: same=%s idle=%.0f redline=%.0f" % [str(pt.spec == base), pt.get_idle_rpm(), pt.get_redline_rpm()])
	ok = ok and p2

	# 3. Другая спецификация с явно известными значениями
	var custom := VehicleSpec.new()
	custom.engine_idle_rpm = 950.0
	custom.engine_redline_rpm = 5000.0
	custom.set_confidence("engine_idle_rpm", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	custom.set_confidence("engine_redline_rpm", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	pt.set_spec(custom)
	var p3: bool = pt.spec == custom and pt.get_idle_rpm() == 950.0 and pt.get_redline_rpm() == 5000.0
	print("[POWERTRAIN] custom_spec: idle=%.0f redline=%.0f" % [pt.get_idle_rpm(), pt.get_redline_rpm()])
	ok = ok and p3

	# 4. Заполнено, но UNKNOWN — не используется, fallback на константы
	var unknown := VehicleSpec.new()
	unknown.engine_idle_rpm = 1000.0
	unknown.engine_redline_rpm = 5500.0
	pt.set_spec(unknown)
	var p4: bool = pt.spec == unknown \
		and pt.get_idle_rpm() == VanPowertrain.IDLE_RPM \
		and pt.get_redline_rpm() == VanPowertrain.REDLINE_RPM
	print("[POWERTRAIN] unknown_fallback: idle=%.0f redline=%.0f" % [pt.get_idle_rpm(), pt.get_redline_rpm()])
	ok = ok and p4

	# 5. null — снова fallback
	pt.set_spec(null)
	var p5: bool = pt.spec == null and pt.get_spec() == null \
		and pt.get_idle_rpm() == VanPowertrain.IDLE_RPM \
		and pt.get_redline_rpm() == VanPowertrain.REDLINE_RPM
	print("[POWERTRAIN] null_spec: idle=%.0f redline=%.0f" % [pt.get_idle_rpm(), pt.get_redline_rpm()])
	ok = ok and p5

	# 6b. Передача спецификации не меняет поведение update() на текущем шаге
	var pt_a := VanPowertrain.new()
	pt_a.debug_set_running()
	var ev_a := pt_a.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.5, 0.0, 0.0, false, false, false)
	var pt_b := VanPowertrain.new()
	pt_b.debug_set_running()
	pt_b.set_spec(base)
	var ev_b := pt_b.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.5, 0.0, 0.0, false, false, false)
	var p6b: bool = ev_a == ev_b and pt_a.rpm == pt_b.rpm and pt_a.drive_force == pt_b.drive_force \
		and pt_a.brake_force == pt_b.brake_force and pt_a.coolant_temp == pt_b.coolant_temp \
		and pt_a.clutch_engaged == pt_b.clutch_engaged
	print("[POWERTRAIN] update_unchanged: rpm=%.2f/%.2f drive=%.2f/%.2f brake=%.2f/%.2f" % [pt_a.rpm, pt_b.rpm, pt_a.drive_force, pt_b.drive_force, pt_a.brake_force, pt_b.brake_force])
	ok = ok and p6b

	# 7. Кривая WOT и мощность (этап 3): базовая спецификация
	pt.set_spec(base)
	var p7: bool = pt.has_torque_curve() \
		and _near(pt.get_wot_torque_nm(2200.0), 159.8) \
		and _near(pt.get_wot_torque_nm(2500.0), 159.8) \
		and _near(pt.get_wot_torque_nm(4000.0), 133.4) \
		and _near(pt.get_wot_torque_nm(2350.0), 159.8) \
		and _near(pt.get_wot_torque_nm(3250.0), 146.6) \
		and _near(pt.get_wot_torque_nm(3700.0), 138.68) \
		and _near(pt.get_wot_torque_nm(800.0), 159.8) \
		and _near(pt.get_wot_torque_nm(4500.0), 133.4) \
		and _near(pt.get_wot_power_kw(4000.0), 55.88, 0.05) \
		and _near(pt.get_wot_power_kw(4000.0) / VehicleSpec.METRIC_HP_TO_WATT * 1000.0, 76.0, 0.1) \
		and _near(pt.get_wot_power_kw(2350.0), 159.8 * 2350.0 / 9549.0, 0.01)
	print("[POWERTRAIN] wot_curve: 2200=%.1f 2500=%.1f 3250=%.1f 4000=%.1f 800=%.1f 4500=%.1f P4000=%.2f kW (%.1f hp)" % [pt.get_wot_torque_nm(2200.0), pt.get_wot_torque_nm(2500.0), pt.get_wot_torque_nm(3250.0), pt.get_wot_torque_nm(4000.0), pt.get_wot_torque_nm(800.0), pt.get_wot_torque_nm(4500.0), pt.get_wot_power_kw(4000.0), pt.get_wot_power_kw(4000.0) / VehicleSpec.METRIC_HP_TO_WATT * 1000.0])
	ok = ok and p7

	# 8. Момент двигателя: газ, температура, потери (изолированно, без влияния на состояние)
	pt.coolant_temp = 0.55
	var before_rpm := pt.rpm
	var before_engine := pt.engine_on
	var before_gear := pt.gear
	var before_clutch := pt.clutch_engaged
	var before_drive := pt.drive_force
	var before_brake := pt.brake_force
	var before_throttle := pt.throttle_input
	var before_temp := pt.coolant_temp
	var warm_wot := pt.calculate_engine_torque_nm(2350.0, 1.0, 0.55)
	var warm_half := pt.calculate_engine_torque_nm(2350.0, 0.5, 0.55)
	var warm_closed := pt.calculate_engine_torque_nm(2350.0, 0.0, 0.55)
	var cold_closed := pt.calculate_engine_torque_nm(2350.0, 0.0, VanPowertrain.TEMP_COLD)
	var cold_wot := pt.calculate_engine_torque_nm(2350.0, 1.0, VanPowertrain.TEMP_COLD)
	var mid_temp := (VanPowertrain.TEMP_COLD + VanPowertrain.TEMP_READY) * 0.5
	var mid_wot := pt.calculate_engine_torque_nm(2350.0, 1.0, mid_temp)
	var ready_wot := pt.calculate_engine_torque_nm(2350.0, 1.0, VanPowertrain.TEMP_READY)
	var cold_light := pt.calculate_engine_torque_nm(2350.0, 0.3, VanPowertrain.TEMP_COLD)
	var warm_light := pt.calculate_engine_torque_nm(2350.0, 0.3, 0.55)
	var default_temp_wot := pt.calculate_engine_torque_nm(2350.0, 1.0)
	var loss_2350 := VanPowertrain.ENGINE_FRICTION_BASE_NM + VanPowertrain.ENGINE_FRICTION_PER_RPM_NM * 2350.0 + VanPowertrain.ENGINE_PUMPING_LOSS_NM
	var p8: bool = _near(warm_wot, 159.8) \
		and _near(warm_half, 159.8 * 0.5 - loss_2350 * 0.5) \
		and _near(warm_closed, -loss_2350) and warm_closed < 0.0 \
		and _near(cold_closed, -loss_2350 * VanPowertrain.COLD_LOSS_MULT) and cold_closed < warm_closed \
		and _near(cold_wot, 159.8 * VanPowertrain.COLD_TORQUE_FACTOR_MIN) and cold_wot < warm_wot \
		and _near(mid_wot, 159.8 * (VanPowertrain.COLD_TORQUE_FACTOR_MIN + 1.0) * 0.5) \
		and _near(ready_wot, 159.8) \
		and cold_light < warm_light \
		and _near(default_temp_wot, warm_wot)
	print("[POWERTRAIN] engine_torque: warm_wot=%.2f warm_half=%.2f warm_closed=%.2f cold_closed=%.2f cold_wot=%.2f mid_wot=%.2f cold_light=%.2f warm_light=%.2f" % [warm_wot, warm_half, warm_closed, cold_closed, cold_wot, mid_wot, cold_light, warm_light])
	ok = ok and p8
	var p8b: bool = pt.rpm == before_rpm and pt.engine_on == before_engine and pt.gear == before_gear \
		and pt.clutch_engaged == before_clutch and pt.drive_force == before_drive \
		and pt.brake_force == before_brake and pt.throttle_input == before_throttle \
		and pt.coolant_temp == before_temp
	print("[POWERTRAIN] torque_no_side_effects: rpm=%.1f engine=%s gear=%d drive=%.2f temp=%.2f unchanged=%s" % [pt.rpm, str(pt.engine_on), pt.gear, pt.drive_force, pt.coolant_temp, str(p8b)])
	ok = ok and p8b

	# 9. Нет/некорректная/другая кривая: явный fallback базовой кривой; своя кривая — своя
	var no_curve := VanPowertrain.new()
	var p9_none: bool = not no_curve.has_torque_curve() \
		and _near(no_curve.get_wot_torque_nm(2350.0), 159.8, 0.01) \
		and _near(no_curve.get_wot_power_kw(2350.0), 159.8 * 2350.0 / 9549.0, 0.05) \
		and _near(no_curve.calculate_engine_torque_nm(2350.0, 1.0, 0.55), 159.8, 0.01) \
		and _near(no_curve.get_drivetrain_efficiency(), 0.85, 0.001)
	var unknown_curve := VehicleSpec.new()
	unknown_curve.engine_torque_curve_rpm = PackedFloat32Array([1000.0, 2000.0])
	unknown_curve.engine_torque_curve_nm = PackedFloat32Array([100.0, 120.0])
	no_curve.set_spec(unknown_curve)
	var p9_unknown: bool = not no_curve.has_torque_curve() \
		and _near(no_curve.get_wot_torque_nm(1500.0), 159.8, 0.01)
	var custom_curve := VehicleSpec.new()
	custom_curve.engine_torque_curve_rpm = PackedFloat32Array([1000.0, 2000.0])
	custom_curve.engine_torque_curve_nm = PackedFloat32Array([100.0, 120.0])
	custom_curve.set_confidence("engine_torque_curve_rpm", VehicleSpec.Confidence.PRELIMINARY)
	custom_curve.set_confidence("engine_torque_curve_nm", VehicleSpec.Confidence.PRELIMINARY)
	no_curve.set_spec(custom_curve)
	var custom_mid := no_curve.get_wot_torque_nm(1500.0)
	var custom_ok: bool = no_curve.has_torque_curve() and _near(custom_mid, 110.0) \
		and _near(no_curve.get_wot_torque_nm(500.0), 100.0) and _near(no_curve.get_wot_torque_nm(2500.0), 120.0) \
		and _near(no_curve.calculate_engine_torque_nm(1500.0, 1.0, 0.55), 110.0, 0.01)
	var bad_curve := VehicleSpec.new()
	bad_curve.engine_torque_curve_rpm = PackedFloat32Array([2000.0, 1000.0])
	bad_curve.engine_torque_curve_nm = PackedFloat32Array([100.0, 120.0])
	bad_curve.set_confidence("engine_torque_curve_rpm", VehicleSpec.Confidence.PRELIMINARY)
	bad_curve.set_confidence("engine_torque_curve_nm", VehicleSpec.Confidence.PRELIMINARY)
	no_curve.set_spec(bad_curve)
	var bad_ok: bool = not no_curve.has_torque_curve() \
		and _near(no_curve.get_wot_torque_nm(1500.0), 159.8, 0.01)
	var bad_size := VehicleSpec.new()
	bad_size.engine_torque_curve_rpm = PackedFloat32Array([1000.0, 2000.0])
	bad_size.engine_torque_curve_nm = PackedFloat32Array([100.0])
	bad_size.set_confidence("engine_torque_curve_rpm", VehicleSpec.Confidence.PRELIMINARY)
	bad_size.set_confidence("engine_torque_curve_nm", VehicleSpec.Confidence.PRELIMINARY)
	no_curve.set_spec(bad_size)
	var bad_size_ok: bool = not no_curve.has_torque_curve() \
		and _near(no_curve.get_wot_torque_nm(1500.0), 159.8, 0.01)
	print("[POWERTRAIN] curve_fallbacks: no_curve=%s unknown=%s custom(1500)=%.1f bad_order=%s bad_size=%s" % [str(p9_none), str(p9_unknown), custom_mid, str(bad_ok), str(bad_size_ok)])
	ok = ok and p9_none and p9_unknown and custom_ok and bad_ok and bad_size_ok

	# 10. Отношения трансмиссии из базовой спецификации
	pt.set_spec(base)
	pt.transfer_mode = "4H"
	var p10: bool = pt.get_gear_ratio(0) == 0.0 \
		and _near(pt.get_gear_ratio(1), 3.78, 0.001) and _near(pt.get_gear_ratio(2), 2.60, 0.001) \
		and _near(pt.get_gear_ratio(3), 1.55, 0.001) and _near(pt.get_gear_ratio(4), 1.00, 0.001) \
		and _near(pt.get_gear_ratio(-1), VanPowertrain.FALLBACK_REVERSE_RATIO, 0.001) \
		and _near(pt.get_transfer_ratio("2H"), 1.0, 0.001) and _near(pt.get_transfer_ratio("4H"), 1.0, 0.001) \
		and _near(pt.get_transfer_ratio("4L"), 1.94, 0.001) and _near(pt.get_transfer_ratio(), 1.0, 0.001) \
		and _near(pt.get_final_drive_ratio(), 4.625, 0.001) and _near(pt.get_wheel_radius_m(), 0.36, 0.001) \
		and _near(pt.get_drivetrain_efficiency(), 0.85, 0.001) \
		and _near(pt.get_total_ratio(1), 3.78 * 4.625, 0.01) \
		and _near(pt.get_total_ratio(4), 4.625, 0.01)
	pt.transfer_mode = "4L"
	var p10b: bool = _near(pt.get_transfer_ratio(), 1.94, 0.001) \
		and _near(pt.get_total_ratio(1), 3.78 * 1.94 * 4.625, 0.02)
	pt.transfer_mode = "4H"
	print("[POWERTRAIN] ratios: g1=%.2f g4=%.2f final=%.3f r=%.2f total1_4H=%.2f total1_4L=%.2f" % [pt.get_gear_ratio(1), pt.get_gear_ratio(4), pt.get_final_drive_ratio(), pt.get_wheel_radius_m(), 3.78 * 4.625, 3.78 * 1.94 * 4.625])
	ok = ok and p10 and p10b

	# 11. Теоретические обороты по скорости и отношениям (4H / 4L / нейтраль / задний ход)
	var speeds_4h := {1: 32.60, 2: 47.40, 3: 79.51, 4: 123.25}
	var speeds_4l := {1: 16.81, 2: 24.43, 3: 40.99, 4: 63.53}
	var p11: bool = pt.get_engine_rpm_for_gear(0, 10.0) == 0.0 \
		and pt.get_engine_rpm_for_gear(1, -5.0) == 0.0
	for g in [1, 2, 3, 4]:
		p11 = p11 and _near(pt.get_engine_rpm_for_gear(int(g), float(speeds_4h[g]) / 3.6), 4200.0, 5.0)
	p11 = p11 and _near(pt.get_engine_rpm_for_gear(1, 31.05 / 3.6), 4000.0, 5.0)
	# задний ход без известного gearbox_reverse_ratio — явный FALLBACK_REVERSE_RATIO
	p11 = p11 and _near(pt.get_engine_rpm_for_gear(-1, -10.0 / 3.6), 10.0 / 16.0 * 4200.0, 1.0) \
		and _near(pt.get_engine_rpm_for_gear(-1, 10.0 / 3.6), 0.0, 0.001)
	pt.transfer_mode = "4L"
	var rpm_4l_1 := pt.get_engine_rpm_for_gear(1, 16.81 / 3.6)
	var rpm_4l_4 := pt.get_engine_rpm_for_gear(4, 63.53 / 3.6)
	for g in [1, 2, 3, 4]:
		p11 = p11 and _near(pt.get_engine_rpm_for_gear(int(g), float(speeds_4l[g]) / 3.6), 4200.0, 5.0)
	pt.transfer_mode = "4H"
	print("[POWERTRAIN] rpm_speed: 4H 32.6km/h g1=%.1f 123.25km/h g4=%.1f 4L 16.81km/h g1=%.1f 63.53km/h g4=%.1f rev10=%.1f" % [pt.get_engine_rpm_for_gear(1, 32.60 / 3.6), pt.get_engine_rpm_for_gear(4, 123.25 / 3.6), rpm_4l_1, rpm_4l_4, pt.get_engine_rpm_for_gear(-1, -10.0 / 3.6)])
	ok = ok and p11

	# 12. Другая известная спецификация и fallback при UNKNOWN
	var ratio_spec := VehicleSpec.new()
	ratio_spec.gearbox_gear_ratios = PackedFloat32Array([3.0, 2.0, 1.5, 1.0])
	ratio_spec.gearbox_reverse_ratio = 4.0
	ratio_spec.transfer_mode_ratios = {"2H": 1.0, "4H": 1.0, "4L": 2.0}
	ratio_spec.rear_final_drive_ratio = 5.0
	ratio_spec.front_final_drive_ratio = 5.0
	ratio_spec.wheel_radius_m = 0.40
	ratio_spec.drivetrain_efficiency = 0.80
	for prop in ["gearbox_gear_ratios", "gearbox_reverse_ratio", "transfer_mode_ratios", "rear_final_drive_ratio", "front_final_drive_ratio", "wheel_radius_m", "drivetrain_efficiency"]:
		ratio_spec.set_confidence(prop, VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	pt.set_spec(ratio_spec)
	pt.transfer_mode = "4H"
	var custom_rpm_1 := (10.0 / 3.6) / 0.40 * 3.0 * 1.0 * 5.0 * 60.0 / (2.0 * PI)
	var custom_rpm_rev := (10.0 / 3.6) / 0.40 * 4.0 * 1.0 * 5.0 * 60.0 / (2.0 * PI)
	var p12: bool = _near(pt.get_gear_ratio(1), 3.0, 0.001) and _near(pt.get_gear_ratio(-1), 4.0, 0.001) \
		and _near(pt.get_total_ratio(1), 15.0, 0.01) and _near(pt.get_wheel_radius_m(), 0.40, 0.001) \
		and _near(pt.get_drivetrain_efficiency(), 0.80, 0.001) \
		and _near(pt.get_engine_rpm_for_gear(1, 10.0 / 3.6), custom_rpm_1, 0.5) \
		and _near(pt.get_engine_rpm_for_gear(-1, -10.0 / 3.6), custom_rpm_rev, 0.5)
	pt.transfer_mode = "4L"
	var p12b: bool = _near(pt.get_total_ratio(1), 30.0, 0.02) \
		and _near(pt.get_engine_rpm_for_gear(1, 10.0 / 3.6), custom_rpm_1 * 2.0, 0.5)
	var unknown_ratios := VehicleSpec.new()
	unknown_ratios.gearbox_gear_ratios = PackedFloat32Array([9.0, 8.0, 7.0, 6.0])
	unknown_ratios.gearbox_reverse_ratio = 9.0
	unknown_ratios.transfer_mode_ratios = {"4H": 5.0}
	unknown_ratios.rear_final_drive_ratio = 12.0
	unknown_ratios.wheel_radius_m = 0.50
	pt.set_spec(unknown_ratios)
	pt.transfer_mode = "4H"
	var p12c: bool = _near(pt.get_gear_ratio(1), 3.78, 0.001) \
		and _near(pt.get_gear_ratio(-1), VanPowertrain.FALLBACK_REVERSE_RATIO, 0.001) \
		and _near(pt.get_transfer_ratio(), 1.0, 0.001) and _near(pt.get_final_drive_ratio(), 4.625, 0.001) \
		and _near(pt.get_wheel_radius_m(), 0.36, 0.001) and _near(pt.get_drivetrain_efficiency(), 0.85, 0.001)
	pt.set_spec(base)
	pt.transfer_mode = "4H"
	print("[POWERTRAIN] ratio_specs: custom_rpm1=%.2f custom_rev=%.2f custom_4L=%.2f unknown_fallback=%s" % [custom_rpm_1, custom_rpm_rev, custom_rpm_1 * 2.0, str(p12c)])
	ok = ok and p12 and p12b and p12c

	# 13. update() использует новую связь оборотов со скоростью
	var drive_pt := VanPowertrain.new()
	drive_pt.set_spec(base)
	drive_pt.reset_cold()
	drive_pt.debug_set_running()
	drive_pt.gear = 1
	drive_pt.clutch_engaged = 1.0
	drive_pt.coolant_temp = 0.55
	drive_pt.rpm = 1000.0
	var test_speed_mps := 20.0 / 3.6
	var expected_rpm := drive_pt.get_engine_rpm_for_gear(1, test_speed_mps)
	for _i in 180:
		drive_pt.update(1.0 / 60.0, 0.0, test_speed_mps, false, true, 0.0, 0.0, 0.0, false, false, false)
	var p13: bool = drive_pt.engine_on and drive_pt.gear == 1 \
		and _near(drive_pt.rpm, expected_rpm, 2.0) \
		and expected_rpm > 2500.0 and expected_rpm < 2650.0
	print("[POWERTRAIN] update_ratio_rpm: speed=20.0km/h gear=1 rpm=%.2f expected=%.2f engine_on=%s" % [drive_pt.rpm, expected_rpm, str(drive_pt.engine_on)])
	ok = ok and p13

	# 14. Тяга из момента и суммарного отношения; торможение двигателем; отсечка
	var trac := VanPowertrain.new()
	trac.set_spec(base)
	trac.reset_cold()
	trac.debug_set_running()
	trac.gear = 1
	trac.clutch_engaged = 1.0
	trac.clutch_pressed = false
	trac.coolant_temp = 0.55
	trac.rpm = 2350.0
	trac.transfer_mode = "4H"
	var speed_2350 := 18.243 / 3.6
	var ratio_1 := trac.get_total_ratio(1)
	var eta := trac.get_drivetrain_efficiency()
	var rad := trac.get_wheel_radius_m()
	var loss_trac_2350 := VanPowertrain.ENGINE_FRICTION_BASE_NM + VanPowertrain.ENGINE_FRICTION_PER_RPM_NM * 2350.0 + VanPowertrain.ENGINE_PUMPING_LOSS_NM
	trac.update(1.0 / 60.0, 0.0, speed_2350, false, true, 1.0, 0.0, 0.0, false, false, false)
	var drive_expected := 159.8 * ratio_1 * eta / rad
	var p14a: bool = _near(trac.drive_force, drive_expected, 5.0) \
		and _near(trac.brake_force, 4.0, 0.001) and not trac.limiter_active \
		and not trac.clutch_slipping and _near(trac.clutch_torque_nm, 159.8, 0.01) \
		and _near(trac.clutch_capacity_nm, 200.0, 0.01)
	var drive_actual := trac.drive_force
	var brake_actual := trac.brake_force
	# сброс газа: отрицательный момент = торможение двигателем; brake_force остаётся базовым 4.0
	trac.rpm = 2350.0
	trac.limiter_active = false
	trac.clutch_engaged = 1.0
	trac.update(1.0 / 60.0, 0.0, speed_2350, false, true, 0.0, 0.0, 0.0, false, false, false)
	var overrun_expected := -loss_trac_2350 * ratio_1 * eta / rad
	var p14b: bool = _near(trac.drive_force, overrun_expected, 5.0) and trac.drive_force < 0.0 \
		and _near(trac.brake_force, 4.0, 0.001) and not trac.clutch_slipping \
		and _near(trac.clutch_torque_nm, -loss_trac_2350, 0.01)
	var overrun_actual := trac.drive_force
	var overrun_brake := trac.brake_force
	# отсечка по максимальным оборотам на 4-й передаче
	var lim := VanPowertrain.new()
	lim.set_spec(base)
	lim.reset_cold()
	lim.debug_set_running()
	lim.gear = 4
	lim.clutch_engaged = 1.0
	lim.clutch_pressed = false
	lim.coolant_temp = 0.55
	lim.rpm = 4250.0
	lim.limiter_active = false
	var speed_high := 124.0 / 3.6
	lim.update(1.0 / 60.0, 0.0, speed_high, false, true, 1.0, 0.0, 0.0, false, false, false)
	var lim_cut := lim.limiter_active and lim.drive_force < 0.0
	var rpm_cut := lim.rpm
	var cut_drive := lim.drive_force
	lim.rpm = 4000.0
	var speed_resume := 118.0 / 3.6
	lim.update(1.0 / 60.0, 0.0, speed_resume, false, true, 1.0, 0.0, 0.0, false, false, false)
	var lim_resume := not lim.limiter_active and lim.drive_force > 0.0
	var p14c: bool = lim_cut and lim_resume
	print("[POWERTRAIN] traction: drive=%.1f(expected %.1f) brake=%.2f | overrun=%.1f(expected %.1f) brake=%.2f | limiter_cut=%s(rpm %.1f drive %.1f) resume=%s" % [drive_actual, drive_expected, brake_actual, overrun_actual, overrun_expected, overrun_brake, str(lim_cut), rpm_cut, cut_drive, str(lim_resume)])
	ok = ok and p14a and p14b and p14c

	# 15. Сцепление: ёмкость, ограничение момента и пробуксовка
	var cl := VanPowertrain.new()
	cl.set_spec(base)
	cl.reset_cold()
	cl.debug_set_running()
	cl.gear = 1
	cl.clutch_engaged = 0.5
	cl.clutch_pressed = false
	cl.coolant_temp = 0.55
	cl.rpm = 2350.0
	cl.transfer_mode = "4H"
	cl.update(1.0 / 60.0, 0.0, speed_2350, false, true, 1.0, 0.0, 0.0, false, false, false)
	var u_after := cl.clutch_engaged
	var cap_expected := cl.get_clutch_max_torque_nm() * pow(u_after, VanPowertrain.CLUTCH_CAPACITY_EXPONENT)
	var drive_cap_expected := cl.clutch_torque_nm * cl.get_total_ratio(1) * cl.get_drivetrain_efficiency() / cl.get_wheel_radius_m()
	var p15a: bool = _near(cl.clutch_capacity_nm, cap_expected, 0.05) \
		and _near(cl.clutch_capacity_nm, 200.0 * pow(u_after, 1.5), 0.05) \
		and _near(cl.clutch_torque_nm, cl.clutch_capacity_nm, 0.01) \
		and cl.clutch_torque_nm < 159.0 \
		and cl.clutch_slipping \
		and _near(cl.drive_force, drive_cap_expected, 0.5)
	var cap_actual := cl.clutch_capacity_nm
	var torque_actual := cl.clutch_torque_nm
	var cap_drive := cl.drive_force
	# трогание с пробуксовкой: обороты двигателя выше wheel_rpm, момент ниже ёмкости проходит полностью
	var cl2 := VanPowertrain.new()
	cl2.set_spec(base)
	cl2.reset_cold()
	cl2.debug_set_running()
	cl2.gear = 1
	cl2.clutch_engaged = 0.6
	cl2.clutch_pressed = false
	cl2.coolant_temp = 0.55
	cl2.rpm = 1500.0
	cl2.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.5, 0.0, 0.0, false, false, false)
	var launch_torque_expected := cl2.calculate_engine_torque_nm(cl2.rpm, 0.5, 0.55)
	var p15b: bool = cl2.clutch_slipping and cl2.clutch_slip_rpm > 1000.0 \
		and _near(cl2.clutch_torque_nm, launch_torque_expected, 0.5) \
		and cl2.clutch_torque_nm < cl2.clutch_capacity_nm \
		and cl2.drive_force > 0.0
	var unknown_clutch := VehicleSpec.new()
	unknown_clutch.clutch_max_torque_nm = 999.0
	cl.set_spec(unknown_clutch)
	var p15c: bool = _near(cl.get_clutch_max_torque_nm(), VanPowertrain.FALLBACK_CLUTCH_MAX_TORQUE_NM, 0.001)
	print("[POWERTRAIN] clutch: partial(u=%.2f) cap=%.1f torque=%.1f drive=%.1f slipping=%s | launch slip=%.1f torque=%.1f cap=%.1f | unknown_fallback=%s" % [u_after, cap_actual, torque_actual, cap_drive, str(cl.clutch_slipping), cl2.clutch_slip_rpm, cl2.clutch_torque_nm, cl2.clutch_capacity_nm, str(p15c)])
	ok = ok and p15a and p15b and p15c

	# 16. check_shift: защита от перекрута по отношениям, сцепление, задний ход, 4L
	var shift := VanPowertrain.new()
	shift.set_spec(base)
	shift.reset_cold()
	shift.debug_set_running()
	shift.transfer_mode = "4H"
	shift.gear = 0
	var s_33 := shift.check_shift(1, 30.0, 33.0 / 3.6, true)
	var s_31 := shift.check_shift(1, 30.0, 31.0 / 3.6, true)
	var s_48 := shift.check_shift(2, 48.0, 48.0 / 3.6, true)
	var s_46 := shift.check_shift(2, 46.0, 46.0 / 3.6, true)
	var s_noclutch := shift.check_shift(1, 10.0, 10.0 / 3.6, false)
	var p16: bool = s_33.contains("Слишком быстро") and s_31 == "" \
		and s_48.contains("Слишком быстро") and s_46 == "" \
		and s_noclutch == "Выжмите сцепление (Shift)" \
		and shift.check_shift(-1, 11.0, 11.0 / 3.6, true).contains("Остановитесь") \
		and shift.check_shift(-1, 10.0, -10.0 / 3.6, true) == "" \
		and shift.check_shift(-1, 20.0, -20.0 / 3.6, true).contains("Слишком быстро")
	shift.transfer_mode = "4L"
	var s_4l_18 := shift.check_shift(1, 18.0, 18.0 / 3.6, true)
	var s_4l_16 := shift.check_shift(1, 16.0, 16.0 / 3.6, true)
	var p16b: bool = s_4l_18.contains("Слишком быстро") and s_4l_16 == ""
	shift.transfer_mode = "4H"
	print("[POWERTRAIN] check_shift: 4H 1st/33=%s 31=%s 2nd/48=%s 46=%s | 4L 18=%s 16=%s | no_clutch=%s" % [s_33, s_31, s_48, s_46, s_4l_18, s_4l_16, s_noclutch])
	ok = ok and p16 and p16b

	# 17. Режимы раздатки и распределение тяги по осям
	var tr_mode := VanPowertrain.new()
	tr_mode.set_spec(base)
	tr_mode.reset_cold()
	tr_mode.debug_set_running()
	var p17: bool = tr_mode.transfer_mode == "4H" \
		and tr_mode.is_front_axle_driven() and _near(tr_mode.get_front_drive_fraction(), 0.5, 0.001) \
		and tr_mode.set_transfer_mode("2H") and not tr_mode.is_front_axle_driven() \
		and _near(tr_mode.get_front_drive_fraction(), 0.0, 0.001) \
		and tr_mode.set_transfer_mode("4L") and tr_mode.is_front_axle_driven() \
		and _near(tr_mode.get_front_drive_fraction(), 0.5, 0.001) \
		and _near(tr_mode.get_total_ratio(1), 3.78 * 1.94 * 4.625, 0.02) \
		and not tr_mode.set_transfer_mode("X") and tr_mode.transfer_mode == "4L" \
		and not tr_mode.set_transfer_mode("") and tr_mode.transfer_mode == "4L" \
		and tr_mode.set_transfer_mode("4H") and tr_mode.transfer_mode == "4H"
	var unknown_modes := VehicleSpec.new()
	tr_mode.set_spec(unknown_modes)
	var p17b: bool = tr_mode.is_front_axle_driven() and _near(tr_mode.get_front_drive_fraction(), 0.5, 0.001) \
		and tr_mode.set_transfer_mode("2H") and tr_mode.is_front_axle_driven() \
		and _near(tr_mode.get_front_drive_fraction(), 0.5, 0.001) \
		and not tr_mode.set_transfer_mode("X")
	print("[POWERTRAIN] transfer: base_modes=%s unknown_fallback=%s" % [str(p17), str(p17b)])
	ok = ok and p17 and p17b

	# 18. Инерция двигателя: геттер/fallback, устойчивый ХХ и регулятор ХХ
	var inertia_pt := VanPowertrain.new()
	var p18a: bool = _near(inertia_pt.get_engine_inertia_kg_m2(), VanPowertrain.FALLBACK_ENGINE_INERTIA_KG_M2, 0.0001)
	inertia_pt.set_spec(base)
	p18a = p18a and _near(inertia_pt.get_engine_inertia_kg_m2(), 0.20, 0.0001)
	var inertia_spec := VehicleSpec.new()
	inertia_spec.engine_inertia_kg_m2 = 0.35
	inertia_spec.set_confidence("engine_inertia_kg_m2", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	inertia_pt.set_spec(inertia_spec)
	p18a = p18a and _near(inertia_pt.get_engine_inertia_kg_m2(), 0.35, 0.0001)
	var inertia_unknown := VehicleSpec.new()
	inertia_unknown.engine_inertia_kg_m2 = 0.99
	inertia_pt.set_spec(inertia_unknown)
	p18a = p18a and _near(inertia_pt.get_engine_inertia_kg_m2(), 0.20, 0.0001)

	var idle_pt := VanPowertrain.new()
	idle_pt.set_spec(base)
	idle_pt.reset_cold()
	idle_pt.debug_set_running()
	idle_pt.coolant_temp = 0.55
	idle_pt.rpm = 600.0
	for _i in 300:
		idle_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, false, false)
	var idle_rpm := idle_pt.rpm
	var idle_net_torque := idle_pt.engine_torque_nm
	var idle_torque := idle_pt.idle_torque_nm
	var p18b: bool = idle_pt.engine_on and _near(idle_rpm, 800.0, 5.0) \
		and _near(idle_net_torque, 0.0, 1.0) and idle_torque > 15.0 \
		and idle_pt.clutch_torque_nm == 0.0
	print("[POWERTRAIN] idle_governor: rpm=%.2f net_torque=%.2f idle_torque=%.2f engine_on=%s inertia=%s" % [idle_rpm, idle_net_torque, idle_torque, str(idle_pt.engine_on), str(p18a)])
	ok = ok and p18a and p18b

	# 19. Свободная раскрутка с инерцией, отсечка и влияние температуры
	var rev_pt := VanPowertrain.new()
	rev_pt.set_spec(base)
	rev_pt.reset_cold()
	rev_pt.debug_set_running()
	rev_pt.coolant_temp = 0.55
	var max_rev := 0.0
	var rev_limiter_seen := false
	for _i in 180:
		rev_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 1.0, 0.0, 0.0, false, false, false)
		max_rev = maxf(max_rev, rev_pt.rpm)
		if rev_pt.limiter_active:
			rev_limiter_seen = true
	var p19a: bool = max_rev > 3900.0 and max_rev <= VanPowertrain.REDLINE_RPM * 1.03 + 0.01 \
		and rev_limiter_seen and rev_pt.engine_on
	var warm_rev := VanPowertrain.new()
	warm_rev.set_spec(base)
	warm_rev.reset_cold()
	warm_rev.debug_set_running()
	warm_rev.coolant_temp = 0.55
	warm_rev.rpm = 800.0
	var cold_rev := VanPowertrain.new()
	cold_rev.set_spec(base)
	cold_rev.reset_cold()
	cold_rev.debug_set_running()
	cold_rev.coolant_temp = VanPowertrain.TEMP_COLD
	cold_rev.rpm = 800.0
	for _i in 30:
		warm_rev.update(1.0 / 60.0, 0.0, 0.0, false, true, 1.0, 0.0, 0.0, false, false, false)
		cold_rev.update(1.0 / 60.0, 0.0, 0.0, false, true, 1.0, 0.0, 0.0, false, false, false)
	var p19b: bool = warm_rev.rpm > cold_rev.rpm + 100.0 and cold_rev.rpm > 900.0 and warm_rev.rpm > 1500.0
	print("[POWERTRAIN] free_rev: max=%.1f limiter=%s final=%.1f | warm30=%.1f cold30=%.1f" % [max_rev, str(rev_limiter_seen), rev_pt.rpm, warm_rev.rpm, cold_rev.rpm])
	ok = ok and p19a and p19b

	# 20. Инерция при пробуксовке сцепления и торможение двигателем на разных передачах
	var slip_pt := VanPowertrain.new()
	slip_pt.set_spec(base)
	slip_pt.reset_cold()
	slip_pt.debug_set_running()
	slip_pt.gear = 1
	slip_pt.clutch_engaged = 0.2
	slip_pt.clutch_pressed = false
	slip_pt.coolant_temp = 0.55
	slip_pt.rpm = 1500.0
	slip_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.5, 0.0, 0.0, false, false, false)
	var slip_inertia_expected := 1500.0 + (slip_pt.engine_torque_nm - slip_pt.clutch_torque_nm) \
		* (VanPowertrain.RPM_PER_RAD_S / 0.20) / 60.0
	var p20a: bool = _near(slip_pt.rpm, slip_inertia_expected, 0.5) and slip_pt.rpm > 1520.0 \
		and slip_pt.clutch_slipping and slip_pt.clutch_torque_nm < slip_pt.engine_torque_nm

	var eb1 := VanPowertrain.new()
	eb1.set_spec(base)
	eb1.reset_cold()
	eb1.debug_set_running()
	eb1.gear = 1
	eb1.clutch_engaged = 1.0
	eb1.coolant_temp = 0.55
	eb1.rpm = 2350.0
	eb1.update(1.0 / 60.0, 0.0, speed_2350, false, true, 0.0, 0.0, 0.0, false, false, false)
	var eb4 := VanPowertrain.new()
	eb4.set_spec(base)
	eb4.reset_cold()
	eb4.debug_set_running()
	eb4.gear = 4
	eb4.clutch_engaged = 1.0
	eb4.coolant_temp = 0.55
	eb4.rpm = 2350.0
	eb4.update(1.0 / 60.0, 0.0, 68.959 / 3.6, false, true, 0.0, 0.0, 0.0, false, false, false)
	var p20b: bool = eb1.drive_force < 0.0 and eb4.drive_force < 0.0 \
		and _near(eb4.drive_force, eb1.drive_force / 3.78, 5.0) \
		and _near(eb1.idle_torque_nm, 0.0, 0.001)
	var neutral_eb := VanPowertrain.new()
	neutral_eb.set_spec(base)
	neutral_eb.reset_cold()
	neutral_eb.debug_set_running()
	neutral_eb.clutch_engaged = 0.0
	neutral_eb.coolant_temp = 0.55
	neutral_eb.rpm = 2000.0
	neutral_eb.gear = 1
	neutral_eb.clutch_pressed = true
	neutral_eb.update(1.0 / 60.0, 0.0, speed_2350, false, true, 0.0, 0.0, 0.0, false, false, true)
	var p20c: bool = neutral_eb.drive_force == 0.0 and neutral_eb.clutch_torque_nm == 0.0
	print("[POWERTRAIN] inertia_slip: rpm=%.2f(expected %.2f) slip=%.1f torque=%.1f | engine_brake g1=%.1f g4=%.1f neutral=%.1f" % [slip_pt.rpm, slip_inertia_expected, slip_pt.clutch_slip_rpm, slip_pt.clutch_torque_nm, eb1.drive_force, eb4.drive_force, neutral_eb.drive_force])
	ok = ok and p20a and p20b and p20c

	# 21. Нагрев ОЖ на холостых и устойчивость двигателя
	var cool_pt := VanPowertrain.new()
	cool_pt.set_spec(base)
	cool_pt.reset_cold()
	cool_pt.debug_set_running()
	cool_pt.coolant_temp = 0.55
	cool_pt.rpm = 800.0
	for _i in 120:
		cool_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, false, false)
	var p21: bool = cool_pt.engine_on and cool_pt.coolant_temp > 0.555 \
		and _near(cool_pt.rpm, 800.0, 5.0) and not cool_pt.clutch_slipping
	print("[POWERTRAIN] cooling_idle: temp=%.3f rpm=%.2f engine_on=%s" % [cool_pt.coolant_temp, cool_pt.rpm, str(cool_pt.engine_on)])
	ok = ok and p21

	# 22. Тормоза по осям: bias рабочей системы, ручник/паркинг только задние, базовое сопротивление
	var bias_pt := VanPowertrain.new()
	var p22a: bool = _near(bias_pt.get_brake_front_bias(), VanPowertrain.FALLBACK_BRAKE_FRONT_BIAS, 0.001)
	bias_pt.set_spec(base)
	p22a = p22a and _near(bias_pt.get_brake_front_bias(), 0.5, 0.001)
	var bias_spec := VehicleSpec.new()
	bias_spec.brake_front_bias = 0.6
	bias_spec.set_confidence("brake_front_bias", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	bias_pt.set_spec(bias_spec)
	p22a = p22a and _near(bias_pt.get_brake_front_bias(), 0.6, 0.001)
	var bias_unknown := VehicleSpec.new()
	bias_unknown.brake_front_bias = 0.9
	bias_pt.set_spec(bias_unknown)
	p22a = p22a and _near(bias_pt.get_brake_front_bias(), 0.5, 0.001)

	var brk_pt := VanPowertrain.new()
	brk_pt.set_spec(base)
	brk_pt.reset_cold()
	brk_pt.debug_set_running()
	brk_pt.coolant_temp = 0.55
	brk_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.5, 0.0, false, false, false)
	var p22b: bool = _near(brk_pt.brake_force, 27.5, 0.001) \
		and _near(brk_pt.brake_front_force, 27.5, 0.001) \
		and _near(brk_pt.brake_rear_force, 27.5, 0.001)
	brk_pt.set_spec(bias_spec)
	brk_pt.reset_cold()
	brk_pt.debug_set_running()
	brk_pt.coolant_temp = 0.55
	brk_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.5, 0.0, false, false, false)
	var p22c: bool = _near(brk_pt.brake_force, 27.5, 0.001) \
		and _near(brk_pt.brake_front_force, 33.0, 0.001) \
		and _near(brk_pt.brake_rear_force, 22.0, 0.001) \
		and _near(2.0 * (brk_pt.brake_front_force + brk_pt.brake_rear_force), 110.0, 0.01)
	# ручник и паркинг — только задние колёса
	brk_pt.set_spec(base)
	brk_pt.reset_cold()
	brk_pt.debug_set_running()
	brk_pt.coolant_temp = 0.55
	brk_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, true, false, false)
	var p22d: bool = _near(brk_pt.brake_force, 130.0, 0.001) and brk_pt.brake_front_force == 0.0 \
		and _near(brk_pt.brake_rear_force, 130.0, 0.001)
	brk_pt.reset_cold()
	brk_pt.debug_set_running()
	brk_pt.coolant_temp = 0.55
	brk_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, true, false)
	var p22e: bool = _near(brk_pt.brake_force, 130.0, 0.001) and brk_pt.brake_front_force == 0.0 \
		and _near(brk_pt.brake_rear_force, 130.0, 0.001)
	# без тормоза — базовое сопротивление 4.0 на все колёса
	brk_pt.reset_cold()
	brk_pt.debug_set_running()
	brk_pt.coolant_temp = 0.55
	brk_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, false, false)
	var p22f: bool = _near(brk_pt.brake_force, 4.0, 0.001) and _near(brk_pt.brake_front_force, 4.0, 0.001) \
		and _near(brk_pt.brake_rear_force, 4.0, 0.001)
	# заглушенный двигатель: 24 на все колёса; с паркингом — 130 только задние
	brk_pt.reset_cold()
	brk_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, false, false)
	var p22g: bool = _near(brk_pt.brake_force, 24.0, 0.001) and _near(brk_pt.brake_front_force, 24.0, 0.001) \
		and _near(brk_pt.brake_rear_force, 24.0, 0.001)
	brk_pt.reset_cold()
	brk_pt.update(1.0 / 60.0, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, true, false)
	var p22h: bool = _near(brk_pt.brake_force, 130.0, 0.001) and brk_pt.brake_front_force == 0.0 \
		and _near(brk_pt.brake_rear_force, 130.0, 0.001)
	print("[POWERTRAIN] brakes: bias=%s service=%s bias0.6=%s handbrake=%s park=%s base=%s off=%s off_park=%s" % [str(p22a), str(p22b), str(p22c), str(p22d), str(p22e), str(p22f), str(p22g), str(p22h)])
	ok = ok and p22a and p22b and p22c and p22d and p22e and p22f and p22g and p22h

	print("[POWERTRAIN] RESULT ok=", ok)
	quit(0 if ok else 1)
