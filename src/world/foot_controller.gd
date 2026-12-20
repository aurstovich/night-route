class_name FootController
extends Node
## Пешая часть «Ночного рейса»: камера от первого лица на ногах, ходьба/бег/присед/
## прыжок, столкновения с фургоном и машиной незнакомца, выход из-за руля через
## проём двери и посадка обратно (анимационные переходы), шаги по снегу.
## Владеет пешим состоянием и камерой; присутствие (World.Presence) и режимы
## меняет World, события рейса — RunDirector.

const FOOT_EYE := 1.62                         # высота глаз стоящего человека
const DOOR_APERTURE_LOCAL := Vector3(-0.86, 1.47, -1.02)   # точка в проёме водительской двери (локально фургону)
const STAND_LOCAL := Vector3(-1.66, 0.0, -0.92)            # место снаружи у водительской двери (локально фургону)
const EXIT_DUR := 1.75
const ENTER_DUR := 1.42
const FOOT_WALK_SPEED := 1.85
const FOOT_RUN_SPEED := 3.3
const FOOT_CROUCH_EYE := 1.06                  # высота глаз в приседе (Ctrl)
const FOOT_CROUCH_SPEED := 1.05                # скорость шага в приседе, м/с
const FOOT_CROUCH_TIME := 0.16                 # время плавного приседания/вставания, с
const FOOT_JUMP_V := 4.7                       # начальная скорость прыжка вверх (Пробел), м/с
const FOOT_JUMP_G := 15.0                      # ускорение свободного падения в прыжке, м/с²

var world: World
var cam: Camera3D

# --- состояние на ногах
var pos := Vector3.ZERO        # точка опоры (ноги) на земле, мировые координаты
var vel := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var s := 0.0                   # продольная координата на трассе
var _bob_t := 0.0
var _step_acc := 0.0
var _crouch := 0.0             # 0 — стоим, 1 — присели (сглажено)
var _jump_y := 0.0             # высота над землёй в прыжке
var _jump_vy := 0.0            # вертикальная скорость в прыжке
var _airborne := false
var _land_dip := 0.0           # просадка камеры при приземлении (затухает)

# --- переход «вышел / сел в машину»
var _trans_t := 0.0
var _trans_a := Vector3.ZERO       # старт перехода (глаза)
var _trans_b := Vector3.ZERO       # проём водительской двери
var trans_c := Vector3.ZERO        # конец перехода (глаза)
var _trans_qs := Quaternion.IDENTITY
var _trans_qd := Quaternion.IDENTITY
var _trans_qe := Quaternion.IDENTITY
var _trans_yaw_end := 0.0
var _trans_step := 0
var _trans_door_done := false

var _step_players: Array[AudioStreamPlayer] = []
var _step_idx := 0


func setup(w: World) -> void:
	world = w
	cam = Camera3D.new()
	cam.name = "FootCamera"
	cam.fov = 72.0
	cam.near = 0.045
	cam.far = 160.0
	cam.current = false
	add_child(cam)
	for i in 3:
		var p := AudioStreamPlayer.new()
		p.name = "Footstep%d" % (i + 1)
		p.bus = "SFX"
		p.stream = AudioLib.sfx("footstep_snow_%d.wav" % (i + 1))
		p.volume_db = -3.0
		add_child(p)
		p.add_to_group("pausable_audio")
		_step_players.append(p)


func apply_look(relative: Vector2) -> void:
	## Обзор мышью на ногах.
	var sens := Van.LOOK_SENS * Settings.mouse_sensitivity
	yaw = wrapf(yaw - relative.x * sens, -PI, PI)
	pitch = clampf(pitch - relative.y * sens, -1.05, 1.05)


func reset_motion() -> void:
	## Сброс пешего состояния: скорость, шаги, присед, прыжок.
	vel = Vector3.ZERO
	_bob_t = 0.0
	_step_acc = 0.0
	_crouch = 0.0
	_jump_y = 0.0
	_jump_vy = 0.0
	_airborne = false
	_land_dip = 0.0


func reset_transition() -> void:
	_trans_t = 0.0
	_trans_step = 0
	_trans_door_done = false


func reset_for_van() -> void:
	## Сброс в состояние «в кабине»: движение, переход и камера на ногах.
	reset_motion()
	reset_transition()
	if cam != null:
		cam.current = false


func request_exit() -> void:
	## Выход по C: только на остановленном фургоне и не во время диалога/финала.
	if world.presence != World.Presence.IN_VAN or world.director.dialog_active or world.director.run_finished_flag:
		return
	if world.van.linear_velocity.length() > 0.8:
		world.van.warning.emit("Остановите фургон, чтобы выйти")
		return
	start_exit()


