class_name TrainCrossing
extends Node3D
## Железнодорожный переезд: шлагбаумы, мигающие сигналы, проходящий товарный состав.
## Локальные оси: +X — вправо поперёк дороги (туда идёт поезд), +Z — навстречу игроку.

signal sequence_started

const TRACK_HALF := 80.0          # полудлина пути в каждую сторону от переезда
const BALLAST_TOP := 0.075        # верх щебня/настила над уровнем дороги
const BALLAST_TOP_HALF := 1.72    # полуширина верха насыпи
const BALLAST_BOT_HALF := 2.55    # полуширина подошвы насыпи
const BALLAST_Y_BOT := -0.30      # низ откосов (уходит под расчищенный снег)
const SLEEPER_TOP := 0.160
const RAIL_TOP := 0.257

var route: RouteData
var s_cross := 0.0
var triggered := false
var finished := false

var _t := 0.0
var _frame_root: Node3D
var _w := 4.2
var _near_pivot: Node3D
var _far_pivot: Node3D
var _barrier_shape: CollisionShape3D
var _near_raised := deg_to_rad(-78.0)
var _far_raised := deg_to_rad(78.0)
var _tail_cleared := false
var _raise_t := -1.0
var _train_started := false
var _train_front_x := -90.0
var _train_speed := 10.5
var _train_len := 0.0
var _train_root: Node3D
var _train_stopped := false
var _signals_on := false
var _blink_t := 0.0
var _mat_red_l: ShaderMaterial
var _mat_red_r: ShaderMaterial
var _halo_l: MeshInstance3D
var _halo_r: MeshInstance3D
var _red_light: OmniLight3D
var _clatter: AudioStreamPlayer
var _horn: AudioStreamPlayer
var _horn_played := false


func setup(route_data: RouteData, s: float) -> void:
	route = route_data
	s_cross = s
	_build()


