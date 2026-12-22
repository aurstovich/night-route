class_name InteractionController
extends RefCounted
## Контроллер взаимодействий «Ночного рейса»: разбирает нажатия клавиш в рейсе
## (в кабине и на ногах), решает, какое действие доступно (ключи и зажигание,
## завершение рейса, разговор с незнакомцем, буксир, глушение двигателя, посадка
## в фургон), и собирает текст подсказки внизу экрана. Состояние рейса — в
## RunDirector, пешая часть — в FootController, мир — в World.

var world: World


func setup(w: World) -> void:
	world = w


# ================================================================ ВВОД
func handle_action_input(event: InputEvent) -> bool:
	## Обработка действий рейса; вызывается из Main (мир находится в SubViewport).
	var director := world.director
	if world.mode != World.Mode.RUN or director.dialog_active or director.run_finished_flag:
		return false
	if world.presence == World.Presence.EXITING or world.presence == World.Presence.ENTERING:
		return false
	if world.presence == World.Presence.ON_FOOT:
		if event.is_action_pressed("interact"):
			if world.foot.near_driver_door():
				world.foot.start_enter()
			return true
		if event.is_action_pressed("jump"):
			world.foot.try_jump()
			return true
		return false
	var van := world.van
	if event.is_action_pressed("exit_vehicle"):
		world.foot.request_exit()
		return true
	if event.is_action_pressed("interact"):
		on_interact()
		return true
	elif event.is_action_pressed("gear_1"):
		_try_gear(1)
		return true
	elif event.is_action_pressed("gear_2"):
		_try_gear(2)
		return true
	elif event.is_action_pressed("gear_3"):
		_try_gear(3)
		return true
	elif event.is_action_pressed("gear_4"):
		_try_gear(4)
		return true
	elif event.is_action_pressed("gear_reverse"):
		_try_gear(-1)
		return true
	elif event.is_action_pressed("gear_neutral"):
		_try_gear(0)
		return true
	elif event.is_action_pressed("lights"):
		if van.engine_on:
			van.toggle_lights()
		return true
	elif event.is_action_pressed("radio"):
		if van.engine_on or van.key_state >= 2:
			world.radio.cycle_wave()
		return true
	elif event.is_action_pressed("wipers"):
		if van.engine_on:
			van.toggle_wipers()
		return true
	elif event.is_action_pressed("transfer_mode"):
		if van.controls_enabled:
			if van.linear_velocity.length() > 0.8 or absf(van.forward_speed) > 0.8:
				van.warning.emit("Остановитесь, чтобы переключить раздатку")
			else:
				van.cycle_transfer_mode()
		return true
	elif event.is_action_pressed("choke"):
		if van.controls_enabled:
			van.toggle_choke()
		return true
	elif event.is_action_pressed("reset_vehicle"):
		world._reset_van_from_stuck()
		return true
	return false


func _try_gear(g: int) -> void:
	if not world.van.controls_enabled:
		return
	world.van.shift_to(g)


func on_interact() -> void:
	## Действие по E в кабине: ключи/зажигание, финиш, разговор, буксир, заглушить.
	var van := world.van
	var director := world.director
	var stalled := world.stalled
	if van.is_starting():
		return
	if not van.engine_on:
		match van.key_state:
			0:
				van.take_keys()
			1:
				van.insert_key()
			_:
				van.start_engine()
		return
	if near_dest_for_finish():
		director.finish_run()
		return
	if can_talk_to_stranger():
		director.start_stranger_dialog()
		return
	if can_tow_car():
		stalled.attach_tow(van)
		if stalled.is_rope_attached():
			world.radio.request_voice("stranger_4", World.STRANGER_SPEAKER, World.TEXT_STRANGER_HOOKED, 0.25)
		return
	if stalled != null and stalled.is_rope_attached() and van.linear_velocity.length() < 0.5:
		stalled.detach_tow()
		return
	if van.linear_velocity.length() < 0.7:
		van.stop_engine()
		van.controls_enabled = true


# ================================================================ УСЛОВИЯ ДЕЙСТВИЙ
func near_dest_for_finish() -> bool:
	if not world.director.ignition_started:
		return false
	var d := Vector2(world.van.global_position.x - world._dest_point.x, world.van.global_position.z - world._dest_point.z).length()
	if d > 9.5:
		return false
	return world.van.linear_velocity.length() < 0.95


func can_tow_car() -> bool:
	## Взять легковушку на буксир можно после разговора с водителем, стоя рядом с ней.
	var stalled := world.stalled
	var director := world.director
	if stalled == null or not director.stalled_talked or director.dialog_active or director._passed_branch or director.run_finished_flag:
		return false
	if not stalled.is_inside_tree() or stalled.tow_finished or stalled.is_rope_attached():
		return false
	if world.van.linear_velocity.length() > 0.9:
		return false
	return stalled.can_attach_tow(world.van)


func can_talk_to_stranger() -> bool:
	var stalled := world.stalled
	var director := world.director
	if stalled == null or director.stalled_talked or director._passed_branch or director.dialog_active:
		return false
	if not stalled.is_inside_tree():
		return false
	var d := Vector2(world.van.global_position.x - stalled.man_world_pos.x, world.van.global_position.z - stalled.man_world_pos.z).length()
	if d > 15.0:
		return false
	if world.s_van < world._s_stalled - 30.0 or world.s_van > world._s_stalled + 40.0:
		return false
	return world.van.linear_velocity.length() < 1.0


# ================================================================ ПОДСКАЗКА
func compute_prompt() -> String:
	var director := world.director
	if director.dialog_active or director.run_finished_flag or world.mode != World.Mode.RUN:
		return ""
	if world.presence == World.Presence.EXITING or world.presence == World.Presence.ENTERING:
		return ""
	if world.presence == World.Presence.ON_FOOT:
		if world.foot.near_driver_door():
			return "[E]  Сесть за руль"
		return ""
	var van := world.van
	if not van.engine_on:
		if van.is_starting():
			return "Удерживайте [E] — стартер крутит…"
		match van.key_state:
			0:
				return "[E]  Взять ключи с панели     [C]  Выйти из машины"
			1:
				return "[E]  Вставить ключ в зажигание     [C]  Выйти из машины"
			_:
				return "[E]  Завести двигатель (удерживайте)     [C]  Выйти из машины"
	if near_dest_for_finish():
		return "[E]  Завершить рейс"
	if can_talk_to_stranger():
		return "[E]  Открыть окно и поговорить"
	if can_tow_car():
		return "[E]  Взять машину на буксир"
	var stalled := world.stalled
	if stalled != null and stalled.is_rope_attached() and van.linear_velocity.length() < 0.5:
		return "[E]  Отцепить трос"
	if van.linear_velocity.length() < 0.35:
		return "[E]  Заглушить двигатель     [C]  Выйти из машины"
	return ""
