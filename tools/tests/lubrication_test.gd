extends SceneTree
## Проверка системы смазки двигателя (VanLubrication) и её подключения к Van
## (запуск: godot --headless --fixed-fps 60 --path . -s res://tools/tests/lubrication_test.gd):
##  1) нормальный начальный уровень и исходное состояние после reset_cold();
##  2) появление давления после запуска и логика контрольной лампы;
##  3) зависимость давления от оборотов;
##  4) собственная температура масла: медленный прогрев/остывание, влияние на давление;
##  5) падение давления при низком и критическом уровне масла;
##  6) постепенное снижение уровня, утечка и ограничение уровня;
##  7) гистерезис лампы, сброс состояния, debug_set_running() и износ (condition).
## Связка с Van (жизненный цикл и лампа на щитке) проверяется планом --plan=lubetest.

const DT := 1.0 / 60.0


func _initialize() -> void:
	_run.call_deferred()


func _sim(lub: VanLubrication, seconds: float, rpm: float, engine_on: bool, ignition_on: bool = true) -> void:
	var n := int(round(seconds / DT))
	for _i in n:
		lub.update(DT, rpm, engine_on, ignition_on)


func _run() -> void:
	var ok := true
	var lub := VanLubrication.new()

	# 1) нормальный начальный уровень и исходное состояние
	lub.reset_cold()
	var p1: bool = lub.oil_level_l == VanLubrication.OIL_CAPACITY_L and is_equal_approx(lub.oil_level_frac, 1.0) \
		and is_equal_approx(lub.oil_temp_c, VanLubrication.OIL_TEMP_AMBIENT_C) and lub.oil_pressure_bar == 0.0 \
		and not lub.low_pressure_lamp and lub.state == VanLubrication.State.OFF \
		and lub.leak_rate_l_per_s == 0.0 and is_equal_approx(lub.condition, 1.0)
	print("[LUBE] reset: level=%.2f/%.2f temp=%.1f p=%.2f lamp=%s state=%d" % [lub.oil_level_l, lub.nominal_volume_l, lub.oil_temp_c, lub.oil_pressure_bar, str(lub.low_pressure_lamp), lub.state])
	ok = ok and p1

	# 2) лампа при зажигании и появление давления после запуска
	lub.update(DT, 0.0, false, false)
	var lamp_off_ign := not lub.low_pressure_lamp
	lub.update(DT, 0.0, false, true)
	var lamp_on_ign := lub.low_pressure_lamp and lub.oil_pressure_bar == 0.0 and lub.state == VanLubrication.State.OFF
	lub.update(DT, 1600.0, true, true)
	var p_first := lub.oil_pressure_bar
	_sim(lub, 0.5, 1600.0, true)
	var p_half := lub.oil_pressure_bar
	var lamp_half := lub.low_pressure_lamp
	_sim(lub, 1.5, 800.0, true)
	var p_idle_cold := lub.oil_pressure_bar
	var p2: bool = lamp_off_ign and lamp_on_ign and p_first > 0.0 and p_first < 1.0 \
		and p_half > 1.5 and not lamp_half and p_idle_cold > 2.0 and p_idle_cold < VanLubrication.PRESSURE_MAX_BAR \
		and not lub.low_pressure_lamp and lub.state == VanLubrication.State.NORMAL
	print("[LUBE] start: first=%.2f half=%.2f idle_cold=%.2f lamp_ign_off=%s lamp_ign_on=%s lamp_run=%s state=%d" % [p_first, p_half, p_idle_cold, str(lamp_off_ign), str(lamp_on_ign), str(lub.low_pressure_lamp), lub.state])
	ok = ok and p2

	# 3) зависимость давления от оборотов (на прогретом масле)
	lub.debug_set_running()
	var p_idle_hot0 := lub.oil_pressure_bar
	_sim(lub, 2.0, 800.0, true)
	var p_idle_hot := lub.oil_pressure_bar
	_sim(lub, 3.0, 2500.0, true)
	var p_mid := lub.oil_pressure_bar
	_sim(lub, 3.0, 4200.0, true)
	var p_high := lub.oil_pressure_bar
	var p3: bool = p_idle_hot > 0.8 and p_idle_hot < 1.3 and p_mid > p_idle_hot * 2.0 and p_high > p_mid \
		and p_high <= VanLubrication.PRESSURE_MAX_BAR + 0.01 and p_high > 4.5
	print("[LUBE] rpm: idle_hot=%.2f mid2500=%.2f high4200=%.2f (cap=%.1f)" % [p_idle_hot, p_mid, p_high, VanLubrication.PRESSURE_MAX_BAR])
	ok = ok and p3

	# 4) собственная температура масла: медленнее охлаждающей жидкости, влияет на давление
	var oil := VanLubrication.new()
	oil.reset_cold()
	_sim(oil, 2.0, 800.0, true)
	var p_cold_idle := oil.oil_pressure_bar
	_sim(oil, 18.0, 800.0, true)
	var oil20 := oil.oil_temp_c
	# для сравнения — прогрев охлаждающей жидкости в VanPowertrain за те же 20 с
	var pt := VanPowertrain.new()
	pt.begin_start()
	for _i in 200:
		pt.update(DT, 0.0, 0.0, true, true, 0.0, 0.0, 0.0, false, false, false)
	var cranked := pt.engine_on
	for _i in 1200:
		pt.update(DT, 0.0, 0.0, false, true, 0.0, 0.0, 0.0, false, false, false)
	var coolant_ready := pt.coolant_temp >= VanPowertrain.TEMP_READY
	var oil_warm := VanLubrication.new()
	oil_warm.reset_cold()
	_sim(oil_warm, 20.0, 800.0, true)
	var oil20b := oil_warm.oil_temp_c
	_sim(oil_warm, 80.0, 800.0, true)
	var oil100 := oil_warm.oil_temp_c
	var p_warm_after100 := oil_warm.oil_pressure_bar
	# остывание: 60 с на заглушенном двигателе
	_sim(oil_warm, 60.0, 0.0, false, false)
	var oil_cooled := oil_warm.oil_temp_c
	var p4: bool = p_cold_idle > p_idle_hot * 1.7 and cranked and coolant_ready \
		and oil20 > VanLubrication.OIL_TEMP_AMBIENT_C + 15.0 and oil20 < 40.0 and is_equal_approx(oil20, oil20b) \
		and oil100 > 80.0 and p_warm_after100 < p_cold_idle * 0.7 \
		and oil_cooled < oil100 and oil_cooled > oil100 - 15.0
	print("[LUBE] temp: idle_cold_p=%.2f idle_hot_p=%.2f coolant_ready_20s=%s cranked=%s oil20=%.1f oil100=%.1f oil_cooled60=%.1f p_after100=%.2f" % [p_cold_idle, p_idle_hot, str(coolant_ready), str(cranked), oil20, oil100, oil_cooled, p_warm_after100])
	ok = ok and p4

	# 5) падение давления при низком и критическом уровне масла
	var low := VanLubrication.new()
	low.debug_set_running()
	low.oil_level_l = 1.0
	_sim(low, 3.0, 800.0, true)
	var p_low := low.oil_pressure_bar
	var lamp_low := low.low_pressure_lamp
	var state_low := low.state
	low.oil_level_l = 0.4
	_sim(low, 3.0, 800.0, true)
	var p_crit := low.oil_pressure_bar
	var lamp_crit := low.low_pressure_lamp
	var state_crit := low.state
	var low_level := VanLubrication.new()
	low_level.debug_set_running()
	low_level.oil_level_l = 1.5
	_sim(low_level, 3.0, 800.0, true)
	var p_lowlevel := low_level.oil_pressure_bar
	var p5: bool = p_low > 0.15 and p_low < 0.5 and lamp_low and state_low == VanLubrication.State.LOW_PRESSURE \
		and p_crit < 0.05 and lamp_crit and state_crit == VanLubrication.State.CRITICAL \
		and p_lowlevel > 0.8 and p_lowlevel < p_idle_hot and not low_level.low_pressure_lamp and low_level.state == VanLubrication.State.LOW_LEVEL
	print("[LUBE] level: 1.0L p=%.2f lamp=%s state=%d | 0.4L p=%.2f lamp=%s state=%d | 1.5L p=%.2f lamp=%s state=%d" % [p_low, str(lamp_low), state_low, p_crit, str(lamp_crit), state_crit, p_lowlevel, str(low_level.low_pressure_lamp), low_level.state])
	ok = ok and p5

	# 6) расход, утечка и ограничение уровня
	var lvl := VanLubrication.new()
	lvl.debug_set_running()
	var l0 := lvl.oil_level_l
	_sim(lvl, 300.0, 800.0, true)
	var burn := l0 - lvl.oil_level_l
	var lvl2 := VanLubrication.new()
	lvl2.debug_set_running()
	lvl2.set_leak_rate(0.005)
	_sim(lvl2, 100.0, 0.0, false, false)
	var leaked := lvl2.oil_level_l
	lvl2.set_leak_rate(-1.0)
	var neg_leak := lvl2.leak_rate_l_per_s
	lvl2.oil_level_l = 999.0
	var clamp_hi := lvl2.oil_level_l
	lvl2.oil_level_l = -5.0
	var clamp_lo := lvl2.oil_level_l
	lvl2.set_leak_rate(0.01)
	_sim(lvl2, 1000.0, 0.0, false, false)
	var clamp_run := lvl2.oil_level_l
	var p6: bool = burn > 0.005 and burn < 0.02 and is_equal_approx(leaked, l0 - 0.5) \
		and neg_leak == 0.0 and clamp_hi == VanLubrication.OIL_CAPACITY_L and clamp_lo == 0.0 and clamp_run == 0.0
	print("[LUBE] level_flow: burn300=%.4fL leaked100=%.2fL neg_leak=%.1f clamp=%s..%s drained=%.2f" % [burn, leaked, neg_leak, str(clamp_hi), str(clamp_lo), clamp_run])
	ok = ok and p6

	# 7) гистерезис лампы, сброс, debug_set_running, износ
	var h := VanLubrication.new()
	h.debug_set_running()
	h.oil_level_l = 1.0
	_sim(h, 3.0, 800.0, true)
	var h_on := h.low_pressure_lamp
	h.oil_level_l = 1.25   # давление между порогами включения и выключения
	_sim(h, 3.0, 800.0, true)
	var p_mid_hyst := h.oil_pressure_bar
	var h_stays_on := h.low_pressure_lamp
	h.oil_level_l = 1.6
	_sim(h, 3.0, 800.0, true)
	var h_off := not h.low_pressure_lamp
	# выключение зажигания гасит лампу, включение без двигателя — зажигает
	h.oil_level_l = 0.5
	_sim(h, 2.0, 800.0, true)
	var h_low_on := h.low_pressure_lamp
	h.update(DT, 800.0, true, false)
	var h_ign_off := not h.low_pressure_lamp
	h.update(DT, 0.0, false, true)
	var h_ign_on_off_engine := h.low_pressure_lamp
	# износ системы снижает давление
	var wear := VanLubrication.new()
	wear.debug_set_running()
	wear.condition = 0.1
	_sim(wear, 3.0, 800.0, true)
	var p_wear := wear.oil_pressure_bar
	var wear_lamp := wear.low_pressure_lamp
	# сброс после «грязного» состояния
	h.oil_temp_c = 70.0
	h.set_leak_rate(0.01)
	h.condition = 0.5
	h.reset_cold()
	var reset_ok: bool = h.oil_level_l == VanLubrication.OIL_CAPACITY_L and is_equal_approx(h.oil_temp_c, VanLubrication.OIL_TEMP_AMBIENT_C) \
		and h.oil_pressure_bar == 0.0 and not h.low_pressure_lamp and h.state == VanLubrication.State.OFF \
		and h.leak_rate_l_per_s == 0.0 and is_equal_approx(h.condition, 1.0)
	wear.debug_set_running()
	var dbg_ok: bool = wear.oil_level_l == VanLubrication.OIL_CAPACITY_L and is_equal_approx(wear.oil_temp_c, VanLubrication.OIL_TEMP_OPERATING_C) \
		and wear.oil_pressure_bar > 0.9 and wear.oil_pressure_bar < 1.2 and not wear.low_pressure_lamp and wear.state == VanLubrication.State.NORMAL
	var p7: bool = h_on and h_stays_on and p_mid_hyst > VanLubrication.LOW_PRESSURE_ON_BAR and p_mid_hyst < VanLubrication.LOW_PRESSURE_OFF_BAR \
		and h_off and h_low_on and h_ign_off and h_ign_on_off_engine \
		and p_wear > 0.3 and p_wear < p_idle_hot * 0.6 and wear_lamp and reset_ok and dbg_ok
	print("[LUBE] lamp/wear: on=%s stays_on(p=%.2f)=%s off=%s ign_off=%s ign_on_stopped=%s wear_p=%.2f wear_lamp=%s reset=%s debug=%s" % [str(h_on), p_mid_hyst, str(h_stays_on), str(h_off), str(h_ign_off), str(h_ign_on_off_engine), p_wear, str(wear_lamp), str(reset_ok), str(dbg_ok)])
	ok = ok and p7

	print("[LUBE] RESULT ok=", ok)
	quit(0 if ok else 1)
