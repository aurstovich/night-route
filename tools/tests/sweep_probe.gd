extends SceneTree
## Перебор настроек тяги/сцепления на «сухом» VehicleBody3D с логикой помощи в поворотах.
## Запуск: godot --headless --fixed-fps 60 --path . -s res://tools/tests/sweep_probe.gd

const CONFIGS := [
	{"name": "AWD F=900  fric4", "force": 900.0, "trac": [1, 1, 1, 1], "fric": [4.0, 4.0, 4.0, 4.0], "assist": 1},
	{"name": "AWD F=1300 fric4", "force": 1300.0, "trac": [1, 1, 1, 1], "fric": [4.0, 4.0, 4.0, 4.0], "assist": 1},
	{"name": "AWD F=1700 fric4", "force": 1700.0, "trac": [1, 1, 1, 1], "fric": [4.0, 4.0, 4.0, 4.0], "assist": 1},
	{"name": "AWD F=1300 noassist", "force": 1300.0, "trac": [1, 1, 1, 1], "fric": [4.0, 4.0, 4.0, 4.0], "assist": 0},
	{"name": "AWD F=1300 fric6", "force": 1300.0, "trac": [1, 1, 1, 1], "fric": [6.0, 6.0, 6.0, 6.0], "assist": 1},
	{"name": "RWD F=1600 fric4.5", "force": 1600.0, "trac": [0, 0, 1, 1], "fric": [4.0, 4.0, 4.5, 4.5], "assist": 1},
]

var bodies: Array[VehicleBody3D] = []
var state := 0
var frame := 0
var cfg := 0
var results := []


func _initialize() -> void:
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000, 2, 2000)
	cs.shape = shape
	cs.position = Vector3(0, -1, -500)
	ground.add_child(cs)
	root.add_child(ground)
	for i in CONFIGS.size():
		var b := _make_body(CONFIGS[i], Vector3(-300.0 + i * 80.0, 0.6, 0.0))
		bodies.append(b)


func _make_body(c: Dictionary, pos: Vector3) -> VehicleBody3D:
	var body := VehicleBody3D.new()
	body.mass = 1500.0
	body.position = pos
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0, 0.50, 0.05)
	body.set("linear_damp", 0.02)
	body.set("angular_damp", 0.35)
	root.add_child(body)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.88, 1.35, 4.32)
	col.shape = box
	col.position = Vector3(0, 0.86, 0)
	body.add_child(col)
	var wpos := [Vector3(-0.84, 0.55, -1.28), Vector3(0.84, 0.55, -1.28), Vector3(-0.84, 0.55, 1.32), Vector3(0.84, 0.55, 1.32)]
	for i in 4:
		var w := VehicleWheel3D.new()
		w.position = wpos[i]
		w.wheel_radius = 0.36
		w.wheel_rest_length = 0.30
		w.suspension_travel = 0.25
		w.suspension_stiffness = 30.0
		w.suspension_max_force = 6000.0
		w.damping_compression = 0.6
		w.damping_relaxation = 0.9
		w.wheel_friction_slip = float(c["fric"][i])
		w.wheel_roll_influence = 0.08
		w.use_as_traction = bool(c["trac"][i])
		w.use_as_steering = i < 2
		body.add_child(w)
	return body


func _speed_kmh(b: VehicleBody3D) -> float:
	return b.linear_velocity.dot(-b.global_transform.basis.z) * 3.6


func _assist(b: VehicleBody3D, delta: float, state_ref: Dictionary) -> void:
	var vh := Vector3(b.linear_velocity.x, 0.0, b.linear_velocity.z)
	var hs := vh.length()
	if state_ref["phase"] != 2:
		state_ref["assist"] = hs
		return
	var fwd := -b.global_transform.basis.z
	var fh := Vector3(fwd.x, 0, fwd.z).normalized()
	if hs < 0.05:
		return
	var dir := vh / hs
	var nd := dir.lerp(fh, clampf(3.2 * delta, 0.0, 0.6)).normalized()
	var turning := absf(b.steering) > 0.035
	var target := hs
	if turning:
		target = minf(maxf(hs, float(state_ref["assist"])), hs + 4.5 * delta)
		state_ref["assist"] = maxf(float(state_ref["assist"]), target)
	else:
		state_ref["assist"] = hs
	var nvh := nd * target
	b.linear_velocity.x = nvh.x
	b.linear_velocity.z = nvh.z


var refs: Array[Dictionary] = []


func _process(delta: float) -> bool:
	frame += 1
	if refs.is_empty():
		for b in bodies:
			refs.append({"phase": 0, "assist": 0.0})
	if frame < 80:
		return false
	var t := (frame - 80) / 60.0
	if state == 0:
		# разгон 4 с
		for i in bodies.size():
			var b := bodies[i]
			var c: Dictionary = CONFIGS[i]
			b.engine_force = -float(c["force"])
			b.brake = 0.0
			b.steering = 0.0
			refs[i]["phase"] = 1
			if bool(c["assist"]):
				_assist(b, delta, refs[i])
		state = 1
	elif state == 1 and t >= 4.0:
		for i in bodies.size():
			var b := bodies[i]
			results.append("[%s] accel 4s: v=%.1f km/h (1s=%.1f, 2s=%.1f, 3s=%.1f)" % [CONFIGS[i]["name"], _speed_kmh(b), _v(i, 1.0), _v(i, 2.0), _v(i, 3.0)])
		state = 2
		# поворот
		_turn_start_frame = frame
		for i in bodies.size():
			refs[i]["phase"] = 2
			refs[i]["assist"] = Vector3(bodies[i].linear_velocity.x, 0, bodies[i].linear_velocity.z).length()
	elif state == 2:
		for i in bodies.size():
			var b := bodies[i]
			var c: Dictionary = CONFIGS[i]
			b.engine_force = -float(c["force"])
			b.steering = 0.24
			refs[i]["phase"] = 2
			if bool(c["assist"]):
				_assist(b, delta, refs[i])
		if frame - _turn_start_frame >= 90:
			for i in bodies.size():
				var b := bodies[i]
				results.append("[%s] turn 1.5s: v=%.1f km/h, yaw=%.2f rad, steer=%.2f" % [CONFIGS[i]["name"], _speed_kmh(b), wrapf(b.rotation.y - _yaw0[i], -PI, PI), b.steering])
			state = 3
			_brake_start_frame = frame
			for i in bodies.size():
				refs[i]["phase"] = 3
				bodies[i].brake = 400.0
				bodies[i].engine_force = 0.0
				bodies[i].steering = 0.0
	elif state == 3 and frame - _brake_start_frame >= 120:
		for i in bodies.size():
			results.append("[%s] brake 2s (400): v=%.1f km/h" % [CONFIGS[i]["name"], _speed_kmh(bodies[i])])
		for r in results:
			print(r)
		return true
	# snapshots for acceleration log
	if state == 1:
		for i in bodies.size():
			var tt := t
			for mark in [1.0, 2.0, 3.0]:
				if absf(tt - mark) < 0.009:
					_set_v(i, mark, _speed_kmh(bodies[i]))
			if absf(tt) < 0.009:
				_yaw0[i] = bodies[i].rotation.y
	return false


var _turn_start_frame := 0
var _brake_start_frame := 0
var _yaw0: Array[float] = [0, 0, 0, 0, 0, 0]
var _snaps: Dictionary = {}


func _set_v(i: int, mark: float, v: float) -> void:
	_snaps["%d_%.0f" % [i, mark]] = v


func _v(i: int, mark: float) -> float:
	return float(_snaps.get("%d_%.0f" % [i, mark], -1.0))
