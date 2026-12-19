class_name StalledCarEvent
extends Node3D
## Событие на обочине: легковушка с аварийкой в кювете и незнакомец в тулупе и ушанке.
## Человек собран из суставов (торс, голова, плечи/локти, бёдра/колени) и живёт
## процедурными анимациями: машет проезжающим, мёрзнет и переминается, говорит с
## жестами, идёт нормальным шагом с махом рук и сгибанием колен, радуется и садится
## в машину. Машину можно взять на буксир (трос за фаркопы): она вытягивается из
## снега на дорогу, а затем незнакомец уезжает на ней вслед за игроком.

const VAN_HOOK_LOCAL := Vector3(0.0, 0.33, 2.22)   # фаркоп «буханки» в её локальных координатах
const CAR_HOOK_LOCAL := Vector3(0.0, 0.38, 2.10)   # задний крюк легковушки (локально +Z — корма)
const MAX_TOW_GAP := 16.0                          # с какого расстояния можно зацепить трос
const ROPE_SEGMENTS := 10
const MAN_WAIT_INSET := 0.55   # ждёт у левой кромки, за кормой своей машины
const MAN_WAIT_SPOT_Z := 2.75

var route: RouteData
var s_pos: float
var half_w: float = 4.2
var man_world_pos: Vector3
var van_ref: Node3D = null
var tow_finished := false

var _frame_root: Node3D
var _car: Node3D
var _hazards_bulbs: Node3D
var _hazard_light: OmniLight3D
var _hazard_on := true
var _hazard_t := 0.0

# --- человек и суставы
var _man_holder: Node3D
var _man_root: Node3D
var _torso: Node3D
var _head: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _fore_l: Node3D
var _fore_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _shin_l: Node3D
var _shin_r: Node3D
var _arm_pivot: Node3D
## waving / idle / talking / cheering / waiting / celebrate / walking / entering / in_car
var _man_mode := "waving"
var _anim_t := 0.0
var _state_t := 0.0
var _man_yaw := PI

# --- ходьба
var _walk_from := Vector3.ZERO
var _walk_to := Vector3.ZERO
var _walk_dur := 1.0
var _walk_t := 0.0
var _walk_ph := 0.0
var _walk_step_hz := 1.7
var _walk_next := "waiting"
var _walk_speed := 1.05

# --- вход в машину
var _enter_from := Vector3.ZERO
var _enter_to := Vector3.ZERO

# --- трос и буксировка
var _rope_attached := false
var _rope_len := 4.0
var _rope_root: Node3D
var _rope_segs: Array[MeshInstance3D] = []
var _rope_hooks: Array[MeshInstance3D] = []
var _towed_by: Node3D = null
var _pull_dist := 0.0

# --- выезд легковушки
var _driving := false
var _drive_s := 0.0
var _drive_lat := 0.0
var _drive_v := 0.0
var _merge_t := 0.0
var _drive_from_xf := Transform3D.IDENTITY
var _drive_spot: SpotLight3D
var _drive_halos: Array[MeshInstance3D] = []
var _drive_lens_mat: ShaderMaterial
var _car_gone := false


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

	# --- легковушка в снегу у левой кромки
	_car = Node3D.new()
	_car.name = "StalledSedan"
	_car.position = Vector3(-(half_w - 0.9), -0.15, 0.4)
	_car.rotation = Vector3(0.02, deg_to_rad(54.0), deg_to_rad(11.0))
	_frame_root.add_child(_car)
	var sedan := Models.add_sedan(_car)
	# сугробы вокруг застрявшей машины остаются на месте, когда её вытягивают
	var snow_root := Node3D.new()
	snow_root.name = "SnowAroundCar"
	snow_root.position = _car.position
	snow_root.rotation = _car.rotation
	_frame_root.add_child(snow_root)
	var snow := Models.m("snowbank.png", {"color": Color(0.82, 0.86, 0.95)})
	MeshKit.box(snow_root, Vector3(1.5, 0.32, 1.2), Vector3(-0.75, 0.22, -1.2), snow, Vector3(0, 0.3, 0.1))
	MeshKit.box(snow_root, Vector3(1.6, 0.26, 1.0), Vector3(0.7, 0.18, 1.3), snow, Vector3(0, -0.2, -0.06))
	MeshKit.box(snow_root, Vector3(1.0, 0.5, 1.3), Vector3(-1.25, 0.35, 0.2), snow, Vector3(0.1, 0.2, 0.2))

	# --- аварийные огни
	_hazards_bulbs = Node3D.new()
	_car.add_child(_hazards_bulbs)
	var amber := MatLib.unlit_color(Color(1.0, 0.56, 0.12), 2.2)
	var pts: Array = sedan["hazard_points"]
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

	_build_drive_lights()

	# --- незнакомец (суставы для процедурных анимаций)
	_man_holder = Node3D.new()
	_man_holder.name = "ManHolder"
	_man_holder.position = Vector3(-(half_w - 2.1), 0.02, 3.1)
	_frame_root.add_child(_man_holder)
	var man_data := Models.add_man(_man_holder)
	_man_root = man_data["root"]
	_torso = man_data["torso"]
	_head = man_data["head"]
	_arm_l = man_data["arm_l"]
	_arm_r = man_data["arm_r"]
	_fore_l = man_data["forearm_l"]
	_fore_r = man_data["forearm_r"]
	_leg_l = man_data["leg_l"]
	_leg_r = man_data["leg_r"]
	_shin_l = man_data["shin_l"]
	_shin_r = man_data["shin_r"]
	_arm_pivot = man_data["arm_pivot"]
	_man_yaw = PI
	_man_holder.rotation = Vector3(0.0, _man_yaw, 0.0)
	man_world_pos = _man_holder.global_transform.origin + Vector3.UP * 1.0
	_set_man_mode("waving")
	_apply_pose_now(_pose_waving(0.0))

	# --- буксировочный трос (сегменты; виден только когда прицеплен)
	_rope_root = Node3D.new()
	_rope_root.name = "TowRope"
	_rope_root.visible = false
	add_child(_rope_root)
	var rope_mat := MatLib.lit_color(Color(0.82, 0.56, 0.12), {"emission": Color(0.30, 0.20, 0.05), "emission_energy": 0.35})
	for _i in ROPE_SEGMENTS:
		var seg := MeshKit.box(_rope_root, Vector3(0.05, 0.05, 1.0), Vector3.ZERO, rope_mat)
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rope_segs.append(seg)
	for _j in 2:
		var hook := MeshKit.box(_rope_root, Vector3(0.10, 0.10, 0.10), Vector3.ZERO, Models.c(Color(0.20, 0.21, 0.22)))
		hook.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rope_hooks.append(hook)


