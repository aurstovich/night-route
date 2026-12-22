extends SceneTree
## Проверка каркаса VehicleState (запуск: godot --headless --path . -s res://tools/tests/vehicle_state_test.gd):
##  1) создание VehicleState;
##  2) корректная ссылка на VehicleSpec (тот же объект, не копия);
##  3) независимость двух экземпляров состояния;
##  4) reset_new_vehicle();
##  5) семантика reset_trip() (пробег и устойчивые данные не сбрасываются);
##  6) сериализация и восстановление через to_dict()/from_dict();
##  7) отсутствие обязательных полей;
##  8) неверные типы и значения;
##  9) отказ при неизвестной версии формата;
## 10) отсутствие частичного изменения состояния при ошибке восстановления;
## 11) отсутствие побочных эффектов для существующих подсистем (VanPowertrain и VanLubrication).
## Связка VehicleState с Van (get_state(), ссылка на VehicleSpec, Van.odometer,
## prepare_cold_start/reset_trip) проверяется планом --plan=statetest.

const SPEC_PATH := "res://src/vehicle/specs/uaz_3741_base.tres"


func _initialize() -> void:
	_run.call_deferred()


func _rejects(state: VehicleState, data: Variant) -> bool:
	var before := state.odometer_m
	return not state.from_dict(data) and state.odometer_m == before