func start_exit() -> void:
	## Начало выхода: дверь открывается, камера едет из-за руля через проём двери
	## наружу (анимация — в update_transition).
	var van := world.van
	world.presence = World.Presence.EXITING
	reset_transition()
	van.force_neutral()
	van.parking_brake = true
	van.controls_enabled = false
	van.look_enabled = false
	van.set_driver_visible(false)
	van.set_driver_door(true)
	van.set_cab_mode(false)
	# место снаружи у водительской двери (с привязкой к рельефу и обочине)
	var stand_w: Vector3 = van.to_global(STAND_LOCAL)
	var s_stand := world.route.nearest_s(stand_w, world.s_van, 25.0)
	var w := RouteProfile.road_half_width(s_stand, world.route.total_length)
	var lat := clampf(world.route.lateral_offset(stand_w, s_stand), -(w + 0.9), w + 0.9)
	var gp := ground_point(s_stand, lat)
	pos = gp
	s = s_stand
	reset_motion()
	var yaw0: float = van.global_transform.basis.get_euler().y
	yaw = yaw0
	pitch = 0.0
	_trans_yaw_end = yaw0
	_trans_a = van.to_global(Van.CAM_EYE)
	_trans_b = van.to_global(DOOR_APERTURE_LOCAL)
	trans_c = gp + Vector3(0.0, FOOT_EYE, 0.0)
	_trans_qs = (van.global_transform.basis.orthonormalized() * Basis.from_euler(Vector3(Van.CAM_BASE_PITCH, 0.0, 0.0))).get_rotation_quaternion()
	# смотрим наружу сквозь проём двери (чуть вниз, на дорогу у подножки), а не на петлю двери
	var look_out: Vector3 = van.to_global(Vector3(-3.0, 1.20, -0.95))
	_trans_qd = Basis.looking_at(look_out - _trans_a, Vector3.UP).get_rotation_quaternion()
	_trans_qe = Basis.from_euler(Vector3(0.0, yaw0, 0.0)).get_rotation_quaternion()
	cam.current = true
	cam.global_transform = Transform3D(Basis(_trans_qs), _trans_a)
	world._emit_prompt("")


func near_driver_door() -> bool:
	## Игрок на ногах стоит у водительской двери (можно сесть за руль).
	if world.presence != World.Presence.ON_FOOT:
		return false
	var lp := world.van.to_local(pos)
	return lp.x < -0.7 and lp.x > -3.2 and lp.z > -2.5 and lp.z < 0.35


func start_enter() -> void:
	## Начало посадки: дверь открывается, камера с улицы через проём едет на место
	## водителя, дверь закрывается (анимация — в update_transition).
	if world.presence != World.Presence.ON_FOOT:
		return
	var van := world.van
	world.presence = World.Presence.ENTERING
	reset_transition()
	van.set_driver_door(true)
	var yaw0: float = van.global_transform.basis.get_euler().y
	_trans_yaw_end = yaw0
	# старт посадки — с текущей высоты глаз (в приседе или в прыжке), затем сбрасываем
	_trans_a = pos + Vector3(0.0, eye_height() + _jump_y - _land_dip, 0.0)
	reset_motion()
	_trans_b = van.to_global(DOOR_APERTURE_LOCAL)
	trans_c = van.to_global(Van.CAM_EYE)
	_trans_qs = Basis.from_euler(Vector3(pitch, yaw, 0.0)).get_rotation_quaternion()
	_trans_qd = Basis.looking_at(_trans_b - _trans_a, Vector3.UP).get_rotation_quaternion()
	_trans_qe = (van.global_transform.basis.orthonormalized() * Basis.from_euler(Vector3(Van.CAM_BASE_PITCH, 0.0, 0.0))).get_rotation_quaternion()
	world.foot_hint_requested.emit(0.0)
	world._emit_prompt("")


