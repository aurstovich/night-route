extends Node3D
## Физический зонд торможения: проверяет на реальном VehicleBody3D/VehicleWheel3D,
## что рабочий тормоз, ручник, стояночный тормоз и торможение двигателем работают
## в нейтрали, с выжатым сцеплением, на передаче и в режимах 2H/4H/4L.
## Запуск: godot --headless --fixed-fps 60 --path . res://tools/tests/brake_probe.tscn

const DT := 1.0 / 60.0
const STOP_SPEED_MPS := 0.3
const SETTLE_Y := 0.03385
const SERVICE_PER_WHEEL := 55.0
const HANDBRAKE_REAR := 130.0
const BASE_BRAKE_OFF := 24.0

var van: Van
var _checks := 0
var _fails := 0
var _watch_frames := 0
var _finished := false


func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_watch_frames += 1
	if _watch_frames > 4800:
		_finished = true
		print("[BRAKE] FAIL timeout")
		get_tree().quit(2)


func _ready() -> void:
	_ensure_actions()
	_build_world()
	_run()


func _ensure_actions() -> void:
	for a in ["accel", "brake", "handbrake", "clutch", "interact", "steer_left", "steer_right"]:
		if not InputMap.has_action(a):
			InputMap.add_action(a)


func _build_world() -> void:
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	ground.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(600, 2, 4000)
	cs.shape = shape
	ground.add_child(cs)
	ground.position = Vector3(0, -1.0, -1500)
	add_child(ground)
	van = Van.new()
	van.position = Vector3(0, 0.35, 0)
	add_child(van)


func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _release_all() -> void:
	for a in ["accel", "brake", "steer_left", "steer_right", "handbrake", "clutch", "interact"]:
		Input.action_release(a)


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("[BRAKE] ok   %-24s %s" % [label, detail])
	else:
		_fails += 1
		print("[BRAKE] FAIL %-24s %s" % [label, detail])


func _near(a: float, b: float, tol: float = 0.05) -> bool:
	return absf(a - b) <= tol


func _fmt(arr: Array) -> String:
	var parts := PackedStringArray()
	for v in arr:
		parts.append("%.2f" % float(v))
	return "[" + ", ".join(parts) + "]"


func _max_abs_ef() -> float:
	var m := 0.0
	for w in van._wheels:
		m = maxf(m, absf(w.engine_force))
	return m


func _wheel_brakes() -> Array:
	var arr: Array = []
	for w in van._wheels:
		arr.append(w.brake)
	return arr


func _wheel_ef() -> Array:
	var arr: Array = []
	for w in van._wheels:
		arr.append(w.engine_force)
	return arr


func _setup(v_kmh: float, gear: int, mode: String, clutch_pressed: bool, reverse_motion: bool = false) -> String:
	## Ставит фургон на ровный пол, прогревает, включает передачу/режим и задаёт скорость.
	## Передача включается до разгона (на нулевой скорости), сцепление затем отпускается.
	_release_all()
	van.parking_brake = false
	van.controls_enabled = true
	van.teleport(Transform3D(Basis.IDENTITY, Vector3(0, SETTLE_Y, 0)))
	await _physics(2)
	van.prepare_cold_start()
	van.debug_set_running()
	van.controls_enabled = true
	van.get_powertrain().set_transfer_mode(mode)
	var msg := ""
	if gear != 0:
		Input.action_press("clutch", 1.0)
		await _physics(6)
		msg = van.shift_to(gear)
		await _physics(2)
	elif clutch_pressed:
		Input.action_press("clutch", 1.0)
		await _physics(6)
	var dir_z := 1.0 if reverse_motion else -1.0
	van.linear_velocity = van.global_transform.basis.z * (dir_z * v_kmh / 3.6)
	van.angular_velocity = Vector3.ZERO
	if gear != 0 and not clutch_pressed:
		Input.action_release("clutch")
		for i in 60:
			await get_tree().physics_frame
			if van.clutch_engaged >= 0.995:
				break
	await _physics(1)
	return msg


func _setup_hold_gear1(mode: String) -> String:
	## Стоящий фургон на 1-й передаче с выжатым сцеплением (для проверки удержания тормозом).
	_release_all()
	van.parking_brake = false
	van.controls_enabled = true
	van.teleport(Transform3D(Basis.IDENTITY, Vector3(0, SETTLE_Y, 0)))
	await _physics(2)
	van.prepare_cold_start()
	van.debug_set_running()
	van.controls_enabled = true
	van.get_powertrain().set_transfer_mode(mode)
	Input.action_press("clutch", 1.0)
	await _physics(6)
	var msg := van.shift_to(1)
	await _physics(2)
	return msg


