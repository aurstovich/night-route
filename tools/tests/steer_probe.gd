extends Node3D
## Зонд управляемости: разгон до 30 км/ч, поворот на полную, возврат руля, торможение, задний ход.
## Запуск: godot --headless --fixed-fps 60 --path . res://tools/tests/steer_probe.tscn

var van: Van
var frames := 0
var phase := 0
var phase_frames := 0
var _start_yaw := 0.0
var _start_pos := Vector3.ZERO
var _brake_time := -1.0
var _brake_dist := 0.0


func _ready() -> void:
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(600, 2, 2000)
	cs.shape = shape
	cs.position = Vector3(0, -1, -500)
	ground.add_child(cs)
	add_child(ground)

	van = Van.new()
	van.position = Vector3(0, 0.35, 0)
	add_child(van)


func _kmh() -> float:
	return van.linear_velocity.length() * 3.6


func _release_all() -> void:
	for a in ["accel", "brake", "steer_left", "steer_right", "handbrake", "clutch"]:
		Input.action_release(a)


func _throttle(target_kmh: float) -> void:
	var kmh := van.linear_velocity.dot(-van.global_transform.basis.z) * 3.6
	var a := clampf((target_kmh - kmh) * 0.055, 0.0, 0.9)
	if a > 0.03:
		Input.action_press("accel", a)
	else:
		Input.action_release("accel")
	Input.action_release("brake")
	Input.action_release("handbrake")


func _physics_process(delta: float) -> void:
	frames += 1
	if frames == 90:
		van.debug_set_running()
		van.controls_enabled = true
		Input.action_press("clutch", 1.0)
		van.shift_to(1)
		Input.action_release("clutch")
		phase = 1
		phase_frames = 0
	if phase == 1:
		phase_frames += 1
		_throttle(30.0)
		if van.gear == 1 and _kmh() > 13.5:
			Input.action_press("clutch", 1.0)
			van.shift_to(2)
			Input.action_release("clutch")
		Input.action_release("steer_left")
		Input.action_release("steer_right")
		if phase_frames % 60 == 0:
			print("  [P1 %.1fs] v=%.1f km/h ef=%.0f thr=%.2f" % [phase_frames / 60.0, _kmh(), van.engine_force, van.throttle_input])
		if phase_frames >= 240:
			print("PHASE1 straight: v=%.1f km/h pos=%s" % [_kmh(), str(van.position)])
			phase = 2
			phase_frames = 0
			_start_yaw = van.rotation.y
			_start_pos = van.position
			Input.action_press("steer_left", 1.0)
	elif phase == 2:
		phase_frames += 1
		_throttle(30.0)
		if phase_frames % 30 == 0:
			print("PHASE2 turn (%.1fs): v=%.1f km/h yaw_delta=%.2f rad steer=%.2f pos=%s rot=%s contacts=%s ef=%.0f" % [phase_frames / 60.0, _kmh(), wrapf(van.rotation.y - _start_yaw, -PI, PI), van.steering, str(van.position.snapped(Vector3(0.1, 0.01, 0.1))), str(van.rotation.snapped(Vector3(0.01, 0.01, 0.01))), str(van._wheels.map(func(w): return w.is_in_contact())), van.engine_force])
		if phase_frames >= 180:
			print("PHASE2 end: v=%.1f km/h dx=%.1f dz=%.1f" % [_kmh(), van.position.x - _start_pos.x, van.position.z - _start_pos.z])
			phase = 3
			phase_frames = 0
			Input.action_release("steer_left")
	elif phase == 3:
		phase_frames += 1
		_throttle(30.0)
		if phase_frames >= 120:
			print("PHASE3 recovered: v=%.1f km/h" % _kmh())
			phase = 4
			phase_frames = 0
			_brake_time = -1.0
			_start_pos = van.position
			Input.action_release("accel")
			Input.action_press("clutch", 1.0)
			Input.action_press("brake", 1.0)
	elif phase == 4:
		phase_frames += 1
		var fwd_kmh := van.linear_velocity.dot(-van.global_transform.basis.z) * 3.6
		if phase_frames % 15 == 0:
			print("PHASE4 brake (%.2fs): v=%.1f km/h" % [phase_frames / 60.0, _kmh()])
		if phase_frames >= 20 and fwd_kmh < 0.6:
			if _brake_time < 0.0:
				_brake_time = phase_frames / 60.0
				_brake_dist = van.position.distance_to(_start_pos)
				print("PHASE4 stopped: time=%.2fs dist=%.2fm" % [_brake_time, _brake_dist])
				Input.action_release("brake")
				phase = 5
				phase_frames = 0
		elif phase_frames >= 180:
			print("PHASE4 did not stop in 3s, v=%.1f" % _kmh())
			phase = 5
			phase_frames = 0
	elif phase == 5:
		phase_frames += 1
		if phase_frames == 30:
			Input.action_press("clutch", 1.0)
			van.shift_to(-1)
			Input.action_press("accel", 0.6)
		if phase_frames == 36:
			Input.action_release("clutch")
		if phase_frames % 60 == 0 and phase_frames >= 60:
			var fwd_kmh2 := van.linear_velocity.dot(-van.global_transform.basis.z) * 3.6
			print("PHASE5 reverse (%.1fs): v_forward=%.1f km/h gear=%d" % [phase_frames / 60.0, fwd_kmh2, van.gear])
		if phase_frames >= 240:
			_release_all()
			get_tree().quit(0)