func _build_drive_lights() -> void:
	_drive_lens_mat = MatLib.unlit_color(Color(1.0, 0.86, 0.62), 0.05).duplicate() as ShaderMaterial
	for px in [-0.58, 0.58]:
		MeshKit.sphere(_car, 0.085, Vector3(px, 0.75, -2.075), _drive_lens_mat, 8, 5)
		var halo := MeshKit.make_halo(_car, Vector3(px, 0.75, -2.16), Color(1.0, 0.80, 0.50, 0.85), 1.15)
		halo.visible = false
		_drive_halos.append(halo)
	_drive_spot = SpotLight3D.new()
	_drive_spot.position = Vector3(0.0, 0.86, -2.05)
	_drive_spot.rotation = Vector3(deg_to_rad(-4.0), 0.0, 0.0)
	_drive_spot.light_color = Color(1.0, 0.84, 0.60)
	_drive_spot.light_energy = 8.0
	_drive_spot.spot_range = 22.0
	_drive_spot.spot_angle = 28.0
	_drive_spot.spot_attenuation = 0.95
	_drive_spot.spot_angle_attenuation = 1.1
	_drive_spot.light_volumetric_fog_energy = 1.3
	_drive_spot.light_specular = 0.0
	_drive_spot.shadow_enabled = false
	_drive_spot.visible = false
	_car.add_child(_drive_spot)


# ================================================================ ПУБЛИЧНОЕ API
func start_dialog_anim() -> void:
	if _man_mode in ["waving", "idle", "waiting"]:
		_set_man_mode("talking")


func start_walk_away() -> void:
	## После разговора незнакомец не исчезает, а идёт к своей машине и ждёт у дороги.
	if _man_mode in ["in_car", "gone", "celebrate", "walking", "entering", "cheering"]:
		return
	_start_walk_to(Vector3(-(half_w - MAN_WAIT_INSET), 0.02, MAN_WAIT_SPOT_Z), "waiting")


func dismiss() -> void:
	if _man_mode == "waving":
		_set_man_mode("idle")


func set_hazards(on: bool) -> void:
	_hazard_on = on
	if not on:
		_hazards_bulbs.visible = false
		_hazard_light.visible = false


func is_man_gone() -> bool:
	return _man_mode == "gone" or _man_mode == "in_car"


func is_rope_attached() -> bool:
	return _rope_attached


func van_hook_world(van: Node3D) -> Vector3:
	return van.global_transform * VAN_HOOK_LOCAL


func car_hook_world() -> Vector3:
	return _frame_root.global_transform * (_car.transform * CAR_HOOK_LOCAL)


func tow_hook_distance(van: Node3D) -> float:
	var d := van_hook_world(van) - car_hook_world()
	return Vector2(d.x, d.z).length()


