extends SceneTree
## Минимальный зонд: сырые значения скорости и позиции.

var body: VehicleBody3D
var frames := 0


func _initialize() -> void:
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(600, 2, 2000)
	cs.shape = shape
	cs.position = Vector3(0, -1, -500)
	ground.add_child(cs)
	root.add_child(ground)
	body = VehicleBody3D.new()
	body.mass = 1500.0
	body.position = Vector3(0, 1.2, 0)
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0, 0.5, 0.0)
	root.add_child(body)
	var coll := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 1.2, 4.3)
	coll.shape = box
	coll.position = Vector3(0, 0.7, 0)
	body.add_child(coll)
	var wpos := [Vector3(-0.84, 0.55, -1.28), Vector3(0.84, 0.55, -1.28), Vector3(-0.84, 0.55, 1.32), Vector3(0.84, 0.55, 1.32)]
	for i in 4:
		var w := VehicleWheel3D.new()
		w.position = wpos[i]
		w.wheel_radius = 0.36
		w.wheel_rest_length = 0.30
		w.wheel_friction_slip = 4.0
		w.suspension_travel = 0.25
		w.suspension_stiffness = 30.0
		w.suspension_max_force = 6000.0
		w.damping_compression = 0.6
		w.damping_relaxation = 0.9
		w.use_as_traction = true
		w.use_as_steering = i < 2
		body.add_child(w)
	Engine.time_scale = 4.0


func _process(_delta: float) -> bool:
	frames += 1
	if frames > 180 and frames <= 420:
		body.engine_force = 650.0
		body.brake = 0.0
	if frames in [180, 200, 240, 300, 360, 420]:
		print("f=%d pos=(%.2f,%.2f,%.2f) vel=(%.2f,%.2f,%.2f) rot=%s basis.z=%s ef=%.1f" % [frames, body.position.x, body.position.y, body.position.z, body.linear_velocity.x, body.linear_velocity.y, body.linear_velocity.z, str(body.rotation), str(body.global_basis.z), body.engine_force])
	if frames == 421:
		return true
	return false