func _build() -> void:
	_w = RouteProfile.road_half_width(s_cross, route.total_length)
	var fr := route.sample_frame(s_cross)
	_frame_root = Node3D.new()
	_frame_root.name = "CrossingFrame"
	_frame_root.transform = Transform3D(route.ground_basis(s_cross), fr["pos"])
	add_child(_frame_root)

	var wood := Models.m("wood_dark.png", {"color": Color(0.85, 0.80, 0.78)})
	var post_mat := Models.m("concrete.png", {"color": Color(0.86, 0.86, 0.86)})
	var metal_dark := Models.c(Color(0.10, 0.11, 0.12))
	var stripes := Models.m("barrier_stripes.png", {"vertex_color": false})
	var snow := Models.m("snowbank.png", {"color": Color(0.82, 0.86, 0.95)})

	# ============================================================ Ж/Д ПУТЬ
	# Высоты от уровня дороги: настил и балласт 0.075, шпалы 0.16, головка рельса 0.257.
	var deck_half_x := _w + 0.55
	# дощатый настил через дорогу (на всю ширину проезжей части, от грунта до уровня рельсов)
	MeshKit.box(_frame_root, Vector3(deck_half_x * 2.0, 0.34, BALLAST_TOP_HALF * 2.0), Vector3(0, BALLAST_TOP - 0.17, 0), wood)
	_build_track(deck_half_x)

	# --- ближний шлагбаум (справа на подходе, z = +4.35)
	var arm_len := 2.0 * _w - 0.55
	MeshKit.box(_frame_root, Vector3(0.28, 1.45, 0.28), Vector3(_w - 0.22, 0.72, 4.35), post_mat)
	MeshKit.box(_frame_root, Vector3(0.36, 0.14, 0.36), Vector3(_w - 0.22, 1.50, 4.35), metal_dark)
	MeshKit.box(_frame_root, Vector3(0.28, 0.14, 0.28), Vector3(_w - 0.22, 1.59, 4.35), snow)
	_near_pivot = Node3D.new()
	_near_pivot.position = Vector3(_w - 0.22, 1.22, 4.35)
	_frame_root.add_child(_near_pivot)
	MeshKit.box(_near_pivot, Vector3(arm_len, 0.15, 0.12), Vector3(-arm_len * 0.5, 0.0, 0.0), stripes)
	MeshKit.box(_near_pivot, Vector3(0.5, 0.24, 0.2), Vector3(0.34, -0.07, 0.0), metal_dark)
	_near_pivot.rotation.z = _near_raised

	# --- дальний шлагбаум (слева, z = -4.35)
	MeshKit.box(_frame_root, Vector3(0.28, 1.45, 0.28), Vector3(-_w + 0.22, 0.72, -4.35), post_mat)
	MeshKit.box(_frame_root, Vector3(0.36, 0.14, 0.36), Vector3(-_w + 0.22, 1.50, -4.35), metal_dark)
	_far_pivot = Node3D.new()
	_far_pivot.position = Vector3(-_w + 0.22, 1.22, -4.35)
	_frame_root.add_child(_far_pivot)
	MeshKit.box(_far_pivot, Vector3(arm_len, 0.15, 0.12), Vector3(arm_len * 0.5, 0.0, 0.0), stripes)
	MeshKit.box(_far_pivot, Vector3(0.5, 0.24, 0.2), Vector3(-0.34, -0.07, 0.0), metal_dark)
	_far_pivot.rotation.z = _far_raised

	# коллизия шлагбаума (только ближний, поперёк дороги)
	var body := StaticBody3D.new()
	body.name = "BarrierBody"
	body.collision_layer = 1
	body.collision_mask = 0
	_frame_root.add_child(body)
	_barrier_shape = CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(_w * 2.0 + 0.6, 2.4, 0.55)
	_barrier_shape.shape = bshape
	_barrier_shape.position = Vector3(0, 1.3, 4.35)
	_barrier_shape.disabled = true
	body.add_child(_barrier_shape)

	# --- светофор переезда (справа от дороги, лицом к водителю; стойка заглублена в снег)
	var sig_x := _w + 0.12
	MeshKit.box(_frame_root, Vector3(0.16, 3.05, 0.16), Vector3(sig_x, 1.22, 5.15), post_mat)
	MeshKit.box(_frame_root, Vector3(0.66, 0.38, 0.18), Vector3(sig_x, 2.47, 5.18), metal_dark)
	MeshKit.box(_frame_root, Vector3(0.72, 0.08, 0.24), Vector3(sig_x, 2.70, 5.18), snow)
	_mat_red_l = MatLib.unlit_color(Color(1.0, 0.12, 0.08), 0.05)
	_mat_red_l = _mat_red_l.duplicate() as ShaderMaterial
	_mat_red_r = MatLib.unlit_color(Color(1.0, 0.12, 0.08), 0.05)
	_mat_red_r = _mat_red_r.duplicate() as ShaderMaterial
	MeshKit.sphere(_frame_root, 0.085, Vector3(sig_x - 0.17, 2.47, 5.29), _mat_red_l, 8, 5)
	MeshKit.sphere(_frame_root, 0.085, Vector3(sig_x + 0.17, 2.47, 5.29), _mat_red_r, 8, 5)
	_halo_l = MeshKit.make_halo(_frame_root, Vector3(sig_x - 0.17, 2.47, 5.34), Color(1.0, 0.15, 0.10, 0.9), 1.45)
	_halo_r = MeshKit.make_halo(_frame_root, Vector3(sig_x + 0.17, 2.47, 5.34), Color(1.0, 0.15, 0.10, 0.9), 1.45)
	_halo_l.visible = false
	_halo_r.visible = false
	_red_light = OmniLight3D.new()
	_red_light.position = Vector3(sig_x, 2.35, 5.05)
	_red_light.light_color = Color(1.0, 0.16, 0.10)
	_red_light.light_energy = 0.0
	_red_light.omni_range = 8.0
	_red_light.omni_attenuation = 1.7
	_red_light.light_volumetric_fog_energy = 0.9
	_red_light.light_specular = 0.0
	_red_light.shadow_enabled = false
	_red_light.visible = false
	_frame_root.add_child(_red_light)

	# ограждения вдоль путей (по сторонам от дороги; стойки заглублены в расчищенный снег)
	var fence_mat := Models.m("concrete.png", {"color": Color(0.72, 0.76, 0.82)})
	for side_x in [-1.0, 1.0]:
		for zf in [-3.6, 3.6]:
			var x0 := 9.5
			var x1 := 30.0
			for k in 9:
				var px: float = float(side_x) * lerpf(x0, x1, float(k) / 8.0)
				MeshKit.box(_frame_root, Vector3(0.16, 1.58, 0.16), Vector3(px, 0.46, float(zf)), fence_mat)
			for yy in [0.52, 1.02]:
				MeshKit.box(_frame_root, Vector3(x1 - x0 + 0.3, 0.09, 0.07), Vector3(float(side_x) * (x0 + x1) * 0.5, float(yy), float(zf)), fence_mat)

	# --- поезд
	_train_root = Node3D.new()
	_train_root.name = "Train"
	_train_root.position = Vector3(_train_front_x, RAIL_TOP - 0.012, 0.0)
	_frame_root.add_child(_train_root)
	var cursor := 0.0
	var loco := Node3D.new()
	loco.position = Vector3(-8.0, 0, 0)
	_train_root.add_child(loco)
	Models.add_loco(loco)
	cursor += 16.0
	var specs := [["f", 0], ["f", 1], ["f", 2], ["p", 0], ["f", 3], ["f", 0], ["f", 2]]
	for sp in specs:
		cursor += 0.85
		var node := Node3D.new()
		if sp[0] == "p":
			var plen := 14.0
			node.position = Vector3(-(cursor + plen * 0.5), 0, 0)
			_train_root.add_child(node)
			Models.add_passenger_wagon(node, plen)
			cursor += plen
		else:
			var flen := 12.0
			node.position = Vector3(-(cursor + flen * 0.5), 0, 0)
			_train_root.add_child(node)
			Models.add_freight_wagon(node, int(sp[1]), flen)
			cursor += flen
	_train_len = cursor

	# --- звук
	_clatter = AudioStreamPlayer.new()
	_clatter.bus = "SFX"
	_clatter.stream = AudioLib.sfx("train_clatter_loop.wav", true)
	_clatter.volume_db = -60.0
	add_child(_clatter)
	_clatter.add_to_group("pausable_audio")
	_horn = AudioStreamPlayer.new()
	_horn.bus = "SFX"
	_horn.stream = AudioLib.sfx("train_horn.wav")
	_horn.volume_db = -6.0
	add_child(_horn)
	_horn.add_to_group("pausable_audio")