func can_attach_tow(van: Node3D) -> bool:
	if _rope_attached or tow_finished or _driving or _car_gone or van == null:
		return false
	return tow_hook_distance(van) <= MAX_TOW_GAP


func attach_tow(van: Node3D) -> void:
	if not can_attach_tow(van):
		return
	_towed_by = van
	_rope_attached = true
	_pull_dist = 0.0
	_rope_len = clampf(tow_hook_distance(van) + 0.25, 2.6, MAX_TOW_GAP + 1.0)
	_rope_root.visible = true
	_update_rope()
	if _man_mode == "walking":
		_walk_next = "cheering"
	elif _man_mode in ["waiting", "idle", "waving"]:
		_set_man_mode("cheering")


func detach_tow() -> void:
	if not _rope_attached:
		return
	_rope_attached = false
	_towed_by = null
	_rope_root.visible = false
	if _walk_next == "cheering":
		_walk_next = "waiting"
	if _man_mode == "cheering":
		_set_man_mode("waiting")


# ================================================================ ЦИКЛ
func _process(delta: float) -> void:
	_anim_t += delta
	_state_t += delta
	_hazard_t += delta
	if _hazard_on:
		var on := fmod(_hazard_t, 0.9) < 0.45
		_hazards_bulbs.visible = on
		_hazard_light.visible = on
	_update_man(delta)
	if _rope_attached:
		_update_rope()


func _physics_process(delta: float) -> void:
	if _rope_attached and _towed_by != null and is_instance_valid(_towed_by):
		_update_tow(delta)
	elif _driving:
		_update_car_drive(delta)


# ================================================================ БУКСИРОВКА
static func _turn_toward(from: float, to: float, max_step: float) -> float:
	var diff := wrapf(to - from, -PI, PI)
	return from + clampf(diff, -max_step, max_step)


func _update_tow(delta: float) -> void:
	var a := _frame_root.to_local(_towed_by.global_transform * VAN_HOOK_LOCAL)
	var b := _car.transform * CAR_HOOK_LOCAL
	var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var dist := d.length()
	if dist <= _rope_len or dist < 0.001:
		return
	var n := d / dist
	var target_b := Vector3(a.x + n.x * _rope_len, 0.0, a.z + n.z * _rope_len)
	var shift := Vector3(target_b.x - b.x, 0.0, target_b.z - b.z)
	_pull_dist += shift.length()
	var pulled := clampf(_pull_dist / 2.2, 0.0, 1.0)
	# корма прицеплена к тягачу: нос разворачивается по направлению от тягача
	var target_yaw := atan2(-n.x, -n.z)
	var new_yaw := _turn_toward(_car.rotation.y, target_yaw, 2.6 * delta)
	var tx := lerpf(0.02, 0.0, pulled)
	var tz := lerpf(deg_to_rad(11.0), 0.0, pulled)
	var basis := Basis.from_euler(Vector3(tx, new_yaw, tz))
	var offset := basis * CAR_HOOK_LOCAL
	var new_y := lerpf(-0.15, -0.02, pulled)
	_car.position = Vector3(target_b.x - offset.x, new_y, target_b.z - offset.z)
	_car.rotation = Vector3(tx, new_yaw, tz)
	if _car.position.x > -(half_w - 4.0):
		_finish_tow()


func _finish_tow() -> void:
	if _rope_attached == false and tow_finished:
		return
	_rope_attached = false
	_towed_by = null
	_rope_root.visible = false
	tow_finished = true
	if _man_mode in ["entering", "in_car", "gone"]:
		return
	_set_man_mode("celebrate")


func _update_rope() -> void:
	if _rope_root == null or _towed_by == null or not is_instance_valid(_towed_by):
		return
	var a := _towed_by.global_transform * VAN_HOOK_LOCAL
	var b := _frame_root.global_transform * (_car.transform * CAR_HOOK_LOCAL)
	var dist := a.distance_to(b)
	var slack := maxf(0.0, _rope_len - dist)
	var sag := minf(sqrt(maxf(0.0, slack)) * 0.55, 1.25)
	var mid := (a + b) * 0.5 + Vector3(0.0, -2.0 * sag, 0.0)
	var ground_y: float = _frame_root.global_transform.origin.y + 0.12
	var cnt := _rope_segs.size()
	for i in cnt:
		var p0 := _rope_point(a, mid, b, float(i) / float(cnt))
		var p1 := _rope_point(a, mid, b, float(i + 1) / float(cnt))
		p0.y = maxf(p0.y, ground_y)
		p1.y = maxf(p1.y, ground_y)
		var dir_v := p1 - p0
		var seg_len := dir_v.length()
		if seg_len < 0.001:
			_rope_segs[i].visible = false
			continue
		_rope_segs[i].visible = true
		var basis := Basis.looking_at(dir_v / seg_len, Vector3.UP)
		var xf := Transform3D(basis, (p0 + p1) * 0.5).scaled_local(Vector3(1.0, 1.0, seg_len * 1.08))
		_rope_segs[i].global_transform = xf
	if _rope_hooks.size() == 2:
		_rope_hooks[0].global_position = a
		_rope_hooks[1].global_position = b