func _brake_until_stopped(act: String, max_time: float = 6.0) -> Dictionary:
	## act: "brake" — рабочий тормоз, "handbrake" — ручник, "parking" — стояночный,
	## "" — без внешнего тормоза (например, заглушенный двигатель).
	if act == "parking":
		van.parking_brake = true
	elif act != "":
		Input.action_press(act, 1.0)
	var pt: VanPowertrain = van.get_powertrain()
	var v0 := van.linear_velocity.length()
	var t := 0.0
	var dist := 0.0
	var prev := van.global_position
	var stopped := false
	var first_brakes: Array = []
	var first_ef: Array = []
	var first_drive := 0.0
	var first_engine_on := true
	var max_ef_seen := 0.0
	var frames := int(round(max_time / DT))
	for i in frames:
		await get_tree().physics_frame
		t += DT
		dist += van.global_position.distance_to(prev)
		prev = van.global_position
		if i == 1:
			first_brakes = _wheel_brakes()
			first_ef = _wheel_ef()
			first_drive = pt.drive_force
			first_engine_on = van.engine_on
		if i >= 1:
			max_ef_seen = maxf(max_ef_seen, _max_abs_ef())
		if van.linear_velocity.length() < STOP_SPEED_MPS:
			stopped = true
			break
	if act == "parking":
		van.parking_brake = false
	elif act != "":
		Input.action_release(act)
	return {
		"t": t, "dist": dist, "v0": v0, "stopped": stopped,
		"v_end": van.linear_velocity.length() * 3.6,
		"first_brakes": first_brakes, "first_ef": first_ef,
		"first_drive": first_drive, "first_engine_on": first_engine_on,
		"max_ef": max_ef_seen, "engine_on_end": van.engine_on,
	}