func update_transition(delta: float, is_exit: bool) -> void:
	_trans_t += delta
	var t := _trans_t
	var dur := EXIT_DUR if is_exit else ENTER_DUR
	var door_close_t := 0.98 if is_exit else 1.06
	var step1_t := 0.80 if is_exit else 0.46
	var step2_t := 1.14 if is_exit else 0.74
	var move1_start := 0.06 if is_exit else 0.32
	var move1_end := 0.72 if is_exit else 0.80
	var move2_end := 1.26 if is_exit else 1.36
	var turn1_start := 0.04 if is_exit else 0.0
	var turn1_end := 0.52 if is_exit else 0.42
	var turn2_start := 0.98 if is_exit else 0.80
	var turn2_end := 1.58 if is_exit else 1.40
	var p: Vector3
	if t <= move1_end:
		p = _trans_a.lerp(_trans_b, smoothstep(move1_start, move1_end, t))
	else:
		p = _trans_b.lerp(trans_c, smoothstep(move1_end, move2_end, t))
	var q := _trans_qs.slerp(_trans_qd, smoothstep(turn1_start, turn1_end, t))
	q = q.slerp(_trans_qe, smoothstep(turn2_start, turn2_end, t))
	cam.global_transform = Transform3D(Basis(q.normalized()), p)
	if not _trans_door_done and t >= door_close_t:
		_trans_door_done = true
		world.van.set_driver_door(false)
	if _trans_step == 0 and t >= step1_t:
		_trans_step = 1
		play_footstep(-2.0)
	if _trans_step == 1 and t >= step2_t:
		_trans_step = 2
		play_footstep(-1.0)
	if t >= dur:
		if is_exit:
			yaw = _trans_yaw_end
			pitch = 0.0
			reset_motion()
			update_cam(0.0)
			world._on_exit_finished()
		else:
			world._on_enter_finished()


func ground_point(s_coord: float, lat: float) -> Vector3:
	var p := world.route.sample_point_at(s_coord, lat, 0.0)
	p.y = world.route.sample_pos(s_coord).y + ground_rise(s_coord, lat)
	return p


func ground_rise(s_coord: float, lateral: float) -> float:
	## Превышение поверхности над уровнем осевой: дорожное полотно с уклоном к краям,
	## за кромкой — снежный рельеф (как у меша рельефа), у переезда — расчищенная полоса.
	var w := RouteProfile.road_half_width(s_coord, world.route.total_length)
	var d := absf(lateral)
	if d <= w:
		var t := clampf(lateral / w, -1.0, 1.0)
		return 0.05 * (1.0 - t * t)
	var y := world.builder.terrain_rise(s_coord, lateral)
	var cf := world.builder._corridor_factor(s_coord)
	if cf > 0.0:
		y = lerpf(y, world.builder.CROSS_CORRIDOR_Y, cf)
	var k := clampf((d - w) / 0.45, 0.0, 1.0)
	return lerpf(0.0, y, k)


func eye_height() -> float:
	## Текущая высота глаз над землёй: плавно опускается в приседе.
	return lerpf(FOOT_EYE, FOOT_CROUCH_EYE, _crouch)


func try_jump() -> void:
	## Прыжок с места или с хода (Пробел на ногах); в воздухе не срабатывает.
	if world.presence != World.Presence.ON_FOOT or _airborne:
		return
	_airborne = true
	_jump_vy = FOOT_JUMP_V
	_jump_y = 0.0001
	_land_dip = 0.0


func update_cam(bob: float = 0.0) -> void:
	if cam == null:
		return
	var eye_h := eye_height() + _jump_y - _land_dip
	var eye := pos + Vector3(0.0, eye_h + bob, 0.0)
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0.0)), eye)


func update(delta: float) -> void:
	var ix := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var iz := Input.get_action_strength("accel") - Input.get_action_strength("brake")
	# присед (Ctrl): в воздухе не приседаем, при прыжке из приседа плавно встаём
	var want_crouch := Input.is_action_pressed("crouch") and not _airborne
	if want_crouch:
		_crouch = minf(1.0, _crouch + delta / FOOT_CROUCH_TIME)
	else:
		_crouch = maxf(0.0, _crouch - delta / FOOT_CROUCH_TIME)
	var crouching := _crouch > 0.5
	var running := Input.is_action_pressed("clutch") and not crouching and not _airborne
	var max_spd := FOOT_WALK_SPEED
	if _airborne:
		max_spd = FOOT_RUN_SPEED if Input.is_action_pressed("clutch") else FOOT_WALK_SPEED
	elif crouching:
		max_spd = FOOT_CROUCH_SPEED
	elif running:
		max_spd = FOOT_RUN_SPEED
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var wish := fwd * iz + right * ix
	if wish.length() > 1.0:
		wish = wish.normalized()
	var target_vel := wish * max_spd
	# в воздухе управление слабее — горизонтальный разбег сохраняется в прыжке
	var accel_k := 2.2 if _airborne else 11.0
	vel = vel.lerp(target_vel, 1.0 - exp(-accel_k * delta))
	if vel.length() < 0.02 and wish.length() < 0.01 and not _airborne:
		vel = Vector3.ZERO
	var prev := pos
	var new_pos := constrain(pos + vel * delta)
	var moved := new_pos - prev
	pos = new_pos
	var spd := moved.length() / maxf(delta, 0.0001)
	var bob := 0.0
	if _airborne:
		# прыжок: подъём, затем падение; при приземлении — короткая просадка камеры
		_jump_vy -= FOOT_JUMP_G * delta
		_jump_y += _jump_vy * delta
		_step_acc = minf(_step_acc, 0.6)
		if _jump_y <= 0.0 and _jump_vy < 0.0:
			var impact := -_jump_vy
			_jump_y = 0.0
			_jump_vy = 0.0
			_airborne = false
			_land_dip = clampf(impact * 0.014, 0.03, 0.085)
			play_footstep(-2.0)
	else:
		_land_dip = maxf(0.0, _land_dip - delta * 0.30)
		if spd > 0.2:
			var cf := _crouch
			_bob_t += delta * (5.2 + 5.0 * clampf(spd / FOOT_RUN_SPEED, 0.0, 1.0)) * lerpf(1.0, 0.78, cf)
			bob = sin(_bob_t) * lerpf(0.03, 0.016, cf) * clampf(spd / FOOT_WALK_SPEED, 0.0, 1.25)
			_step_acc += moved.length()
			var step_len := lerpf(1.45 if running else 0.9, 0.62, cf)
			if _step_acc >= step_len:
				_step_acc = 0.0
				if cf > 0.5:
					play_footstep(-9.0)
				else:
					play_footstep(-2.5 if running else -4.0)
		else:
			_step_acc = minf(_step_acc, 0.6)
	update_cam(bob)


