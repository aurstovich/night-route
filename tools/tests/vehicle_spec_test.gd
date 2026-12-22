extends SceneTree
## Проверка VehicleSpec (запуск: godot --headless --path . -s res://tools/tests/vehicle_spec_test.gd):
##  1) создание ресурса и значения по умолчанию;
##  2) чтение/запись характеристик и все уровни достоверности (Confidence);
##  3) загрузка базовой конфигурации src/vehicle/specs/uaz_3741_base.tres;
##  4) новые технические поля (ХХ/максимальные обороты, кривая момента, карта раздатки,
##     передние режимы, радиус колеса, масса) и корректность массивов;
##  5) независимость нескольких разных конфигураций;
##  6) validate(): базовая конфигурация валидна, предупреждений нет;
##  7) validate(): неизвестные значения не считаются ошибкой;
##  8) validate(): неверное количество и нулевые/отрицательные передаточные числа;
##  9) validate(): известные поля с недопустимыми значениями;
## 10) validate(): согласованность раздаточной коробки, карты режимов и переднего моста;
## 11) validate(): противоречия (объём, обороты момента, массы, ГБО) и предупреждения;
## 12) validate(): обороты, кривая момента, КПД, карта раздатки;
## 13) validate(): другие конфигурации автомобилей.
## Связка с Van и отсутствие влияния на поведение проверяются планом --plan=spectest.

const SPEC_PATH := "res://src/vehicle/specs/uaz_3741_base.tres"


func _initialize() -> void:
	_run.call_deferred()


func _near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps


func _has_error(res: Dictionary, part: String) -> bool:
	for e in res["errors"]:
		if str(e).contains(part):
			return true
	return false


func _has_warning(res: Dictionary, part: String) -> bool:
	for w in res["warnings"]:
		if str(w).contains(part):
			return true
	return false