static func _rope_point(a: Vector3, c: Vector3, b: Vector3, u: float) -> Vector3:
	var v := 1.0 - u
	return a * (v * v) + c * (2.0 * v * u) + b * (u * u)


# ================================================================ ВЫЕЗД ЛЕГКОВУШКИ
func _start_car_drive() -> void:
	if _driving or _car_gone:
		return
	_driving = true
	_drive_v = 0.0
	_merge_t = 0.0
	_drive_from_xf = _car.global_transform
	_drive_s = route.nearest_s(_car.global_position, s_pos, 60.0)
	_drive_lat = route.lateral_offset(_car.global_position, _drive_s)
	_hazard_on = false
	_hazards_bulbs.visible = false
	_hazard_light.visible = false
	_set_drive_lights(true)


func _set_drive_lights(on: bool) -> void:
	if _drive_lens_mat != null:
		_drive_lens_mat.set_shader_parameter("energy", 3.4 if on else 0.05)
	if _drive_spot != null:
		_drive_spot.visible = on
	for h in _drive_halos:
		h.visible = on


func _road_transform(s: float, lat: float) -> Transform3D:
	var w: float = RouteProfile.road_half_width(s, route.total_length)
	var cl := clampf(lat, -(w - 1.25), w - 1.25)
	var crown := 0.05 * (1.0 - pow(clampf(cl / w, -1.0, 1.0), 2.0))
	var pos: Vector3 = route.sample_point_at(s, cl, crown + 0.005)
	var basis: Basis = route.ground_basis(s)
	return Transform3D(basis, pos)


func _update_car_drive(delta: float) -> void:
	var target_v := 8.5
	if van_ref != null and is_instance_valid(van_ref):
		var s_van := route.nearest_s(van_ref.global_position, _drive_s, 120.0)
		var gap := s_van - _drive_s
		if gap < 27.0:
			target_v = clampf(8.5 * (gap - 6.5) / 20.5, 0.0, 8.5)
		if gap < 6.5:
			target_v = 0.0
	_drive_v = move_toward(_drive_v, target_v, 3.2 * delta)
	if _drive_v > 0.01:
		_drive_s += _drive_v * delta
	_drive_lat = lerpf(_drive_lat, 1.6, 1.0 - exp(-0.55 * delta))
	var target_xf := _road_transform(_drive_s, _drive_lat)
	_merge_t += delta
	var mk := smoothstep(0.0, 1.6, _merge_t)
	if mk < 1.0:
		_car.global_transform = _drive_from_xf.interpolate_with(target_xf, mk)
	else:
		_car.global_transform = target_xf
	if _drive_s > RouteProfile.s_dest(route.total_length) + 26.0:
		_driving = false
		_car_gone = true
		_car.visible = false
		_set_drive_lights(false)


# ================================================================ АНИМАЦИЯ ЧЕЛОВЕКА
func _set_man_mode(m: String) -> void:
	if _man_mode == m:
		return
	_man_mode = m
	_state_t = 0.0


func _face_local_dir(dir_local: Vector3, delta: float, rate: float) -> void:
	dir_local.y = 0.0
	if dir_local.length() < 0.001:
		return
	var desired := atan2(-dir_local.x, -dir_local.z)
	_man_yaw = lerp_angle(_man_yaw, desired, 1.0 - exp(-rate * delta))
	_man_holder.rotation = Vector3(0.0, _man_yaw, 0.0)


func _face_van(delta: float, rate: float) -> void:
	if van_ref == null or not is_instance_valid(van_ref):
		return
	var d := _frame_root.to_local(van_ref.global_position) - _man_holder.position
	d.y = 0.0
	_face_local_dir(d, delta, rate)


func _start_walk_to(target_local: Vector3, next_mode: String, speed: float = 1.05) -> void:
	_walk_from = _man_holder.position
	_walk_from.y = 0.02
	_walk_to = target_local
	_walk_to.y = 0.02
	var dist := Vector2(_walk_to.x - _walk_from.x, _walk_to.z - _walk_from.z).length()
	_walk_speed = speed
	_walk_dur = clampf(dist / speed, 0.45, 4.5)
	_walk_t = 0.0
	_walk_ph = 0.0
	_walk_step_hz = clampf(speed / 0.62, 1.25, 2.3)
	_walk_next = next_mode
	_set_man_mode("walking")