func constrain(p: Vector3) -> Vector3:
	## Столкновения и границы для пешехода: фургон, легковушка, дорога с обочиной, 30 м.
	var van := world.van
	# столкновение с фургоном (коробка в его локальных координатах)
	var lp := van.to_local(p)
	const VX := 1.32
	const VZ0 := -2.64
	const VZ1 := 2.49
	if lp.x > -VX and lp.x < VX and lp.z > VZ0 and lp.z < VZ1:
		var push_l := VX + lp.x
		var push_r := VX - lp.x
		var push_f := lp.z - VZ0
		var push_b := VZ1 - lp.z
		var m := minf(minf(push_l, push_r), minf(push_f, push_b))
		if m == push_l:
			lp.x = -VX
		elif m == push_r:
			lp.x = VX
		elif m == push_f:
			lp.z = VZ0
		else:
			lp.z = VZ1
		p = van.to_global(lp)
	# столкновение с машиной незнакомца
	var stalled := world.stalled
	if stalled != null and stalled._car != null and is_instance_valid(stalled._car) and stalled._car.visible and not stalled._car_gone:
		var cp: Vector3 = stalled._car.global_position
		if Vector2(p.x - cp.x, p.z - cp.z).length() < 4.5:
			var cl: Vector3 = stalled._car.to_local(p)
			const CX := 1.28
			const CZ := 2.42
			if absf(cl.x) < CX and absf(cl.z) < CZ:
				var pl := CX + cl.x
				var pr := CX - cl.x
				var pf := cl.z + CZ
				var pb := CZ - cl.z
				var mm := minf(minf(pl, pr), minf(pf, pb))
				if mm == pl:
					cl.x = -CX
				elif mm == pr:
					cl.x = CX
				elif mm == pf:
					cl.z = -CZ
				else:
					cl.z = CZ
				p = stalled._car.to_global(cl)
	# не дальше 30 м от фургона
	var dv := p - van.global_position
	if dv.length() > 30.0:
		p = van.global_position + dv.normalized() * 30.0
	# в пределах дороги и обочины (до сугробов)
	var s_coord := world.route.nearest_s(p, s, 30.0)
	var w := RouteProfile.road_half_width(s_coord, world.route.total_length)
	var lat := world.route.lateral_offset(p, s_coord)
	var lat_lim := w + 0.9
	if absf(lat) > lat_lim:
		lat = clampf(lat, -lat_lim, lat_lim)
		var fr := world.route.sample_frame(s_coord)
		p = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
	s_coord = clampf(s_coord, 1.0, world.route.total_length - 1.0)
	s = s_coord
	lat = clampf(world.route.lateral_offset(p, s_coord), -lat_lim, lat_lim)
	p.y = world.route.sample_pos(s_coord).y + ground_rise(s_coord, lat)
	return p


func play_footstep(vol_db: float = -3.0) -> void:
	if _step_players.is_empty():
		return
	_step_idx = (_step_idx + 1) % _step_players.size()
	var p := _step_players[_step_idx]
	if p != null and p.stream != null:
		p.pitch_scale = randf_range(0.92, 1.08)
		p.volume_db = vol_db
		p.play()