func _run() -> void:
	var ok := true

	# 1. Создание ресурса
	var spec := VehicleSpec.new()
	var p1: bool = spec != null and spec is Resource and spec.resource_path == "" \
		and spec.resource_name == "" and spec.vehicle_model == "" and spec.engine_model == "" \
		and spec.engine_cylinders == 0 and spec.engine_power_hp == 0.0 \
		and spec.gearbox_gear_ratios.is_empty() and spec.transfer_ratios.is_empty() \
		and spec.drive_modes.is_empty() and not spec.has_transfer_case \
		and spec.confidence.is_empty() and spec.get_confidence("engine_model") == VehicleSpec.Confidence.UNKNOWN
	print("[SPEC] create: model='%s' ratios=%d modes=%d confidence=%d" % [spec.vehicle_model, spec.gearbox_gear_ratios.size(), spec.drive_modes.size(), spec.get_confidence("engine_model")])
	ok = ok and p1

	# 2. Чтение/запись характеристик и все уровни достоверности
	spec.resource_name = "Тестовая конфигурация"
	spec.vehicle_model = "Тест-1"
	spec.engine_power_hp = 120.0
	spec.gearbox_forward_gears = 3
	spec.gearbox_gear_ratios = PackedFloat32Array([4.0, 2.2, 1.0])
	spec.set_confidence("engine_power_hp", VehicleSpec.Confidence.PRELIMINARY)
	var conf_prelim: bool = spec.get_confidence("engine_power_hp") == VehicleSpec.Confidence.PRELIMINARY \
		and spec.is_known("engine_power_hp") and spec.confidence_label("engine_power_hp") == "предварительно"
	spec.set_confidence("vehicle_model", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var conf_assumption: bool = spec.get_confidence("vehicle_model") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and spec.is_known("vehicle_model") and spec.confidence_label("vehicle_model") == "проектное допущение"
	spec.set_confidence("engine_model", VehicleSpec.Confidence.FACTORY_CONFIRMED)
	var conf_factory: bool = spec.get_confidence("engine_model") == VehicleSpec.Confidence.FACTORY_CONFIRMED \
		and spec.is_known("engine_model") and spec.confidence_label("engine_model") == "подтверждено документацией"
	spec.set_confidence("engine_power_hp", VehicleSpec.Confidence.UNKNOWN)
	var conf_unknown: bool = spec.get_confidence("engine_power_hp") == VehicleSpec.Confidence.UNKNOWN \
		and not spec.is_known("engine_power_hp") and not spec.confidence.has("engine_power_hp") \
		and spec.confidence_label("engine_power_hp") == "неизвестно"
	# clamp уровней и отсутствующий ключ
	spec.set_confidence("engine_power_hp", 99)
	var clamp_hi: bool = spec.get_confidence("engine_power_hp") == VehicleSpec.Confidence.FACTORY_CONFIRMED
	spec.set_confidence("engine_power_hp", -5)
	var clamp_lo: bool = spec.get_confidence("engine_power_hp") == VehicleSpec.Confidence.UNKNOWN
	var missing: bool = spec.get_confidence("nonexistent_field") == VehicleSpec.Confidence.UNKNOWN
	var p2: bool = spec.resource_name == "Тестовая конфигурация" and spec.vehicle_model == "Тест-1" \
		and _near(spec.engine_power_hp, 120.0) and spec.gearbox_forward_gears == 3 \
		and spec.gearbox_gear_ratios.size() == 3 and _near(spec.gearbox_gear_ratios[1], 2.2) \
		and conf_prelim and conf_assumption and conf_factory and conf_unknown and clamp_hi and clamp_lo and missing
	print("[SPEC] fields/confidence: prelim=%s assumption=%s factory=%s unknown=%s clamp=%s/%s missing=%s" % [str(conf_prelim), str(conf_assumption), str(conf_factory), str(conf_unknown), str(clamp_hi), str(clamp_lo), str(missing)])
	ok = ok and p2

	# 3. Загрузка базовой конфигурации .tres
	var base_res := load(SPEC_PATH)
	var base := base_res as VehicleSpec
	if base == null:
		print("[SPEC] FAIL: не удалось загрузить ", SPEC_PATH)
		quit(1)
		return
	var p3: bool = base is VehicleSpec and base.resource_path == SPEC_PATH \
		and base.resource_name == "УАЗ-3741 (базовая конфигурация)" \
		and base.vehicle_model == "УАЗ-3741" and base.description != "" \
		and base.production_period == "конец 1990-х" \
		and base.engine_model == "УМЗ-4178.10" and _near(base.engine_displacement_cm3, 2445.0) \
		and base.engine_cylinders == 4 and base.engine_layout == "рядное" \
		and base.engine_type == "бензиновый атмосферный" \
		and _near(base.engine_power_hp, 76.0) and _near(base.engine_power_rpm, 4000.0) \
		and _near(base.engine_torque_nm, 159.8) and _near(base.engine_torque_rpm_min, 2200.0) \
		and _near(base.engine_torque_rpm_max, 2500.0) and _near(base.engine_compression_ratio, 7.0) \
		and base.engine_firing_order == "1-2-4-3" and base.engine_fuel_system == "карбюратор" \
		and _near(base.engine_bore_mm, 92.0) and _near(base.engine_stroke_mm, 92.0) \
		and base.fuel_type == "бензин" and base.fuel_supply_type == "карбюратор" \
		and not base.has_second_fuel_type and not base.has_lpg \
		and base.gearbox_type == "механическая" and base.gearbox_forward_gears == 4 \
		and base.gearbox_sync_type == "синхронизаторы на всех передачах переднего хода" \
		and base.has_transfer_case and base.has_selectable_front_axle and not base.has_center_differential \
		and base.front_axle_type != "" and base.rear_axle_type != "" \
		and _near(base.front_final_drive_ratio, 4.625) and _near(base.rear_final_drive_ratio, 4.625) \
		and base.differential_type == "конический" and not base.has_locking_differentials \
		and base.front_joint_type != "" \
		and base.front_suspension_type != "" and base.rear_suspension_type != "" \
		and base.spring_type != "" and base.shock_absorber_type != "" \
		and base.steering_type == "червяк с двухгребневым роликом" and not base.has_power_steering \
		and base.service_brake_type == "гидравлическая" and base.brake_circuits == 2 \
		and base.brake_mechanism_type != "" and base.has_vacuum_booster \
		and base.parking_brake_type != "" \
		and _near(base.nominal_voltage_v, 12.0) and base.grounding_type != ""
	var curve_rpm := base.engine_torque_curve_rpm
	var curve_nm := base.engine_torque_curve_nm
	var p3b: bool = _near(base.engine_idle_rpm, 800.0) and _near(base.engine_redline_rpm, 4200.0) \
		and _near(base.engine_inertia_kg_m2, 0.2) and _near(base.brake_front_bias, 0.5) \
		and _near(base.curb_weight_kg, 1500.0) and _near(base.wheel_radius_m, 0.36) \
		and _near(base.drivetrain_efficiency, 0.85) and _near(base.clutch_max_torque_nm, 200.0) \
		and _near(base.fuel_tank_capacity_l, 42.0) and base.fuel_tank_count == 1 \
		and _near(base.battery_capacity_ah, 60.0) \
		and curve_rpm.size() == 3 and curve_nm.size() == 3 \
		and _near(curve_rpm[0], 2200.0) and _near(curve_rpm[1], 2500.0) and _near(curve_rpm[2], 4000.0) \
		and _near(curve_nm[0], 159.8) and _near(curve_nm[1], 159.8) and _near(curve_nm[2], 133.4) \
		and base.transfer_mode_ratios.size() == 3 \
		and _near(float(base.transfer_mode_ratios.get("2H", 0.0)), 1.0) \
		and _near(float(base.transfer_mode_ratios.get("4H", 0.0)), 1.0) \
		and _near(float(base.transfer_mode_ratios.get("4L", 0.0)), 1.94) \
		and base.transfer_front_modes.size() == 2 \
		and base.transfer_front_modes[0] == "4H" and base.transfer_front_modes[1] == "4L"
	print("[SPEC] load: path=%s model='%s' engine='%s' power=%.0f hp torque=%.1f Nm" % [base.resource_path, base.vehicle_model, base.engine_model, base.engine_power_hp, base.engine_torque_nm])
	print("[SPEC] new fields: idle=%.0f redline=%.0f curve=%d wheel_r=%.2f curb=%.0f map=%d front=%s" % [base.engine_idle_rpm, base.engine_redline_rpm, curve_rpm.size(), base.wheel_radius_m, base.curb_weight_kg, base.transfer_mode_ratios.size(), str(base.transfer_front_modes)])
	ok = ok and p3 and p3b

	# 4. Массивы передаточных чисел, раздатки и режимов привода
	var gr := base.gearbox_gear_ratios
	var tr := base.transfer_ratios
	var dm := base.drive_modes
	var p4: bool = gr.size() == base.gearbox_forward_gears and gr.size() == 4 \
		and _near(gr[0], 3.78) and _near(gr[1], 2.60) and _near(gr[2], 1.55) and _near(gr[3], 1.00) \
		and tr.size() == 2 and _near(tr[0], 1.00) and _near(tr[1], 1.94) \
		and dm.size() == 3 and dm[0] == "2H" and dm[1] == "4H" and dm[2] == "4L" \
		and base.gearbox_reverse_ratio == 0.0 \
		and base.engine_torque_curve_rpm.size() == base.engine_torque_curve_nm.size() \
		and base.transfer_front_modes.size() == 2
	print("[SPEC] arrays: gears=%s transfer=%s modes=%s reverse_ratio=%.2f(unknown=%s)" % [str(gr), str(tr), str(dm), base.gearbox_reverse_ratio, str(base.get_confidence("gearbox_reverse_ratio") == VehicleSpec.Confidence.UNKNOWN)])
	ok = ok and p4

	# 5. Несколько разных конфигураций
	var custom := VehicleSpec.new()
	custom.resource_name = "Другая конфигурация"
	custom.vehicle_model = "Тест-2"
	custom.engine_model = "Другой двигатель"
	custom.engine_power_hp = 150.0
	custom.gearbox_forward_gears = 5
	custom.gearbox_gear_ratios = PackedFloat32Array([4.1, 2.4, 1.6, 1.2, 1.0])
	custom.drive_modes = PackedStringArray(["2H", "4H"])
	custom.set_confidence("engine_power_hp", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var p5: bool = custom.resource_path == "" and custom.vehicle_model == "Тест-2" \
		and custom.engine_model == "Другой двигатель" and _near(custom.engine_power_hp, 150.0) \
		and custom.gearbox_gear_ratios.size() == 5 and custom.drive_modes.size() == 2 \
		and custom.get_confidence("engine_power_hp") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.engine_model == "УМЗ-4178.10" and _near(base.engine_power_hp, 76.0) \
		and base.gearbox_gear_ratios.size() == 4 and _near(base.gearbox_gear_ratios[0], 3.78) \
		and base.drive_modes.size() == 3 \
		and base.get_confidence("engine_power_hp") == VehicleSpec.Confidence.PRELIMINARY \
		and spec.vehicle_model == "Тест-1" and spec.gearbox_gear_ratios.size() == 3
	print("[SPEC] multiple: custom='%s' gears=%d base='%s' base_gears=%d spec='%s'" % [custom.resource_name, custom.gearbox_gear_ratios.size(), base.engine_model, base.gearbox_gear_ratios.size(), spec.vehicle_model])
	ok = ok and p5

	# 6. Достоверность базовой конфигурации: проектные допущения, предварительные, неизвестные; FACTORY_CONFIRMED не заявлен
	var factory_count := 0
	for key in base.confidence.keys():
		if base.get_confidence(str(key)) == VehicleSpec.Confidence.FACTORY_CONFIRMED:
			factory_count += 1
	var p6: bool = base.get_confidence("engine_model") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("gearbox_gear_ratios") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("front_final_drive_ratio") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("nominal_voltage_v") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("curb_weight_kg") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("wheel_radius_m") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("engine_idle_rpm") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("engine_redline_rpm") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("transfer_mode_ratios") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("transfer_front_modes") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("engine_power_hp") == VehicleSpec.Confidence.PRELIMINARY \
		and base.get_confidence("production_period") == VehicleSpec.Confidence.PRELIMINARY \
		and base.get_confidence("has_lpg") == VehicleSpec.Confidence.PRELIMINARY \
		and base.get_confidence("engine_torque_curve_rpm") == VehicleSpec.Confidence.PRELIMINARY \
		and base.get_confidence("engine_torque_curve_nm") == VehicleSpec.Confidence.PRELIMINARY \
		and base.get_confidence("wheelbase_mm") == VehicleSpec.Confidence.UNKNOWN \
		and base.get_confidence("gearbox_reverse_ratio") == VehicleSpec.Confidence.UNKNOWN \
		and base.get_confidence("wheel_size") == VehicleSpec.Confidence.UNKNOWN \
		and base.get_confidence("generator_model") == VehicleSpec.Confidence.UNKNOWN \
		and base.get_confidence("drivetrain_efficiency") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("clutch_max_torque_nm") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("engine_inertia_kg_m2") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("brake_front_bias") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("fuel_tank_capacity_l") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("battery_capacity_ah") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION \
		and base.get_confidence("recommended_tire_pressure_kpa") == VehicleSpec.Confidence.UNKNOWN \
		and _near(base.curb_weight_kg, 1500.0) and base.wheelbase_mm == 0.0 and _near(base.fuel_tank_capacity_l, 42.0) \
		and base.wheel_size == "" and _near(base.battery_capacity_ah, 60.0) and base.generator_model == "" \
		and _near(base.drivetrain_efficiency, 0.85) and _near(base.clutch_max_torque_nm, 200.0) \
		and _near(base.engine_inertia_kg_m2, 0.2) and _near(base.brake_front_bias, 0.5) \
		and base.gross_weight_kg == 0.0 and base.recommended_tire_pressure_kpa == 0.0 \
		and not base.is_known("wheelbase_mm") and base.is_known("engine_model") and base.is_known("curb_weight_kg") \
		and factory_count == 0
	print("[SPEC] confidence: assumption(engine_model)=%s preliminary(power)=%s unknown(wheelbase)=%s factory_confirmed_count=%d" % [str(base.get_confidence("engine_model") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION), str(base.get_confidence("engine_power_hp") == VehicleSpec.Confidence.PRELIMINARY), str(base.get_confidence("wheelbase_mm") == VehicleSpec.Confidence.UNKNOWN), factory_count])
	ok = ok and p6

	# 7. validate(): базовая конфигурация валидна и без предупреждений
	var v_base := base.validate()
	var p7: bool = v_base["errors"].is_empty() and v_base["warnings"].is_empty() and base.is_valid()
	print("[SPEC] validate base: errors=%d warnings=%d valid=%s" % [v_base["errors"].size(), v_base["warnings"].size(), str(base.is_valid())])
	if not v_base["errors"].is_empty():
		print("[SPEC]   base errors: ", v_base["errors"])
	if not v_base["warnings"].is_empty():
		print("[SPEC]   base warnings: ", v_base["warnings"])
	ok = ok and p7

	# 8. validate(): неизвестные значения не являются ошибкой
	var empty := VehicleSpec.new()
	var v_empty := empty.validate()
	var p8: bool = v_empty["errors"].is_empty() and v_empty["warnings"].is_empty() and empty.is_valid()
	# частично заполненная спецификация: известные поля корректны, остальные UNKNOWN
	var partial := VehicleSpec.new()
	partial.engine_model = "Тест"
	partial.set_confidence("engine_model", VehicleSpec.Confidence.PRELIMINARY)
	partial.gearbox_forward_gears = 2
	partial.gearbox_gear_ratios = PackedFloat32Array([3.0, 1.0])
	partial.set_confidence("gearbox_forward_gears", VehicleSpec.Confidence.PRELIMINARY)
	partial.set_confidence("gearbox_gear_ratios", VehicleSpec.Confidence.PRELIMINARY)
	var v_partial := partial.validate()
	var p8b: bool = v_partial["errors"].is_empty() and v_partial["warnings"].is_empty() and partial.is_valid()
	print("[SPEC] validate unknown: empty errors=%d warnings=%d | partial errors=%d warnings=%d" % [v_empty["errors"].size(), v_empty["warnings"].size(), v_partial["errors"].size(), v_partial["warnings"].size()])
	ok = ok and p8 and p8b

	# 9. validate(): неверное количество, нулевые и отрицательные передаточные числа
	var bad_count := VehicleSpec.new()
	bad_count.gearbox_forward_gears = 4
	bad_count.gearbox_gear_ratios = PackedFloat32Array([3.78, 2.60, 1.55])
	var v_count := bad_count.validate()
	var p9: bool = not v_count["errors"].is_empty() and _has_error(v_count, "не совпадает") and not bad_count.is_valid()
	var zero_count := VehicleSpec.new()
	zero_count.gearbox_forward_gears = 0
	zero_count.gearbox_gear_ratios = PackedFloat32Array([3.78, 2.60])
	var v_zero_count := zero_count.validate()
	var p9b: bool = _has_error(v_zero_count, "число передач вперёд не задано") and not zero_count.is_valid()
	var bad_ratios := VehicleSpec.new()
	bad_ratios.gearbox_forward_gears = 4
	bad_ratios.gearbox_gear_ratios = PackedFloat32Array([3.78, 0.0, -1.5, 1.0])
	var v_ratios := bad_ratios.validate()
	var p9c: bool = _has_error(v_ratios, "КПП №2") and _has_error(v_ratios, "КПП №3") and v_ratios["errors"].size() >= 2 and not bad_ratios.is_valid()
	var neg_gears := VehicleSpec.new()
	neg_gears.gearbox_forward_gears = -2
	var v_neg_gears := neg_gears.validate()
	var p9d: bool = _has_error(v_neg_gears, "gearbox_forward_gears") and not neg_gears.is_valid()
	print("[SPEC] validate gearbox: bad_count=%d(%s) zero_count=%d(%s) zero/neg_ratios=%d neg_gears=%d" % [v_count["errors"].size(), str(p9), v_zero_count["errors"].size(), str(p9b), v_ratios["errors"].size(), v_neg_gears["errors"].size()])
	ok = ok and p9 and p9b and p9c and p9d

	# 10. validate(): известные поля с недопустимыми значениями; отрицательные — всегда ошибка
	var known_zero := VehicleSpec.new()
	known_zero.engine_power_hp = 0.0
	known_zero.set_confidence("engine_power_hp", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_known_zero := known_zero.validate()
	var p10: bool = _has_error(v_known_zero, "engine_power_hp") and _has_error(v_known_zero, "не заполнено") and not known_zero.is_valid()
	var known_text := VehicleSpec.new()
	known_text.engine_model = ""
	known_text.set_confidence("engine_model", VehicleSpec.Confidence.PRELIMINARY)
	var v_known_text := known_text.validate()
	var p10b: bool = _has_error(v_known_text, "engine_model") and not known_text.is_valid()
	var known_int := VehicleSpec.new()
	known_int.brake_circuits = 0
	known_int.set_confidence("brake_circuits", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_known_int := known_int.validate()
	var p10c: bool = _has_error(v_known_int, "brake_circuits") and not known_int.is_valid()
	var unknown_neg := VehicleSpec.new()
	unknown_neg.curb_weight_kg = -100.0
	var v_unknown_neg := unknown_neg.validate()
	var p10d: bool = _has_error(v_unknown_neg, "curb_weight_kg") and not unknown_neg.is_valid()
	var unknown_zero := VehicleSpec.new()
	unknown_zero.curb_weight_kg = 0.0
	var v_unknown_zero := unknown_zero.validate()
	var p10e: bool = v_unknown_zero["errors"].is_empty() and unknown_zero.is_valid()
	print("[SPEC] validate known values: known_zero=%d known_text=%d known_int=%d unknown_neg=%d unknown_zero_errors=%d" % [v_known_zero["errors"].size(), v_known_text["errors"].size(), v_known_int["errors"].size(), v_unknown_neg["errors"].size(), v_unknown_zero["errors"].size()])
	ok = ok and p10 and p10b and p10c and p10d and p10e

	# 11. validate(): раздаточная коробка и режимы привода
	var no_tc := VehicleSpec.new()
	no_tc.has_transfer_case = false
	no_tc.transfer_ratios = PackedFloat32Array([1.0, 1.94])
	no_tc.has_selectable_front_axle = true
	no_tc.drive_modes = PackedStringArray(["2H", "4H"])
	no_tc.has_center_differential = true
	var v_no_tc := no_tc.validate()
	var p11: bool = _has_error(v_no_tc, "передаточные числа раздатки") and _has_error(v_no_tc, "подключаемый передний мост") \
		and _has_error(v_no_tc, "режимы привода") and _has_error(v_no_tc, "межосевой дифференциал") and not no_tc.is_valid()
	var bad_tc := VehicleSpec.new()
	bad_tc.has_transfer_case = true
	bad_tc.transfer_ratios = PackedFloat32Array([1.0, -1.94])
	bad_tc.drive_modes = PackedStringArray(["2H", "4H", "4H", ""])
	bad_tc.has_selectable_front_axle = true
	var v_bad_tc := bad_tc.validate()
	var p11b: bool = _has_error(v_bad_tc, "раздаточной коробки №2") and _has_error(v_bad_tc, "«4H» указан повторно") \
		and _has_error(v_bad_tc, "Режим привода №4 пуст") and not bad_tc.is_valid()
	var one_mode := VehicleSpec.new()
	one_mode.has_transfer_case = true
	one_mode.transfer_ratios = PackedFloat32Array([1.0, 1.94])
	one_mode.has_selectable_front_axle = true
	one_mode.drive_modes = PackedStringArray(["4H"])
	one_mode.set_confidence("transfer_ratios", VehicleSpec.Confidence.PRELIMINARY)
	one_mode.set_confidence("drive_modes", VehicleSpec.Confidence.PRELIMINARY)
	var v_one_mode := one_mode.validate()
	var p11c: bool = v_one_mode["errors"].is_empty() and _has_warning(v_one_mode, "только один режим привода")
	var tc_unknown := VehicleSpec.new()
	tc_unknown.has_transfer_case = true
	tc_unknown.set_confidence("has_transfer_case", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_tc_unknown := tc_unknown.validate()
	var p11d: bool = v_tc_unknown["errors"].is_empty() and _has_warning(v_tc_unknown, "передаточные числа не заданы") and _has_warning(v_tc_unknown, "режимы привода не заданы")
	print("[SPEC] validate transfer: no_tc_errors=%d bad_tc_errors=%d one_mode(warnings=%d errors=%d) tc_unknown(warnings=%d errors=%d)" % [v_no_tc["errors"].size(), v_bad_tc["errors"].size(), v_one_mode["warnings"].size(), v_one_mode["errors"].size(), v_tc_unknown["warnings"].size(), v_tc_unknown["errors"].size()])
	ok = ok and p11 and p11b and p11c and p11d

	# 12. validate(): противоречия и предупреждения
	var contradictions := VehicleSpec.new()
	contradictions.engine_cylinders = 4
	contradictions.engine_bore_mm = 92.0
	contradictions.engine_stroke_mm = 92.0
	contradictions.engine_displacement_cm3 = 3000.0
	contradictions.engine_torque_rpm_min = 3000.0
	contradictions.engine_torque_rpm_max = 2500.0
	contradictions.curb_weight_kg = 1800.0
	contradictions.gross_weight_kg = 1500.0
	contradictions.has_lpg = true
	contradictions.has_second_fuel_type = false
	var v_contra := contradictions.validate()
	var p12: bool = _has_error(v_contra, "Рабочий объём") and _has_error(v_contra, "минимум") \
		and _has_error(v_contra, "Полная масса") and _has_error(v_contra, "ГБО") and not contradictions.is_valid()
	var warns := VehicleSpec.new()
	warns.engine_model = "Тест"
	warns.curb_weight_kg = 1750.0          # заполнено, но достоверность UNKNOWN
	warns.front_final_drive_ratio = 4.625
	warns.rear_final_drive_ratio = 4.11
	warns.set_confidence("front_final_drive_ratio", VehicleSpec.Confidence.PRELIMINARY)
	warns.set_confidence("rear_final_drive_ratio", VehicleSpec.Confidence.PRELIMINARY)
	warns.set_confidence("nonexistent_field", VehicleSpec.Confidence.PRELIMINARY)
	warns.confidence["engine_model"] = 99
	var v_warns := warns.validate()
	var p12b: bool = v_warns["errors"].is_empty() and _has_warning(v_warns, "достоверность UNKNOWN") \
		and _has_warning(v_warns, "главных передач") and _has_warning(v_warns, "неизвестное свойство") \
		and _has_warning(v_warns, "недопустимый уровень достоверности") and warns.is_valid()
	print("[SPEC] validate contradictions=%d warnings=%d (%s)" % [v_contra["errors"].size(), v_warns["warnings"].size(), str(p12 and p12b)])
	ok = ok and p12 and p12b

	# 12b. validate(): новые технические поля (обороты, кривая момента, КПД, карта раздатки)
	var bad_engine := VehicleSpec.new()
	bad_engine.engine_idle_rpm = 4500.0
	bad_engine.engine_redline_rpm = 4200.0
	bad_engine.engine_power_rpm = 5000.0
	bad_engine.set_confidence("engine_idle_rpm", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	bad_engine.set_confidence("engine_redline_rpm", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	bad_engine.set_confidence("engine_power_rpm", VehicleSpec.Confidence.PRELIMINARY)
	var v_bad_engine := bad_engine.validate()
	var p12c: bool = _has_error(v_bad_engine, "Обороты холостого хода") \
		and _has_error(v_bad_engine, "выше максимальных оборотов")
	var bad_curve := VehicleSpec.new()
	bad_curve.engine_torque_curve_rpm = PackedFloat32Array([2200.0, 2000.0, 4000.0])
	bad_curve.engine_torque_curve_nm = PackedFloat32Array([159.8, -5.0])
	var v_bad_curve := bad_curve.validate()
	var p12d: bool = _has_error(v_bad_curve, "не совпадает") \
		and _has_error(v_bad_curve, "строго возрастать") \
		and _has_error(v_bad_curve, "не может быть отрицательным") \
		and _has_warning(v_bad_curve, "Кривая момента заполнена")
	var bad_curve_values := VehicleSpec.new()
	bad_curve_values.engine_torque_nm = 170.0
	bad_curve_values.engine_power_hp = 76.0
	bad_curve_values.engine_power_rpm = 4000.0
	bad_curve_values.engine_torque_curve_rpm = PackedFloat32Array([2000.0, 3000.0, 4000.0])
	bad_curve_values.engine_torque_curve_nm = PackedFloat32Array([130.0, 130.0, 150.0])
	for prop in ["engine_torque_nm", "engine_power_hp", "engine_power_rpm", "engine_torque_curve_rpm", "engine_torque_curve_nm"]:
		bad_curve_values.set_confidence(prop, VehicleSpec.Confidence.PRELIMINARY)
	var v_bad_curve_values := bad_curve_values.validate()
	var p12e: bool = _has_error(v_bad_curve_values, "Максимум кривой момента") \
		and _has_error(v_bad_curve_values, "engine_power_hp/engine_power_rpm")
	var bad_eff := VehicleSpec.new()
	bad_eff.drivetrain_efficiency = 1.2
	bad_eff.set_confidence("drivetrain_efficiency", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_bad_eff := bad_eff.validate()
	var p12f: bool = _has_error(v_bad_eff, "КПД трансмиссии")
	var bad_bias := VehicleSpec.new()
	bad_bias.brake_front_bias = 1.2
	bad_bias.set_confidence("brake_front_bias", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_bad_bias := bad_bias.validate()
	var p12f2: bool = _has_error(v_bad_bias, "Распределение тормозов") and not bad_bias.is_valid()
	var bad_map := VehicleSpec.new()
	bad_map.has_transfer_case = true
	bad_map.drive_modes = PackedStringArray(["2H", "4H", "4L"])
	bad_map.transfer_ratios = PackedFloat32Array([1.0, 1.94])
	bad_map.transfer_mode_ratios = {"2H": 1.0, "4H": 0.0, "X": 2.0}
	bad_map.transfer_front_modes = PackedStringArray(["4H", "4H", "X"])
	for prop in ["has_transfer_case", "drive_modes", "transfer_ratios", "transfer_mode_ratios", "transfer_front_modes"]:
		bad_map.set_confidence(prop, VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_bad_map := bad_map.validate()
	var p12g: bool = _has_error(v_bad_map, "должно быть положительным") \
		and _has_error(v_bad_map, "отсутствует в drive_modes") \
		and _has_error(v_bad_map, "не задано число для режима «4L»") \
		and _has_error(v_bad_map, "режим «4H» указан повторно")
	var all_front := VehicleSpec.new()
	all_front.has_transfer_case = true
	all_front.has_selectable_front_axle = true
	all_front.drive_modes = PackedStringArray(["2H", "4H"])
	all_front.transfer_front_modes = PackedStringArray(["2H", "4H"])
	for prop in ["has_transfer_case", "has_selectable_front_axle", "drive_modes", "transfer_front_modes"]:
		all_front.set_confidence(prop, VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_all_front := all_front.validate()
	var p12h: bool = _has_error(v_all_front, "все режимы привода указаны с передним мостом")
	var valid_map := VehicleSpec.new()
	valid_map.has_transfer_case = true
	valid_map.has_selectable_front_axle = true
	valid_map.drive_modes = PackedStringArray(["2H", "4H", "4L"])
	valid_map.transfer_ratios = PackedFloat32Array([1.0, 1.94])
	valid_map.transfer_mode_ratios = {"2H": 1.0, "4H": 1.0, "4L": 1.94}
	valid_map.transfer_front_modes = PackedStringArray(["4H", "4L"])
	for prop in ["has_transfer_case", "has_selectable_front_axle", "drive_modes", "transfer_ratios", "transfer_mode_ratios", "transfer_front_modes"]:
		valid_map.set_confidence(prop, VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_valid_map := valid_map.validate()
	var p12i: bool = v_valid_map["errors"].is_empty() and v_valid_map["warnings"].is_empty()
	print("[SPEC] validate engine/transmission: bad_engine=%d bad_curve=%d bad_curve_values=%d bad_eff=%d bad_map=%d all_front=%d valid_map(errors=%d warnings=%d)" % [v_bad_engine["errors"].size(), v_bad_curve["errors"].size(), v_bad_curve_values["errors"].size(), v_bad_eff["errors"].size(), v_bad_map["errors"].size(), v_all_front["errors"].size(), v_valid_map["errors"].size(), v_valid_map["warnings"].size()])
	ok = ok and p12c and p12d and p12e and p12f and p12f2 and p12g and p12h and p12i

	# 13. validate(): разные конфигурации автомобилей
	var other := VehicleSpec.new()
	other.resource_name = "Условный переднеприводный фургон"
	other.vehicle_model = "Тест-2"
	other.engine_model = "Тестовый ДВС"
	other.engine_displacement_cm3 = 1600.0
	other.engine_cylinders = 4
	other.engine_bore_mm = 79.0
	other.engine_stroke_mm = 81.5
	other.engine_power_hp = 90.0
	other.engine_power_rpm = 5600.0
	other.engine_torque_nm = 130.0
	other.engine_torque_rpm_min = 3000.0
	other.engine_torque_rpm_max = 3800.0
	other.gearbox_forward_gears = 5
	other.gearbox_gear_ratios = PackedFloat32Array([3.5, 2.1, 1.4, 1.0, 0.8])
	other.gearbox_reverse_ratio = 3.2
	other.has_transfer_case = false
	other.has_selectable_front_axle = false
	other.has_center_differential = false
	other.front_final_drive_ratio = 4.2
	other.rear_final_drive_ratio = 4.2
	other.curb_weight_kg = 1400.0
	other.gross_weight_kg = 2100.0
	other.nominal_voltage_v = 12.0
	for prop in ["vehicle_model", "engine_model", "engine_displacement_cm3", "engine_cylinders",
			"engine_bore_mm", "engine_stroke_mm", "engine_power_hp", "engine_power_rpm",
			"engine_torque_nm", "engine_torque_rpm_min", "engine_torque_rpm_max",
			"gearbox_forward_gears", "gearbox_gear_ratios", "gearbox_reverse_ratio",
			"front_final_drive_ratio", "rear_final_drive_ratio", "curb_weight_kg",
			"gross_weight_kg", "nominal_voltage_v"]:
		other.set_confidence(prop, VehicleSpec.Confidence.PRELIMINARY)
	var v_other := other.validate()
	var p13: bool = v_other["errors"].is_empty() and v_other["warnings"].is_empty() and other.is_valid()
	var awd := VehicleSpec.new()
	awd.engine_model = "Тестовый ДВС"
	awd.set_confidence("engine_model", VehicleSpec.Confidence.FACTORY_CONFIRMED)
	awd.gearbox_forward_gears = 4
	awd.gearbox_gear_ratios = PackedFloat32Array([3.78, 2.60, 1.55, 1.0])
	awd.gearbox_reverse_ratio = 4.12
	awd.has_transfer_case = true
	awd.transfer_ratios = PackedFloat32Array([1.0, 1.94])
	awd.has_selectable_front_axle = true
	awd.drive_modes = PackedStringArray(["2H", "4H", "4L"])
	awd.has_center_differential = false
	awd.has_second_fuel_type = true
	awd.has_lpg = true
	for prop in ["engine_model", "gearbox_forward_gears", "gearbox_gear_ratios", "gearbox_reverse_ratio",
			"transfer_ratios", "drive_modes", "has_second_fuel_type", "has_lpg"]:
		awd.set_confidence(prop, VehicleSpec.Confidence.FACTORY_CONFIRMED)
	awd.set_confidence("has_transfer_case", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	awd.set_confidence("has_selectable_front_axle", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	awd.set_confidence("has_center_differential", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	var v_awd := awd.validate()
	var p13b: bool = v_awd["errors"].is_empty() and v_awd["warnings"].is_empty() and awd.is_valid()
	print("[SPEC] validate configs: other(errors=%d warnings=%d) awd(errors=%d warnings=%d)" % [v_other["errors"].size(), v_other["warnings"].size(), v_awd["errors"].size(), v_awd["warnings"].size()])
	if not v_other["errors"].is_empty():
		print("[SPEC]   other errors: ", v_other["errors"])
	if not v_awd["errors"].is_empty():
		print("[SPEC]   awd errors: ", v_awd["errors"])
	ok = ok and p13 and p13b

	print("[SPEC] RESULT ok=", ok)
	quit(0 if ok else 1)