func _start_walk_to_car_door() -> void:
	var door_local: Vector3 = _car.transform * Vector3(-1.05, 0.0, -0.2)
	door_local.y = 0.02
	_start_walk_to(door_local, "entering", 1.2)


func _update_man(delta: float) -> void:
	match _man_mode:
		"waving":
			_face_local_dir(Vector3(sin(_anim_t * 0.5) * 0.35, 0.0, 1.0), delta, 3.0)
			_apply_pose(_pose_waving(_anim_t), delta, 9.0)
		"talking":
			_face_van(delta, 5.0)
			_apply_pose(_pose_talking(_anim_t), delta, 11.0)
		"idle", "waiting":
			if _man_mode == "waiting" and van_ref != null and is_instance_valid(van_ref):
				_face_van(delta, 3.5)
			else:
				_face_local_dir(Vector3(1.0, 0.0, 0.30), delta, 2.5)
			_apply_pose(_pose_idle(_anim_t, false), delta, 8.0)
		"cheering":
			_face_van(delta, 5.0)
			_apply_pose(_pose_idle(_anim_t, true), delta, 10.0)
		"celebrate":
			_face_van(delta, 6.0)
			_apply_pose(_pose_celebrate(_state_t), delta, 15.0)
			if _state_t >= 1.75:
				_start_walk_to_car_door()
		"walking":
			_update_walking(delta)
		"entering":
			_update_entering(delta)
		"in_car":
			if not _driving and not _car_gone and _state_t >= 0.55:
				_start_car_drive()
		_:
			pass


func _update_walking(delta: float) -> void:
	_walk_t += delta
	var k := clampf(_walk_t / _walk_dur, 0.0, 1.0)
	var ks := smoothstep(0.0, 0.2, k) * (1.0 - smoothstep(0.8, 1.0, k))
	var pos := _walk_from.lerp(_walk_to, k)
	pos.y = 0.02
	_man_holder.position = pos
	var dir := _walk_to - _walk_from
	if dir.length() > 0.05:
		_face_local_dir(dir, delta, 10.0)
	_walk_ph += delta * PI * _walk_step_hz * (0.35 + 0.65 * ks)
	var amp := 0.45 + 0.55 * ks
	var sw := sin(_walk_ph)
	var cw := cos(_walk_ph)
	var pose := {
		"torso": Vector3(-0.07, amp * 0.10 * sw, 0.025 * sw),
		"head": Vector3(0.05, -amp * 0.06 * sw, 0.0),
		"arm_l": Vector3(-amp * 0.42 * sw + 0.06, 0.0, -0.10),
		"fore_l": Vector3(0.30 + amp * 0.18 * maxf(0.0, -sw), 0.0, 0.06),
		"arm_r": Vector3(amp * 0.42 * sw + 0.06, 0.0, 0.10),
		"fore_r": Vector3(0.30 + amp * 0.18 * maxf(0.0, sw), 0.0, -0.06),
		"leg_l": Vector3(amp * 0.52 * sw, 0.0, -0.04),
		"shin_l": Vector3(-amp * 0.95 * maxf(0.0, cw), 0.0, 0.0),
		"leg_r": Vector3(-amp * 0.52 * sw, 0.0, 0.04),
		"shin_r": Vector3(-amp * 0.95 * maxf(0.0, -cw), 0.0, 0.0),
		"bob": 0.03 * amp * absf(sw),
	}
	_apply_pose(pose, delta, 18.0)
	if k >= 1.0:
		var nxt := _walk_next
		if nxt == "entering":
			_enter_from = _man_holder.position
			_enter_to = _car.transform * Vector3(-0.72, 0.0, -0.22)
			_enter_to.y = 0.02
		_set_man_mode(nxt)


func _update_entering(delta: float) -> void:
	var k := clampf(_state_t / 0.85, 0.0, 1.0)
	var ks := k * k * (3.0 - 2.0 * k)
	_man_holder.position = _enter_from.lerp(_enter_to, ks)
	var dir := _enter_to - _enter_from
	if dir.length() > 0.05:
		_face_local_dir(dir, delta, 8.0)
	var bend := smoothstep(0.0, 0.55, k)
	var pose := {
		"torso": Vector3(-0.42 * bend, 0.0, 0.0),
		"head": Vector3(-0.10 * bend + 0.05, 0.0, 0.0),
		"arm_l": Vector3(0.70 * bend + 0.1, 0.15, 0.1),
		"fore_l": Vector3(0.45 * bend + 0.2, 0.1, 0.1),
		"arm_r": Vector3(0.70 * bend + 0.1, -0.15, -0.1),
		"fore_r": Vector3(0.45 * bend + 0.2, -0.1, -0.1),
		"leg_l": Vector3(0.55 * bend, 0.0, -0.04),
		"shin_l": Vector3(-0.95 * bend, 0.0, 0.0),
		"leg_r": Vector3(0.42 * bend, 0.0, 0.04),
		"shin_r": Vector3(-0.80 * bend, 0.0, 0.0),
		"bob": -0.14 * bend,
	}
	_apply_pose(pose, delta, 14.0)
	if _state_t >= 0.85:
		_man_holder.visible = false
		_set_man_mode("in_car")