func _st_tbox(st: SurfaceTool, center: Vector3, size: Vector3, col: Color, uv_scale: float) -> void:
	## Коробка с UV по мировым метрам (для текстурных процедурных мешей).
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var faces := [
		[Vector3(1, 0, 0), [Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)]],
		[Vector3(-1, 0, 0), [Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)]],
		[Vector3(0, 1, 0), [Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)]],
		[Vector3(0, -1, 0), [Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)]],
		[Vector3(0, 0, 1), [Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)]],
		[Vector3(0, 0, -1), [Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)]],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var pts: Array = f[1]
		var vs: Array = []
		var uvs: Array = []
		for k in 4:
			var w: Vector3 = center + (pts[k] as Vector3)
			vs.append(w)
			if absf(n.y) > 0.5:
				uvs.append(Vector2(w.x, w.z) * uv_scale)
			elif absf(n.x) > 0.5:
				uvs.append(Vector2(w.z, w.y) * uv_scale)
			else:
				uvs.append(Vector2(w.x, w.y) * uv_scale)
		MeshKit.st_vertex(st, vs[0], n, col, uvs[0])
		MeshKit.st_vertex(st, vs[1], n, col, uvs[1])
		MeshKit.st_vertex(st, vs[2], n, col, uvs[2])
		MeshKit.st_vertex(st, vs[0], n, col, uvs[0])
		MeshKit.st_vertex(st, vs[2], n, col, uvs[2])
		MeshKit.st_vertex(st, vs[3], n, col, uvs[3])