func _run() -> void:
	await _physics(300)
	if van._wheels.size() < 4:
		_check("setup", false, "wheels=%d" % van._wheels.size())
		_finish()
		return
	var pt: VanPowertrain = van.get_powertrain()
	print("[BRAKE] settled y=%.5f" % van.global_position.y)

	# --- 1. Рабочий тормоз: нейтраль ---
	await _setup(30.0, 0, "4H", false)
	var r: Dictionary = await _brake_until_stopped("brake")
	var fb: Array = r["first_brakes"]
	_check("service_neutral",
		r["stopped"] and r["t"] < 1.6 and r["max_ef"] < 0.001 \
			and _near(fb[0], SERVICE_PER_WHEEL) and _near(fb[1], SERVICE_PER_WHEEL) \
			and _near(fb[2], SERVICE_PER_WHEEL) and _near(fb[3], SERVICE_PER_WHEEL),
		"t=%.2f dist=%.2f v0=%.1f v_end=%.2f brakes=%s max_ef=%.4f" % [r["t"], r["dist"], r["v0"] * 3.6, r["v_end"], _fmt(fb), r["max_ef"]])

	# --- 2. Рабочий тормоз: сцепление выжато, 3-я передача 4H ---
	await _setup(30.0, 3, "4H", true)
	r = await _brake_until_stopped("brake")
	fb = r["first_brakes"]
	_check("service_clutch_4H_g3",
		r["stopped"] and r["t"] < 1.6 and r["max_ef"] < 0.001 \
			and _near(fb[0], SERVICE_PER_WHEEL) and _near(fb[1], SERVICE_PER_WHEEL) \
			and _near(fb[2], SERVICE_PER_WHEEL) and _near(fb[3], SERVICE_PER_WHEEL),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), r["max_ef"]])

	# --- 3. Рабочий тормоз: 3-я передача 4H, сцепление отпущено (+ торможение двигателем) ---
	await _setup(30.0, 3, "4H", false)
	r = await _brake_until_stopped("brake")
	fb = r["first_brakes"]
	var extra := -float(r["first_drive"]) * DT * 0.25
	var exp4h := SERVICE_PER_WHEEL + extra
	_check("service_gear_4H_g3",
		r["stopped"] and r["t"] < 2.2 and r["max_ef"] < 0.001 \
			and extra > 0.3 \
			and _near(fb[0], exp4h, 0.1) and _near(fb[1], exp4h, 0.1) \
			and _near(fb[2], exp4h, 0.1) and _near(fb[3], exp4h, 0.1),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s expected=%.2f (drive=%.1f extra=%.2f) max_ef=%.4f engine_on_end=%s" % [r["t"], r["dist"], r["v_end"], _fmt(fb), exp4h, r["first_drive"], extra, r["max_ef"], str(r["engine_on_end"])])

	# --- 4. Рабочий тормоз: 3-я передача 2H, сцепление отпущено ---
	await _setup(30.0, 3, "2H", false)
	r = await _brake_until_stopped("brake")
	fb = r["first_brakes"]
	var rear_extra := -float(r["first_drive"]) * DT * 0.5
	var exp2h_rear := SERVICE_PER_WHEEL + rear_extra
	_check("service_gear_2H_g3",
		r["stopped"] and r["t"] < 2.2 and r["max_ef"] < 0.001 \
			and rear_extra > 0.5 \
			and _near(fb[0], SERVICE_PER_WHEEL, 0.1) and _near(fb[1], SERVICE_PER_WHEEL, 0.1) \
			and _near(fb[2], exp2h_rear, 0.1) and _near(fb[3], exp2h_rear, 0.1),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s expected_front=%.2f expected_rear=%.2f (drive=%.1f) max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), SERVICE_PER_WHEEL, exp2h_rear, r["first_drive"], r["max_ef"]])

	# --- 5. Рабочий тормоз: 3-я передача 4L, сцепление отпущено ---
	await _setup(30.0, 3, "4L", false)
	r = await _brake_until_stopped("brake")
	fb = r["first_brakes"]
	var extra4l := -float(r["first_drive"]) * DT * 0.25
	var exp4l := SERVICE_PER_WHEEL + extra4l
	_check("service_gear_4L_g3",
		r["stopped"] and r["t"] < 2.2 and r["max_ef"] < 0.001 \
			and extra4l > 0.5 \
			and _near(fb[0], exp4l, 0.1) and _near(fb[1], exp4l, 0.1) \
			and _near(fb[2], exp4l, 0.1) and _near(fb[3], exp4l, 0.1),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s expected=%.2f (drive=%.1f extra=%.2f) max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), exp4l, r["first_drive"], extra4l, r["max_ef"]])

	# --- 6. Ручник: 3-я передача 4H, сцепление отпущено ---
	await _setup(30.0, 3, "4H", false)
	r = await _brake_until_stopped("handbrake")
	fb = r["first_brakes"]
	var hb_extra := -float(r["first_drive"]) * DT * 0.25
	var hb_front := hb_extra
	var hb_rear := HANDBRAKE_REAR + hb_extra
	_check("handbrake_gear_4H_g3",
		r["stopped"] and r["t"] < 2.2 and r["max_ef"] < 0.001 \
			and hb_extra > 0.3 and hb_front < 5.0 \
			and _near(fb[0], hb_front, 0.1) and _near(fb[1], hb_front, 0.1) \
			and _near(fb[2], hb_rear, 0.1) and _near(fb[3], hb_rear, 0.1),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s expected_front=%.2f expected_rear=%.2f (drive=%.1f) max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), hb_front, hb_rear, r["first_drive"], r["max_ef"]])

	# --- 7. Ручник: нейтраль (только задние колёса) ---
	await _setup(30.0, 0, "4H", false)
	r = await _brake_until_stopped("handbrake")
	fb = r["first_brakes"]
	_check("handbrake_neutral",
		r["stopped"] and r["t"] < 1.6 and r["max_ef"] < 0.001 \
			and _near(fb[0], 0.0, 0.001) and _near(fb[1], 0.0, 0.001) \
			and _near(fb[2], HANDBRAKE_REAR, 0.001) and _near(fb[3], HANDBRAKE_REAR, 0.001),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), r["max_ef"]])

	# --- 8. Стояночный тормоз (parking_brake): 3-я передача 4H ---
	await _setup(30.0, 3, "4H", false)
	r = await _brake_until_stopped("parking")
	fb = r["first_brakes"]
	var pk_extra := -float(r["first_drive"]) * DT * 0.25
	var pk_front := pk_extra
	var pk_rear := HANDBRAKE_REAR + pk_extra
	_check("parking_gear_4H_g3",
		r["stopped"] and r["t"] < 2.2 and r["max_ef"] < 0.001 \
			and pk_extra > 0.3 and pk_front < 5.0 \
			and _near(fb[0], pk_front, 0.1) and _near(fb[1], pk_front, 0.1) \
			and _near(fb[2], pk_rear, 0.1) and _near(fb[3], pk_rear, 0.1),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s expected_front=%.2f expected_rear=%.2f (drive=%.1f) max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), pk_front, pk_rear, r["first_drive"], r["max_ef"]])

	# --- 9. Заглушенный двигатель: стояночный тормоз и базовое сопротивление ---
	await _setup(15.0, 0, "4H", false)
	van.stop_engine()
	await _physics(2)
	r = await _brake_until_stopped("parking")
	fb = r["first_brakes"]
	_check("engine_off_parking",
		r["stopped"] and r["t"] < 2.0 and r["max_ef"] < 0.001 \
			and _near(fb[0], 0.0, 0.001) and _near(fb[1], 0.0, 0.001) \
			and _near(fb[2], HANDBRAKE_REAR, 0.001) and _near(fb[3], HANDBRAKE_REAR, 0.001),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), r["max_ef"]])

	await _setup(15.0, 0, "4H", false)
	van.stop_engine()
	await _physics(2)
	r = await _brake_until_stopped("")
	fb = r["first_brakes"]
	_check("engine_off_base",
		r["stopped"] and r["t"] < 2.0 and r["max_ef"] < 0.001 \
			and _near(fb[0], BASE_BRAKE_OFF, 0.001) and _near(fb[1], BASE_BRAKE_OFF, 0.001) \
			and _near(fb[2], BASE_BRAKE_OFF, 0.001) and _near(fb[3], BASE_BRAKE_OFF, 0.001),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), r["max_ef"]])

	# --- 10. Торможение двигателем без нажатия тормоза (4H/2H/4L) ---
	for cfg in [["4H", [true, true, true, true]], ["2H", [false, false, true, true]], ["4L", [true, true, true, true]]]:
		var mode: String = cfg[0]
		var driven: Array = cfg[1]
		await _setup(30.0, 3, mode, false)
		await _physics(1)
		var drive0: float = pt.drive_force
		var ef0: Array = _wheel_ef()
		var v0: float = van.linear_velocity.length()
		await _physics(90)
		var v1: float = van.linear_velocity.length()
		var ef_ok := true
		for i in 4:
			if driven[i]:
				ef_ok = ef_ok and ef0[i] > 1.0
			else:
				ef_ok = ef_ok and absf(ef0[i]) < 0.001
		_check("engine_brake_%s" % mode,
			drive0 < -100.0 and ef_ok and (v0 - v1) > 1.0 and van.engine_on,
			"drive=%.1f ef=%s dv=%.2f m/s (%.1f->%.1f km/h) engine_on=%s" % [drive0, _fmt(ef0), v0 - v1, v0 * 3.6, v1 * 3.6, str(van.engine_on)])

	# --- 10b. Задний ход: торможение двигателем без тормоза и с рабочим тормозом ---
	await _setup(12.0, -1, "4H", false, true)
	await _physics(1)
	var rev_drive: float = pt.drive_force
	var rev_ef: Array = _wheel_ef()
	var rev_v0: float = van.linear_velocity.length()
	await _physics(60)
	var rev_v1: float = van.linear_velocity.length()
	_check("engine_brake_reverse",
		rev_drive > 100.0 and rev_ef[0] < -1.0 and rev_ef[2] < -1.0 and (rev_v0 - rev_v1) > 0.5 and van.engine_on,
		"drive=%.1f ef=%s dv=%.2f m/s (%.1f->%.1f km/h) engine_on=%s" % [rev_drive, _fmt(rev_ef), rev_v0 - rev_v1, rev_v0 * 3.6, rev_v1 * 3.6, str(van.engine_on)])

	await _setup(12.0, -1, "4H", false, true)
	r = await _brake_until_stopped("brake")
	fb = r["first_brakes"]
	var rev_extra := absf(float(r["first_drive"])) * DT * 0.25
	var rev_exp := SERVICE_PER_WHEEL + rev_extra
	_check("service_reverse_4H",
		r["stopped"] and r["t"] < 1.5 and r["max_ef"] < 0.001 \
			and float(r["first_drive"]) > 100.0 and rev_extra > 0.3 \
			and _near(fb[0], rev_exp, 0.1) and _near(fb[1], rev_exp, 0.1) \
			and _near(fb[2], rev_exp, 0.1) and _near(fb[3], rev_exp, 0.1),
		"t=%.2f dist=%.2f v_end=%.2f brakes=%s expected=%.2f (drive=%.1f extra=%.2f) max_ef=%.4f" % [r["t"], r["dist"], r["v_end"], _fmt(fb), rev_exp, r["first_drive"], rev_extra, r["max_ef"]])

	# --- 11. Тяга работает без тормоза; тормоз пересиливает газ; удержание тормозом ---
	await _setup_hold_gear1("4H")
	Input.action_press("accel", 0.5)
	Input.action_release("clutch")
	await _physics(90)
	var v_acc := van.linear_velocity.length() * 3.6
	var ef_acc: Array = _wheel_ef()
	_check("traction_launch_4H",
		v_acc > 1.0 and van.engine_on and ef_acc[0] < -50.0 and ef_acc[2] < -50.0,
		"v=%.2f km/h rpm=%.0f ef=%s" % [v_acc, van.rpm, _fmt(ef_acc)])
	# Тормоз поверх газа на ходу: машина должна остановиться, тяга обнуляется
	Input.action_press("brake", 1.0)
	var t_stop := 0.0
	for i in 180:
		await get_tree().physics_frame
		t_stop += DT
		if van.linear_velocity.length() < STOP_SPEED_MPS:
			break
	var v_hold_moving := van.linear_velocity.length() * 3.6
	_check("brake_overrides_throttle",
		v_hold_moving < 1.1 and _max_abs_ef() < 0.001 and van.engine_on,
		"t=%.2f v_end=%.2f km/h max_ef=%.4f engine_on=%s rpm=%.0f" % [t_stop, v_hold_moving, _max_abs_ef(), str(van.engine_on), van.rpm])
	_release_all()

	await _setup_hold_gear1("4H")
	Input.action_press("brake", 1.0)
	await _physics(2)
	Input.action_press("accel", 0.3)
	Input.action_release("clutch")
	await _physics(120)
	var fb_hold: Array = _wheel_brakes()
	_check("hold_service_throttle",
		van.linear_velocity.length() < 0.1 and _max_abs_ef() < 0.001 and van.engine_on \
			and _near(fb_hold[0], SERVICE_PER_WHEEL, 0.05) and _near(fb_hold[2], SERVICE_PER_WHEEL, 0.05),
		"v=%.3f km/h max_ef=%.4f brakes=%s engine_on=%s rpm=%.0f" % [van.linear_velocity.length() * 3.6, _max_abs_ef(), _fmt(fb_hold), str(van.engine_on), van.rpm])
	_release_all()

	await _setup_hold_gear1("4H")
	Input.action_press("handbrake", 1.0)
	await _physics(2)
	Input.action_press("accel", 0.5)
	Input.action_release("clutch")
	await _physics(120)
	var fb_hb: Array = _wheel_brakes()
	_check("hold_handbrake_throttle",
		van.linear_velocity.length() < 0.1 and _max_abs_ef() < 0.001 and van.engine_on \
			and _near(fb_hb[0], 0.0, 0.001) and _near(fb_hb[2], HANDBRAKE_REAR, 0.001),
		"v=%.3f km/h max_ef=%.4f brakes=%s engine_on=%s rpm=%.0f" % [van.linear_velocity.length() * 3.6, _max_abs_ef(), _fmt(fb_hb), str(van.engine_on), van.rpm])
	_release_all()

	# --- 12. Нейтраль и выжатое сцепление: тяги нет, тормоз работает ---
	await _setup(30.0, 3, "4H", true)
	Input.action_press("accel", 0.5)
	await _physics(30)
	var clutch_ef: Array = _wheel_ef()
	_check("clutch_no_traction",
		absf(pt.drive_force) < 0.001 and _max_abs_ef() < 0.001,
		"drive=%.4f ef=%s rpm=%.0f" % [pt.drive_force, _fmt(clutch_ef), van.rpm])
	_release_all()

	await _setup(30.0, 0, "4H", false)
	Input.action_press("accel", 0.5)
	await _physics(30)
	var neutral_ef: Array = _wheel_ef()
	_check("neutral_no_traction",
		absf(pt.drive_force) < 0.001 and _max_abs_ef() < 0.001,
		"drive=%.4f ef=%s rpm=%.0f" % [pt.drive_force, _fmt(neutral_ef), van.rpm])
	_release_all()

	_finish()


func _finish() -> void:
	_finished = true
	_release_all()
	var ok := _fails == 0
	print("[BRAKE] checks=%d fails=%d" % [_checks, _fails])
	print("[BRAKE] RESULT ok=", ok)
	get_tree().quit(0 if ok else 1)