# ---------------------------------------------------------------- позы
func _apply_pose(pose: Dictionary, delta: float, rate: float) -> void:
	var k := 1.0 - exp(-rate * delta)
	_torso.rotation = _torso.rotation.lerp(pose["torso"], k)
	_head.rotation = _head.rotation.lerp(pose["head"], k)
	_arm_l.rotation = _arm_l.rotation.lerp(pose["arm_l"], k)
	_arm_r.rotation = _arm_r.rotation.lerp(pose["arm_r"], k)
	_fore_l.rotation = _fore_l.rotation.lerp(pose["fore_l"], k)
	_fore_r.rotation = _fore_r.rotation.lerp(pose["fore_r"], k)
	_leg_l.rotation = _leg_l.rotation.lerp(pose["leg_l"], k)
	_leg_r.rotation = _leg_r.rotation.lerp(pose["leg_r"], k)
	_shin_l.rotation = _shin_l.rotation.lerp(pose["shin_l"], k)
	_shin_r.rotation = _shin_r.rotation.lerp(pose["shin_r"], k)
	_man_root.position = _man_root.position.lerp(Vector3(0.0, float(pose.get("bob", 0.0)), 0.0), k)


func _apply_pose_now(pose: Dictionary) -> void:
	_torso.rotation = pose["torso"]
	_head.rotation = pose["head"]
	_arm_l.rotation = pose["arm_l"]
	_arm_r.rotation = pose["arm_r"]
	_fore_l.rotation = pose["fore_l"]
	_fore_r.rotation = pose["fore_r"]
	_leg_l.rotation = pose["leg_l"]
	_leg_r.rotation = pose["leg_r"]
	_shin_l.rotation = pose["shin_l"]
	_shin_r.rotation = pose["shin_r"]
	_man_root.position = Vector3(0.0, float(pose.get("bob", 0.0)), 0.0)