func _ballast_strip(st: SurfaceTool, x0: float, x1: float) -> void:
	## Щебёночная насыпь вдоль X: трапеция (верх ±BALLAST_TOP_HALF, откосы до ±BALLAST_BOT_HALF).
	var prof := [
		[-BALLAST_BOT_HALF, BALLAST_Y_BOT],
		[-BALLAST_TOP_HALF, BALLAST_TOP],
		[BALLAST_TOP_HALF, BALLAST_TOP],
		[BALLAST_BOT_HALF, BALLAST_Y_BOT],
	]
	var norms := [Vector3(0, 0.911, -0.412), Vector3(0, 1, 0), Vector3(0, 0.911, 0.412)]
	var seg_len := 6.0
	var n := int(ceil((x1 - x0) / seg_len))
	for i in n:
		var xa := lerpf(x0, x1, float(i) / float(n))
		var xb := lerpf(x0, x1, float(i + 1) / float(n))
		for k in 3:
			var za: float = prof[k][0]
			var ya: float = prof[k][1]
			var zb: float = prof[k + 1][0]
			var yb: float = prof[k + 1][1]
			var a := Vector3(xa, ya, za)
			var b := Vector3(xb, ya, za)
			var c := Vector3(xb, yb, zb)
			var d := Vector3(xa, yb, zb)
			var uvs := 0.62
			var u0 := za * uvs
			var u1 := zb * uvs
			var v0 := xa * uvs
			var v1 := xb * uvs
			MeshKit.st_vertex(st, a, norms[k], Color.WHITE, Vector2(u0, v0))
			MeshKit.st_vertex(st, b, norms[k], Color.WHITE, Vector2(u0, v1))
			MeshKit.st_vertex(st, c, norms[k], Color.WHITE, Vector2(u1, v1))
			MeshKit.st_vertex(st, a, norms[k], Color.WHITE, Vector2(u0, v0))
			MeshKit.st_vertex(st, c, norms[k], Color.WHITE, Vector2(u1, v1))
			MeshKit.st_vertex(st, d, norms[k], Color.WHITE, Vector2(u1, v0))


func _build_track(deck_half_x: float) -> void:
	## Путь на всю ширину кадра: щебёночная насыпь, шпалы и две нити рельсов
	## (подошва + головка), уходящие от переезда в обе стороны до тумана.
	# --- щебень (по обе стороны от настила)
	var st_b := MeshKit.new_st()
	_ballast_strip(st_b, -TRACK_HALF, -deck_half_x + 0.02)
	_ballast_strip(st_b, deck_half_x - 0.02, TRACK_HALF)
	var mi_b := MeshInstance3D.new()
	mi_b.name = "Ballast"
	mi_b.mesh = MeshKit.commit(st_b)
	mi_b.material_override = MatLib.vertex_lit_tex("ballast.png", {"color": Color(0.95, 0.96, 1.0)})
	mi_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_frame_root.add_child(mi_b)

	# --- шпалы (единым мешем с UV)
	var st_s := MeshKit.new_st()
	var n_slp := int((TRACK_HALF * 2.0 - 0.8) / 0.64)
	for i in n_slp:
		var sx := -TRACK_HALF + 0.45 + float(i) * 0.64
		_st_tbox(st_s, Vector3(sx, SLEEPER_TOP - 0.045, 0.0), Vector3(0.24, 0.09, 2.86), Color(1.0, 1.0, 1.0), 0.42)
	var mi_s := MeshInstance3D.new()
	mi_s.name = "Sleepers"
	mi_s.mesh = MeshKit.commit(st_s)
	mi_s.material_override = MatLib.vertex_lit_tex("wood_dark.png", {"color": Color(0.74, 0.70, 0.66)})
	mi_s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_frame_root.add_child(mi_s)

	# --- рельсы: подошва потемнее, головка светлее (ловит свет фар и фонаря)
	var st_r := MeshKit.new_st()
	var rail_len := TRACK_HALF * 2.0
	for rz in [-0.76, 0.76]:
		MeshKit.st_box(st_r, Vector3(0, SLEEPER_TOP + 0.014, rz), Vector3(rail_len, 0.028, 0.170), Color(0.17, 0.18, 0.205))
		MeshKit.st_box(st_r, Vector3(0, RAIL_TOP - 0.0345, rz), Vector3(rail_len, 0.069, 0.076), Color(0.52, 0.55, 0.60))
	var mi_r := MeshInstance3D.new()
	mi_r.name = "Rails"
	mi_r.mesh = MeshKit.commit(st_r)
	mi_r.material_override = MatLib.vertex_lit()
	mi_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_frame_root.add_child(mi_r)