func _run() -> void:
	var ok := true
	var base_res := load(SPEC_PATH)
	var base := base_res as VehicleSpec
	if base == null:
		print("[STATE] FAIL: не удалось загрузить ", SPEC_PATH)
		quit(1)
		return

	# 1. Создание
	var s := VehicleState.new(base)
	var p1: bool = s != null and s is RefCounted and VehicleState.FORMAT_VERSION == 1 \
		and s.odometer_m == 0.0 and s.spec == base
	print("[STATE] create: version=%d odometer=%.2f spec=%s" % [VehicleState.FORMAT_VERSION, s.odometer_m, s.spec.resource_path if s.spec != null else "<null>"])
	ok = ok and p1

	# 2. Ссылка на VehicleSpec (не копия)
	var custom_spec := VehicleSpec.new()
	custom_spec.vehicle_model = "Проверка ссылки"
	custom_spec.engine_power_hp = 90.0
	var s_ref := VehicleState.new(custom_spec)
	custom_spec.engine_power_hp = 123.0
	var p2: bool = s_ref.spec == custom_spec and s_ref.spec.get_instance_id() == custom_spec.get_instance_id() \
		and s_ref.spec.vehicle_model == "Проверка ссылки" and s_ref.spec.engine_power_hp == 123.0
	print("[STATE] spec_ref: same=%s model='%s' power=%.1f" % [str(s_ref.spec == custom_spec), s_ref.spec.vehicle_model, s_ref.spec.engine_power_hp])
	ok = ok and p2

	# 3. Независимость двух экземпляров
	var a := VehicleState.new(base)
	var b := VehicleState.new(base)
	a.odometer_m = 111.5
	var b_before := b.odometer_m
	b.from_dict({"version": 1, "odometer_m": 222.5})
	var p3: bool = a != b and a.get_instance_id() != b.get_instance_id() \
		and a.odometer_m == 111.5 and b_before == 0.0 and b.odometer_m == 222.5
	print("[STATE] independent: a=%.2f b=%.2f distinct=%s" % [a.odometer_m, b.odometer_m, str(a != b)])
	ok = ok and p3

	# 4. reset_new_vehicle()
	var fresh := VehicleState.new(base)
	fresh.odometer_m = 987.6
	fresh.reset_new_vehicle()
	var p4: bool = fresh.odometer_m == 0.0 and fresh.spec == base
	print("[STATE] reset_new_vehicle: odometer=%.2f spec_same=%s" % [fresh.odometer_m, str(fresh.spec == base)])
	ok = ok and p4

	# 5. reset_trip(): пробег не сбрасывается, устойчивые данные не трогаются
	var trip := VehicleState.new(base)
	trip.odometer_m = 4321.25
	trip.reset_trip()
	var trip_once := trip.odometer_m
	trip.reset_trip()
	var p5: bool = trip_once == 4321.25 and trip.odometer_m == 4321.25 and trip.spec == base
	print("[STATE] reset_trip: odometer=%.2f (kept=%s)" % [trip.odometer_m, str(p5)])
	ok = ok and p5

	# 6. Сериализация и восстановление
	var src := VehicleState.new(base)
	src.odometer_m = 12345.75
	var dict := src.to_dict()
	var dict_ok: bool = dict.size() == 2 and dict.has("version") and dict.has("odometer_m") \
		and dict["version"] == VehicleState.FORMAT_VERSION and dict["odometer_m"] == 12345.75
	var dst := VehicleState.new(base)
	var loaded: bool = dst.from_dict(dict)
	dict["odometer_m"] = 1.0
	var dst2 := dst.to_dict()
	var p6: bool = dict_ok and loaded and dst.odometer_m == 12345.75 and dst.spec == base \
		and dst2["version"] == VehicleState.FORMAT_VERSION and dst2["odometer_m"] == 12345.75 \
		and src.odometer_m == 12345.75
	var dst_int := VehicleState.new(base)
	var int_ok: bool = dst_int.from_dict({"version": 1, "odometer_m": 7}) and dst_int.odometer_m == 7.0
	p6 = p6 and int_ok
	print("[STATE] serialize: keys=%d roundtrip=%.2f int_ok=%s" % [dict.size(), dst.odometer_m, str(int_ok)])
	ok = ok and p6

	# 7. Отсутствующие обязательные поля
	var missing := VehicleState.new(base)
	missing.odometer_m = 55.0
	var m1: bool = _rejects(missing, {})
	var m2: bool = _rejects(missing, {"version": 1})
	var m3: bool = _rejects(missing, {"odometer_m": 10.0})
	var p7: bool = m1 and m2 and m3 and missing.odometer_m == 55.0
	print("[STATE] missing_fields: empty=%s no_odo=%s no_version=%s unchanged=%.2f" % [str(m1), str(m2), str(m3), missing.odometer_m])
	ok = ok and p7

	# 8. Неверные типы и значения
	var bad_state := VehicleState.new(base)
	bad_state.odometer_m = 44.0
	var bad_inputs: Array = [
		null, [], "not a dict", 42,
		{"version": "1", "odometer_m": 10.0},
		{"version": 1.0, "odometer_m": 10.0},
		{"version": true, "odometer_m": 10.0},
		{"version": null, "odometer_m": 10.0},
		{"version": 1, "odometer_m": "10.0"},
		{"version": 1, "odometer_m": true},
		{"version": 1, "odometer_m": null},
		{"version": 1, "odometer_m": -0.1},
		{"version": 1, "odometer_m": NAN},
		{"version": 1, "odometer_m": INF},
		{"version": 1, "odometer_m": -INF},
		{"version": 1, "odometer_m": [10.0]},
		{"version": 1, "odometer_m": 10.0, "extra": 1},
		{"version": 1, "odometer_m": 10.0, 5: 1},
	]
	var bad_ok := true
	for bad in bad_inputs:
		if not _rejects(bad_state, bad):
			bad_ok = false
	var p8: bool = bad_ok and bad_state.odometer_m == 44.0
	print("[STATE] bad_types_values: cases=%d all_rejected=%s unchanged=%.2f" % [bad_inputs.size(), str(bad_ok), bad_state.odometer_m])
	ok = ok and p8

	# 9. Неизвестная версия формата
	var ver_state := VehicleState.new(base)
	ver_state.odometer_m = 33.0
	var ver_ok := true
	for v in [0, 2, 999, -1]:
		if not _rejects(ver_state, {"version": v, "odometer_m": 10.0}):
			ver_ok = false
	var p9: bool = ver_ok and ver_state.odometer_m == 33.0
	print("[STATE] unknown_version: all_rejected=%s unchanged=%.2f" % [str(ver_ok), ver_state.odometer_m])
	ok = ok and p9

	# 10. Отсутствие частичного изменения при ошибке
	var atomic := VehicleState.new(base)
	atomic.odometer_m = 77.25
	var invalid_cases: Array = [
		{"version": 2, "odometer_m": 999.0},
		{"version": 1, "odometer_m": -5.0},
		{"version": 1, "odometer_m": 500.0, "unknown": true},
		{"version": 1},
		{"odometer_m": 500.0},
	]
	var atomic_ok := true
	for invalid in invalid_cases:
		if not _rejects(atomic, invalid):
			atomic_ok = false
	var after_fail := atomic.odometer_m
	var recover_ok: bool = atomic.from_dict({"version": 1, "odometer_m": 88.5}) and atomic.odometer_m == 88.5
	var p10: bool = atomic_ok and after_fail == 77.25 and recover_ok
	print("[STATE] atomic: after_fail=%.2f all_unchanged=%s recover=%.2f" % [after_fail, str(atomic_ok), atomic.odometer_m])
	ok = ok and p10

	# 11. Отсутствие побочных эффектов для существующих подсистем (VanPowertrain, VanLubrication)
	var pt := VanPowertrain.new()
	pt.debug_set_running()
	var lub := VanLubrication.new()
	lub.debug_set_running()
	lub.oil_level_l = 3.25
	lub.set_leak_rate(0.004)
	lub.condition = 0.42
	lub.oil_temp_c = 67.5
	lub.oil_pressure_bar = 2.25
	lub.update(1.0 / 60.0, 1500.0, true, true)
	var pt_before: Array = [
		pt.engine_on, pt.starting, pt.start_timer, pt.gear, pt.clutch_pressed,
		pt.clutch_engaged, pt.rpm, pt.coolant_temp, pt.forward_speed, pt.speed_kmh,
		pt.throttle_input, pt.brake_input, pt.steer_input, pt.handbrake_on,
		pt.drive_force, pt.brake_force, pt.steering_target, pt.steering_rate,
	]
	var lub_before: Array = [
		lub.oil_level_l, lub.oil_temp_c, lub.oil_pressure_bar, lub.leak_rate_l_per_s,
		lub.condition, lub.low_pressure_lamp, lub.state, lub.nominal_volume_l,
	]
	var st2 := VehicleState.new(base)
	st2.odometer_m = 50.0
	st2.reset_trip()
	st2.reset_new_vehicle()
	var load_ok: bool = st2.from_dict({"version": 1, "odometer_m": 12.0})
	var bad_rejected: bool = not st2.from_dict({"version": 99, "odometer_m": 1.0})
	var pt_after: Array = [
		pt.engine_on, pt.starting, pt.start_timer, pt.gear, pt.clutch_pressed,
		pt.clutch_engaged, pt.rpm, pt.coolant_temp, pt.forward_speed, pt.speed_kmh,
		pt.throttle_input, pt.brake_input, pt.steer_input, pt.handbrake_on,
		pt.drive_force, pt.brake_force, pt.steering_target, pt.steering_rate,
	]
	var lub_after: Array = [
		lub.oil_level_l, lub.oil_temp_c, lub.oil_pressure_bar, lub.leak_rate_l_per_s,
		lub.condition, lub.low_pressure_lamp, lub.state, lub.nominal_volume_l,
	]
	var untouched := pt_before == pt_after and lub_before == lub_after
	var p11: bool = untouched and load_ok and bad_rejected and st2.odometer_m == 12.0 \
		and st2.spec == base
	print("[STATE] subsystems_untouched: pt=%s lub=%s state_odo=%.2f" % [str(pt_before == pt_after), str(lub_before == lub_after), st2.odometer_m])
	ok = ok and p11

	print("[STATE] RESULT ok=", ok)
	quit(0 if ok else 1)