func _mix_pose(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var out := {}
	for key in a.keys():
		if b.has(key):
			if a[key] is Vector3:
				out[key] = (a[key] as Vector3).lerp(b[key] as Vector3, w)
			else:
				out[key] = lerpf(float(a[key]), float(b[key]), w)
		else:
			out[key] = a[key]
	return out


func _stance(t: float) -> Dictionary:
	return {
		"leg_l": Vector3(0.05 + 0.02 * sin(t * 1.9), 0.0, -0.055),
		"shin_l": Vector3(-0.11, 0.0, 0.0),
		"leg_r": Vector3(0.05 - 0.02 * sin(t * 1.9), 0.0, 0.055),
		"shin_r": Vector3(-0.11, 0.0, 0.0),
	}


func _pose_waving(t: float) -> Dictionary:
	var w := sin(t * 5.2)
	var w2 := sin(t * 5.2 + 0.9)
	var sway := sin(t * 2.2)
	return {
		"torso": Vector3(-0.04, 0.07 * sin(t * 1.1), 0.035 * sway),
		"head": Vector3(0.02 + 0.03 * sin(t * 1.7), 0.26 * sin(t * 0.9 + 0.4), 0.03 * sway),
		"arm_r": Vector3(0.18 + 0.10 * sin(t * 2.6), 0.0, 2.42 + 0.26 * w),
		"fore_r": Vector3(-0.25 + 0.10 * sin(t * 2.6), 0.0, -0.32 + 0.40 * w2),
		"arm_l": Vector3(0.30 + 0.08 * sin(t * 1.4 + 0.5), 0.0, -0.16),
		"fore_l": Vector3(0.62 + 0.10 * sin(t * 1.4), 0.0, 0.12),
		"leg_l": Vector3(0.06 + 0.03 * sway, 0.0, -0.055),
		"shin_l": Vector3(-0.14 - 0.04 * sway, 0.0, 0.0),
		"leg_r": Vector3(0.06 - 0.03 * sway, 0.0, 0.055),
		"shin_r": Vector3(-0.14 + 0.04 * sway, 0.0, 0.0),
		"bob": 0.014 * absf(sin(t * 2.6)),
	}


func _pose_idle(t: float, cheering: bool) -> Dictionary:
	var rub := sin(t * 3.3)
	var rub2 := sin(t * 3.3 + PI)
	# переминается с ноги на ногу и притопывает от холода
	var sp := fmod(t, 2.8)
	var ci := int(t / 2.8)
	var lift := 0.0
	if sp < 0.34:
		lift = sin(sp / 0.34 * PI)
	var lift_l := lift if ci % 2 == 0 else 0.0
	var lift_r := lift if ci % 2 == 1 else 0.0
	var torso := Vector3(-0.09 + 0.012 * sin(t * 8.3), 0.06 * sin(t * 0.7), 0.025 * sin(t * 1.3))
	var head := Vector3(-0.02 + 0.05 * sin(t * 0.6 + 1.0), 0.52 * sin(t * 0.55) + 0.16 * sin(t * 1.7 + 0.8), 0.0)
	var arm_l := Vector3(0.46 + 0.05 * rub, 0.22, 0.20)
	var fore_l := Vector3(1.28 + 0.10 * rub, 0.25, 0.22)
	var arm_r := Vector3(0.46 + 0.05 * rub2, -0.22, -0.20)
	var fore_r := Vector3(1.28 + 0.10 * rub2, -0.25, -0.22)
	var bob := 0.010 * absf(sin(t * 2.4)) + 0.012 * (lift_l + lift_r)
	if cheering:
		# подбадривает: машет поднятой рукой в сторону тягача
		torso = Vector3(-0.05, 0.08 * sin(t * 1.4), 0.04 * sin(t * 3.6))
		head = Vector3(0.06 + 0.05 * sin(t * 2.2), 0.15 * sin(t * 1.1), 0.0)
		arm_r = Vector3(2.05 + 0.28 * sin(t * 7.2), 0.0, 0.28 + 0.12 * sin(t * 7.2))
		fore_r = Vector3(0.25 + 0.30 * sin(t * 7.2 + 0.8), 0.0, 0.10)
		arm_l = Vector3(0.45 + 0.06 * sin(t * 3.0), 0.22, 0.10)
		fore_l = Vector3(1.15 + 0.10 * sin(t * 3.0), 0.25, 0.15)
		bob = 0.018 * absf(sin(t * 3.6))
	return {
		"torso": torso,
		"head": head,
		"arm_l": arm_l,
		"fore_l": fore_l,
		"arm_r": arm_r,
		"fore_r": fore_r,
		"leg_l": Vector3(0.05 + 0.42 * lift_l, 0.0, -0.06),
		"shin_l": Vector3(-0.10 - 0.72 * lift_l, 0.0, 0.0),
		"leg_r": Vector3(0.05 + 0.42 * lift_r, 0.0, 0.06),
		"shin_r": Vector3(-0.10 - 0.72 * lift_r, 0.0, 0.0),
		"bob": bob,
	}


func _pose_talking(t: float) -> Dictionary:
	var beat_len := 1.75
	var bi := int(_state_t / beat_len)
	var bt := fmod(_state_t, beat_len)
	var env := smoothstep(0.0, 0.30, bt) * (1.0 - smoothstep(beat_len - 0.35, beat_len, bt))
	var sway := sin(t * 1.1)
	var base := {
		"torso": Vector3(-0.04, 0.05 * sin(t * 0.9), 0.02 * sway),
		"head": Vector3(-0.01 + 0.035 * sin(t * 1.7), 0.10 * sin(t * 0.8), 0.015 * sway),
		"arm_l": Vector3(0.14 + 0.03 * sin(t * 1.9), 0.05, -0.12),
		"fore_l": Vector3(0.40 + 0.05 * sin(t * 2.3), 0.05, 0.06),
		"arm_r": Vector3(0.14 + 0.03 * sin(t * 1.9 + 1.0), -0.05, 0.12),
		"fore_r": Vector3(0.40 + 0.05 * sin(t * 2.3 + 1.0), -0.05, -0.06),
		"leg_l": Vector3(0.05, 0.0, -0.055),
		"shin_l": Vector3(-0.11, 0.0, 0.0),
		"leg_r": Vector3(0.05, 0.0, 0.055),
		"shin_r": Vector3(-0.11, 0.0, 0.0),
		"bob": 0.012 * absf(sin(t * 2.2)),
	}
	var g := _talking_gesture(bi % 6, t)
	return _mix_pose(base, g, env * 0.92)


func _talking_gesture(idx: int, t: float) -> Dictionary:
	match idx:
		0:  # раскрытые ладони: «слушай, вот так всё»
			return {
				"torso": Vector3(-0.02, 0.06 * sin(t * 1.3), 0.03 * sin(t * 1.9)),
				"head": Vector3(0.03 + 0.04 * sin(t * 3.1), 0.08 * sin(t * 1.1), 0.02),
				"arm_l": Vector3(0.72, 0.25, -0.24),
				"fore_l": Vector3(0.92 + 0.09 * sin(t * 4.2), 0.20, 0.12),
				"arm_r": Vector3(0.72, -0.25, 0.24),
				"fore_r": Vector3(0.92 + 0.09 * sin(t * 4.2 + 1.0), -0.20, -0.12),
				"bob": 0.018 * absf(sin(t * 2.5)),
			}
		1:  # показывает большим пальцем назад, на свою машину
			return {
				"torso": Vector3(-0.03, -0.30, -0.03),
				"head": Vector3(-0.02 + 0.04 * sin(t * 2.6), -0.30, 0.03),
				"arm_r": Vector3(0.35, 0.55, 1.12 + 0.06 * sin(t * 5.0)),
				"fore_r": Vector3(0.12, 0.25, 0.22),
				"arm_l": Vector3(0.26, 0.10, 0.05),
				"fore_l": Vector3(0.58, 0.10, 0.10),
				"bob": 0.012 * absf(sin(t * 2.3)),
			}
		2:  # пожимает плечами: «ну вот так, ничего не поделаешь»
			return {
				"torso": Vector3(0.02, 0.0, 0.0),
				"head": Vector3(0.02, 0.0, 0.09),
				"arm_l": Vector3(0.28, 0.05, -0.62),
				"fore_l": Vector3(1.02, 0.30, 0.26),
				"arm_r": Vector3(0.28, -0.05, 0.62),
				"fore_r": Vector3(1.02, -0.30, -0.26),
				"bob": 0.02 * absf(sin(t * 2.4)),
			}
		3:  # трёт озябшие рукавицы
			return {
				"torso": Vector3(-0.075, 0.0, 0.02 * sin(t * 3.3)),
				"head": Vector3(-0.08 + 0.03 * sin(t * 1.8), 0.08 * sin(t * 0.9), 0.0),
				"arm_l": Vector3(0.44 + 0.04 * sin(t * 3.3), 0.24, 0.19),
				"fore_l": Vector3(1.22 + 0.10 * sin(t * 3.3), 0.24, 0.22),
				"arm_r": Vector3(0.44 + 0.04 * sin(t * 3.3 + PI), -0.24, -0.19),
				"fore_r": Vector3(1.22 + 0.10 * sin(t * 3.3 + PI), -0.24, -0.22),
				"bob": 0.012 * absf(sin(t * 2.6)),
			}
		4:  # машет в сторону переезда: «там состав, минут двадцать»
			return {
				"torso": Vector3(-0.03, -0.14, 0.03 * sin(t * 1.8)),
				"head": Vector3(0.04, -0.16, 0.0),
				"arm_r": Vector3(1.72 + 0.12 * sin(t * 6.0), -0.15, 0.52),
				"fore_r": Vector3(0.20 + 0.24 * sin(t * 6.0 + 0.7), 0.0, 0.10),
				"arm_l": Vector3(0.24, 0.15, 0.06),
				"fore_l": Vector3(0.55, 0.15, 0.10),
				"bob": 0.016 * absf(sin(t * 2.5)),
			}
		_:  # рука к груди: «спасибо, выручил»
			return {
				"torso": Vector3(-0.05, 0.05 * sin(t * 1.2), 0.02),
				"head": Vector3(-0.06 + 0.045 * sin(t * 2.4), 0.06 * sin(t * 1.0), 0.0),
				"arm_r": Vector3(0.55, -0.38, -0.25),
				"fore_r": Vector3(1.42, -0.35, -0.42),
				"arm_l": Vector3(0.22, 0.10, -0.08),
				"fore_l": Vector3(0.48, 0.10, 0.06),
				"bob": 0.010 * absf(sin(t * 2.2)),
			}


func _pose_celebrate(t: float) -> Dictionary:
	var hop := 0.17 * absf(sin(t * 7.2))
	var land := 1.0 - hop / 0.17
	var pump := sin(t * 12.0)
	return {
		"torso": Vector3(0.05, 0.14 * sin(t * 3.6), 0.03 * sin(t * 7.2)),
		"head": Vector3(0.16 + 0.05 * sin(t * 7.2), 0.20 * sin(t * 3.6), 0.0),
		"arm_r": Vector3(0.15, 0.0, 2.55 + 0.20 * pump),
		"fore_r": Vector3(0.0, 0.0, 0.20 + 0.25 * sin(t * 12.0 + 0.6)),
		"arm_l": Vector3(0.15, 0.0, -2.55 - 0.20 * pump),
		"fore_l": Vector3(0.0, 0.0, -0.20 - 0.25 * sin(t * 12.0 + 0.6)),
		"leg_l": Vector3(0.12 + 0.28 * land, 0.0, -0.06),
		"shin_l": Vector3(-0.22 - 0.55 * land, 0.0, 0.0),
		"leg_r": Vector3(0.12 + 0.28 * land, 0.0, 0.06),
		"shin_r": Vector3(-0.22 - 0.55 * land, 0.0, 0.0),
		"bob": hop - 0.05 * land,
	}