func start_sequence() -> void:
	if triggered:
		return
	triggered = true
	finished = false
	_t = 0.0
	_signals_on = true
	_blink_t = 0.0
	_tail_cleared = false
	_raise_t = -1.0
	_train_started = false
	_train_stopped = false
	_train_front_x = -90.0
	_train_root.position.x = _train_front_x
	_train_root.visible = true
	_horn_played = false
	_barrier_shape.set_deferred("disabled", false)
	sequence_started.emit()


func is_interference_active() -> bool:
	if not triggered or finished:
		return false
	if _raise_t < 0.0:
		return true
	return _t < _raise_t + 2.4


func debug_place_train(front_x: float) -> void:
	## Только для отладочных скриншотов: ставит состав и опущенный шлагбаум.
	triggered = true
	finished = false
	_t = 10.0
	_signals_on = true
	_blink_t = 0.0
	_train_started = true
	_train_stopped = false
	_tail_cleared = false
	_raise_t = -1.0
	_horn_played = true
	_train_front_x = front_x
	_train_root.visible = true
	_train_root.position.x = front_x
	_near_pivot.rotation.z = 0.0
	_far_pivot.rotation.z = 0.0
	_barrier_shape.set_deferred("disabled", false)


func _set_red_lamp(mat: ShaderMaterial, halo: MeshInstance3D, on: bool) -> void:
	if mat != null:
		mat.set_shader_parameter("energy", 2.5 if on else 0.06)
	if halo != null:
		halo.visible = on


func _process(delta: float) -> void:
	# Движение состава и звук работают и после поднятия шлагбаума (поезд уходит в туман).
	if triggered:
		_t += delta
		# стрелы шлагбаумов
		var lowering := clampf(_t / 1.6, 0.0, 1.0)
		var e := lowering * lowering * (3.0 - 2.0 * lowering)
		var near_angle := lerp_angle(_near_raised, 0.0, e)
		var far_angle := lerp_angle(_far_raised, 0.0, e)
		if _tail_cleared and _raise_t >= 0.0:
			var rk := clampf((_t - _raise_t) / 1.9, 0.0, 1.0)
			var re := rk * rk * (3.0 - 2.0 * rk)
			near_angle = lerp_angle(0.0, _near_raised, re)
			far_angle = lerp_angle(0.0, _far_raised, re)
			if rk >= 1.0 and not finished:
				finished = true
				_signals_on = false
		_near_pivot.rotation.z = near_angle
		_far_pivot.rotation.z = far_angle

		# поезд
		if not _train_started and _t >= 1.7:
			_train_started = true
		if _train_started and not _train_stopped:
			_train_front_x += _train_speed * delta
			_train_root.position.x = _train_front_x
			if not _tail_cleared and (_train_front_x - _train_len) > 4.0:
				_tail_cleared = true
				_raise_t = _t
				_barrier_shape.set_deferred("disabled", true)
			if _train_front_x > 235.0:
				_train_stopped = true
				_train_root.visible = false
		if _t >= 1.55 and not _horn_played:
			_horn_played = true
			if _horn.stream != null:
				_horn.play()

		# мигающие сигналы
		_blink_t += delta
		var phase := int(_blink_t / 0.55) % 2
		_set_red_lamp(_mat_red_l, _halo_l, _signals_on and phase == 0)
		_set_red_lamp(_mat_red_r, _halo_r, _signals_on and phase == 1)
		_red_light.visible = _signals_on
		if _signals_on:
			_red_light.light_energy = 0.55 if phase == 0 else 0.14
		else:
			_red_light.light_energy = 0.0

	# звук колёс (затухает, когда состав уходит)
	if _clatter != null and _clatter.stream != null:
		if _train_started and not _train_stopped:
			if not _clatter.playing:
				_clatter.volume_db = -40.0
				_clatter.play()
			var center_x := _train_front_x - _train_len * 0.5
			var target := lerpf(-3.0, -26.0, clampf((absf(center_x) - 8.0) / 55.0, 0.0, 1.0))
			_clatter.volume_db = lerpf(_clatter.volume_db, target, 1.0 - exp(-2.5 * delta))
		elif _clatter.playing:
			_clatter.volume_db = lerpf(_clatter.volume_db, -50.0, 1.0 - exp(-2.0 * delta))
			if _clatter.volume_db < -45.0:
				_clatter.stop()
