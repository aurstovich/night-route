extends SceneTree
## Подбор подвески/устойчивости: разгон 3 с, затем руль 0.30 рад 2.5 с; смотрим крен и скорость.
## Запуск: godot --headless --fixed-fps 60 --path . -s res://tools/tests/roll_probe.gd

const BASE := {"force": 1300.0, "steer": 0.30, "fric": 4.0}
const CONFIGS := [
	{"name": "A st30 d.6/.9 com.42", "stiff": 30.0, "dc": 0.6, "dr": 0.9, "com": 0.42, "travel": 0.25},
	{"name": "B st50 d.8/1.0 com.42", "stiff": 50.0, "dc": 0.8, "dr": 1.0, "com": 0.42, "travel": 0.25},
	{"name": "C st70 d.8/1.0 com.38", "stiff": 70.0, "dc": 0.8, "dr": 1.0, "com": 0.38, "travel": 0.25},
	{"name": "D st70 d1.5/1.8 com.38", "stiff": 70.0, "dc": 1.5, "dr": 1.8, "com": 0.38, "travel": 0.25},
	{"name": "E st50 d.6/.9 com.32", "stiff": 50.0, "dc": 0.6, "dr": 0.9, "com": 0.32, "travel": 0.25},
	{"name": "F st100 d1.0/1.2 com.38", "stiff": 100.0, "dc": 1.0, "dr": 1.2, "com": 0.38, "travel": 0.25},
	{"name": "G st70 tr.15 d1.0/1.2 com.35", "stiff": 70.0, "dc": 1.0, "dr": 1.2, "com": 0.35, "travel": 0.15},
]

var bodies: Array[VehicleBody3D] = []
var frame := 0
var phase := 0
var phase_start := 0
var stats: Array[Dictionary] = []


func _initialize() -> void:
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2500, 2, 2500)
	cs.shape = shape
	cs.position = Vector3(0, -1, -700)
	ground.add_child(cs)
	root.add_child(ground)
	for i in CONFIGS.size():
		var c: Dictionary = CONFIGS[i]
		var body := VehicleBody3D.new()
		body.mass = 1500.0
		body.position = Vector3(-500.0 + i * 150.0, 0.8, 0.0)
		body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		body.center_of_mass = Vector3(0, float(c["com"]), 0.03)
		body.set("linear_damp", 0.02)
		body.set("angular_damp", 0.35)
		root.add_child(body)
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.60, 0.80, 4.20)
		col.shape = box
		col.position = Vector3(0.0, 1.24, 0.0)
		body.add_child(col)
		var wpos := [Vector3(-0.84, 0.55, -1.28), Vector3(0.84, 0.55, -1.28), Vector3(-0.84, 0.55, 1.32), Vector3(0.84, 0.55, 1.32)]
		for k in 4:
			var w := VehicleWheel3D.new()
			w.position = wpos[k]
			w.wheel_radius = 0.36
			w.wheel_rest_length = 0.30
			w.suspension_travel = float(c["travel"])
			w.suspension_stiffness = float(c["stiff"])
			w.suspension_max_force = 6000.0
			w.damping_compression = float(c["dc"])
			w.damping_relaxation = float(c["dr"])
			w.wheel_friction_slip = float(BASE["fric"])
			w.wheel_roll_influence = 0.08
			w.use_as_traction = true
			w.use_as_steering = k < 2
			body.add_child(w)
		bodies.append(body)
		stats.append({"max_roll": 0.0, "min_y": 9.0, "max_y": -9.0, "min_contacts": 4})


func _speed_kmh(b: VehicleBody3D) -> float:
	return b.linear_velocity.dot(-b.global_transform.basis.z) * 3.6


func _process(delta: float) -> bool:
	frame += 1
	if frame < 120:
		return false
	var t := (frame - 120) / 60.0
	if phase == 0:
		phase = 1
		phase_start = frame
		for b in bodies:
			b.engine_force = -float(BASE["force"])
			b.brake = 0.0
			b.steering = 0.0
	elif phase == 1 and frame - phase_start >= 180:
		for i in bodies.size():
			print("[%s] after 3s: v=%.1f y=%.3f" % [CONFIGS[i]["name"], _speed_kmh(bodies[i]), bodies[i].position.y])
		phase = 2
		phase_start = frame
		for i in bodies.size():
			bodies[i].steering = float(BASE["steer"])
			stats[i] = {"max_roll": 0.0, "min_y": 9.0, "max_y": -9.0, "min_contacts": 4}
	elif phase == 2:
		for i in bodies.size():
			var b := bodies[i]
			b.engine_force = -float(BASE["force"])
			b.steering = float(BASE["steer"])
			var roll := absf(b.rotation.z)
			var c := 0
			for w in b.get_children():
				if w is VehicleWheel3D and (w as VehicleWheel3D).is_in_contact():
					c += 1
			stats[i]["max_roll"] = maxf(float(stats[i]["max_roll"]), roll)
			stats[i]["min_y"] = minf(float(stats[i]["min_y"]), b.position.y)
			stats[i]["max_y"] = maxf(float(stats[i]["max_y"]), b.position.y)
			stats[i]["min_contacts"] = mini(int(stats[i]["min_contacts"]), c)
		if frame - phase_start >= 150:
			phase = 3
			for i in bodies.size():
				var b := bodies[i]
				print("[%s] turn 2.5s: v=%.1f km/h yaw=%.2f max_roll=%.2f rad y=[%.2f..%.2f] min_contacts=%d" % [CONFIGS[i]["name"], _speed_kmh(b), b.rotation.y, stats[i]["max_roll"], stats[i]["min_y"], stats[i]["max_y"], stats[i]["min_contacts"]])
			return true
	return false
