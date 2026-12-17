class_name StalledCarEvent
extends Node3D
## Событие на обочине: легковушка с аварийкой в кювете и незнакомец, машущий рукой.

var route: RouteData
var s_pos: float
var half_w: float = 4.2
var man_world_pos: Vector3

var _frame_root: Node3D
var _car: Node3D
var _hazards_bulbs: Node3D
var _hazard_light: OmniLight3D
var _hazard_on := true
var _hazard_t := 0.0
var _man_holder: Node3D
var _man_root: Node3D
var _arm_pivot: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _man_mode := "waving"  # waving / talking / idle / walking / gone
var _anim_t := 0.0
var _walk_from := Vector3.ZERO
var _walk_to := Vector3.ZERO
var _walk_dur := 2.6
var _walk_t := 0.0


func setup(route_data: RouteData, s: float) -> void:
	route = route_data
	s_pos = s
	_build()


func _build() -> void:
	half_w = RouteProfile.road_half_width(s_pos, route.total_length)
	var fr := route.sample_frame(s_pos)
	var origin: Vector3 = fr["pos"]
	_frame_root = Node3D.new()
	_frame_root.name = "StalledCarFrame"
	_frame_root.transform = Transform3D(route.ground_basis(s_pos), origin)
	add_child(_frame_root)

	# легковушка в снегу у левой кромки
	_car = Node3D.new()
	_car.position = Vector3(-(half_w - 0.9), -0.15, 0.4)
	_car.rotation = Vector3(0.02, deg_to_rad(54.0), deg_to_rad(11.0))
	_frame_root.add_child(_car)
	var data := Models.add_sedan(_car)
	var snow := Models.m("snowbank.png", {"color": Color(0.82, 0.86, 0.95)})
	MeshKit.box(_car, Vector3(1.5, 0.32, 1.2), Vector3(-0.75, 0.22, -1.2), snow, Vector3(0, 0.3, 0.1))
	MeshKit.box(_car, Vector3(1.6, 0.26, 1.0), Vector3(0.7, 0.18, 1.3), snow, Vector3(0, -0.2, -0.06))
	MeshKit.box(_car, Vector3(1.0, 0.5, 1.3), Vector3(-1.25, 0.35, 0.2), snow, Vector3(0.1, 0.2, 0.2))

	# аварийные огни
	_hazards_bulbs = Node3D.new()
	_car.add_child(_hazards_bulbs)
	var amber := MatLib.unlit_color(Color(1.0, 0.56, 0.12), 2.2)
	var pts: Array = data["hazard_points"]
	for p in pts:
		var pp: Vector3 = p
		MeshKit.box(_hazards_bulbs, Vector3(0.16, 0.10, 0.06), pp, amber)
		MeshKit.make_halo(_hazards_bulbs, pp + Vector3(0, 0, 0.08 if pp.z > 0.0 else -0.08), Color(1.0, 0.55, 0.15, 0.85), 1.3)
	_hazard_light = OmniLight3D.new()
	_hazard_light.position = Vector3(0.0, 1.05, 0.0)
	_hazard_light.light_color = Color(1.0, 0.56, 0.14)
	_hazard_light.light_energy = 3.2
	_hazard_light.omni_range = 14.0
	_hazard_light.omni_attenuation = 1.35
	_hazard_light.light_volumetric_fog_energy = 1.8
	_hazard_light.light_specular = 0.0
	_hazard_light.shadow_enabled = false
	_car.add_child(_hazard_light)

	# незнакомец
	_man_holder = Node3D.new()
	_man_holder.position = Vector3(-(half_w - 2.1), 0.02, 3.1)
	_frame_root.add_child(_man_holder)
	var man_data := Models.add_man(_man_holder)
	_man_root = man_data["root"]
	_arm_pivot = man_data["arm_pivot"]
	_leg_l = man_data["leg_l"]
	_leg_r = man_data["leg_r"]
	_man_root.rotation = Vector3(0, PI, 0)
	man_world_pos = _man_holder.global_transform.origin + Vector3.UP * 1.0


func start_dialog_anim() -> void:
	if _man_mode == "waving":
		_man_mode = "talking"


func start_walk_away() -> void:
	if _man_mode == "gone" or _man_mode == "walking":
		return
	_walk_from = _man_holder.global_position
	_walk_to = _frame_root.global_transform * Vector3(-(half_w - 2.2), 0.02, 0.75)
	_walk_t = 0.0
	_walk_dur = 2.6
	_man_mode = "walking"


func dismiss() -> void:
	if _man_mode == "waving":
		_man_mode = "idle"


func set_hazards(on: bool) -> void:
	_hazard_on = on
	if not on:
		_hazards_bulbs.visible = false
		_hazard_light.visible = false


func is_man_gone() -> bool:
	return _man_mode == "gone"


func _process(delta: float) -> void:
	_anim_t += delta
	_hazard_t += delta
	if _hazard_on:
		var on := fmod(_hazard_t, 0.9) < 0.45
		_hazards_bulbs.visible = on
		_hazard_light.visible = on
	match _man_mode:
		"waving":
			_arm_pivot.rotation.z = deg_to_rad(140.0) + sin(_anim_t * 5.2) * 0.3 + sin(_anim_t * 7.7) * 0.08
			_man_holder.rotation.z = sin(_anim_t * 2.1) * 0.022
		"talking":
			_arm_pivot.rotation.z = lerp_angle(_arm_pivot.rotation.z, 0.22, 1.0 - exp(-3.0 * delta))
			_man_holder.rotation.z = lerp_angle(_man_holder.rotation.z, 0.0, 1.0 - exp(-3.0 * delta))
		"idle":
			_arm_pivot.rotation.z = lerp_angle(_arm_pivot.rotation.z, 0.0, 1.0 - exp(-3.0 * delta))
			_man_holder.rotation.z = lerp_angle(_man_holder.rotation.z, 0.0, 1.0 - exp(-3.0 * delta))
		"walking":
			_walk_t += delta
			var k := clampf(_walk_t / _walk_dur, 0.0, 1.0)
			var k2 := k * k * (3.0 - 2.0 * k)
			var p := _walk_from.lerp(_walk_to, k2)
			p.y += absf(sin(_walk_t * 8.0)) * 0.045
			_man_holder.global_position = p
			_leg_l.rotation.x = sin(_walk_t * 8.0) * 0.55
			_leg_r.rotation.x = -sin(_walk_t * 8.0) * 0.55
			_arm_pivot.rotation.z = 0.18 + sin(_walk_t * 8.0) * 0.22
			if k >= 1.0:
				_man_mode = "gone"
				_man_holder.visible = false
		"gone":
			pass
