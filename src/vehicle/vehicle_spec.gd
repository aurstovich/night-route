class_name VehicleSpec
extends Resource
## Техническая спецификация модификации автомобиля: конструкция и характеристики.
## Только данные: спецификация не хранит динамическое состояние (обороты, уровень
## масла, заряд АКБ и т. п.) и на этом этапе не подключена к физическим расчётам.
##
## Название конфигурации хранится в стандартном свойстве Resource.resource_name.
## Достоверность значимых характеристик — в словаре `confidence`: ключ — имя
## свойства, значение — enum Confidence. Отсутствие ключа означает UNKNOWN.
## Политика достоверности:
##  - UNKNOWN — значение не установлено; поля оставлены со значениями по
##    умолчанию (0 / 0.0 / "" / false / пустой массив) и не должны
##    использоваться в расчётах до уточнения;
##  - PRELIMINARY — предварительное или ориентировочное значение, требует проверки;
##  - GAMEPLAY_ASSUMPTION — значение принято в проектной базовой конфигурации
##    (техническом задании), но не подтверждено заводской документацией;
##  - FACTORY_CONFIRMED — значение подтверждено технической документацией
##    (руководством/паспортом изготовителя).
##
## validate() проверяет логическую согласованность данных и возвращает
## {"errors": PackedStringArray, "warnings": PackedStringArray}. Неизвестные
## поля (UNKNOWN) не считаются ошибкой, если оставлены пустыми/нулевыми.
## Мощность engine_power_hp задаётся в метрических лошадиных силах
## (1 л.с. = 735,49875 Вт); крутящий момент — в Н·м.

enum Confidence { UNKNOWN = 0, PRELIMINARY = 1, GAMEPLAY_ASSUMPTION = 2, FACTORY_CONFIRMED = 3 }

const METRIC_HP_TO_WATT := 735.49875

const CONFIDENCE_LABELS := {
	Confidence.UNKNOWN: "неизвестно",
	Confidence.PRELIMINARY: "предварительно",
	Confidence.GAMEPLAY_ASSUMPTION: "проектное допущение",
	Confidence.FACTORY_CONFIRMED: "подтверждено документацией",
}

# Поля, которые должны быть положительными, если известны (и не могут быть отрицательными).
const POSITIVE_FLOAT_FIELDS: Array[String] = [
	"curb_weight_kg", "gross_weight_kg", "wheelbase_mm", "length_mm", "width_mm",
	"engine_displacement_cm3", "engine_power_hp", "engine_power_rpm", "engine_torque_nm",
	"engine_torque_rpm_min", "engine_torque_rpm_max", "engine_compression_ratio",
	"engine_bore_mm", "engine_stroke_mm", "engine_idle_rpm", "engine_redline_rpm",
	"engine_inertia_kg_m2",
	"fuel_tank_capacity_l", "gearbox_reverse_ratio", "clutch_max_torque_nm",
	"front_final_drive_ratio", "rear_final_drive_ratio", "recommended_tire_pressure_kpa",
	"drivetrain_efficiency", "brake_front_bias", "wheel_radius_m",
	"nominal_voltage_v", "battery_capacity_ah", "generator_power_w",
]
const POSITIVE_INT_FIELDS: Array[String] = [
	"engine_cylinders", "fuel_tank_count", "gearbox_forward_gears", "brake_circuits",
]
const TEXT_FIELDS: Array[String] = [
	"vehicle_model", "production_period",
	"engine_model", "engine_layout", "engine_type", "engine_firing_order", "engine_fuel_system",
	"fuel_type", "fuel_supply_type",
	"gearbox_type", "gearbox_sync_type",
	"front_axle_type", "rear_axle_type", "differential_type", "front_joint_type",
	"front_suspension_type", "rear_suspension_type", "spring_type", "shock_absorber_type", "wheel_size",
	"steering_type",
	"service_brake_type", "brake_mechanism_type", "parking_brake_type",
	"grounding_type", "generator_model",
]
const ARRAY_FIELDS: Array[String] = [
	"gearbox_gear_ratios", "transfer_ratios", "drive_modes",
	"engine_torque_curve_rpm", "engine_torque_curve_nm", "transfer_front_modes",
]
const DICTIONARY_FIELDS: Array[String] = ["transfer_mode_ratios"]
const BOOLEAN_FIELDS: Array[String] = [
	"has_transfer_case", "has_selectable_front_axle", "has_center_differential",
	"has_second_fuel_type", "has_lpg", "has_locking_differentials",
	"has_power_steering", "has_vacuum_booster",
]

# ================================================================ ОБЩАЯ ИНФОРМАЦИЯ
@export_group("Общая информация")
@export var vehicle_model: String = ""
@export var description: String = ""
@export var production_period: String = ""
@export var curb_weight_kg: float = 0.0
@export var gross_weight_kg: float = 0.0
@export var wheelbase_mm: float = 0.0
@export var length_mm: float = 0.0
@export var width_mm: float = 0.0

# ================================================================ ДВИГАТЕЛЬ
@export_group("Двигатель")
@export var engine_model: String = ""
@export var engine_displacement_cm3: float = 0.0
@export var engine_cylinders: int = 0
@export var engine_layout: String = ""
@export var engine_type: String = ""
@export var engine_power_hp: float = 0.0
@export var engine_power_rpm: float = 0.0
@export var engine_torque_nm: float = 0.0
@export var engine_torque_rpm_min: float = 0.0
@export var engine_torque_rpm_max: float = 0.0
@export var engine_compression_ratio: float = 0.0
@export var engine_firing_order: String = ""
@export var engine_fuel_system: String = ""
@export var engine_bore_mm: float = 0.0
@export var engine_stroke_mm: float = 0.0
## Обороты холостого хода и максимальные обороты (порог отсекателя), об/мин.
@export var engine_idle_rpm: float = 0.0
@export var engine_redline_rpm: float = 0.0
## Опорные точки кривой момента при полностью открытом дросселе:
## обороты (об/мин) и соответствующий момент (Н·м), строго по возрастанию.
@export var engine_torque_curve_rpm: PackedFloat32Array = PackedFloat32Array()
@export var engine_torque_curve_nm: PackedFloat32Array = PackedFloat32Array()
## Момент инерции вращающихся масс двигателя (коленвал, маховик и т. п.), кг·м².
@export var engine_inertia_kg_m2: float = 0.0

# ================================================================ ТОПЛИВНАЯ СИСТЕМА
@export_group("Топливная система")
@export var fuel_type: String = ""
@export var fuel_supply_type: String = ""
@export var fuel_tank_count: int = 0
@export var fuel_tank_capacity_l: float = 0.0
@export var has_second_fuel_type: bool = false
@export var has_lpg: bool = false

# ================================================================ СЦЕПЛЕНИЕ
@export_group("Сцепление")
## Максимальный момент, передаваемый сцеплением, Н·м (0 — неизвестно).
@export var clutch_max_torque_nm: float = 0.0

# ================================================================ КОРОБКА ПЕРЕДАЧ
@export_group("Коробка передач")
@export var gearbox_type: String = ""
@export var gearbox_forward_gears: int = 0
@export var gearbox_gear_ratios: PackedFloat32Array = PackedFloat32Array()
@export var gearbox_reverse_ratio: float = 0.0
@export var gearbox_sync_type: String = ""

# ================================================================ РАЗДАТОЧНАЯ КОРОБКА
@export_group("Раздаточная коробка")
@export var has_transfer_case: bool = false
@export var transfer_ratios: PackedFloat32Array = PackedFloat32Array()
@export var has_selectable_front_axle: bool = false
@export var drive_modes: PackedStringArray = PackedStringArray()
## Явная карта «режим привода → передаточное число раздатки».
@export var transfer_mode_ratios: Dictionary = {}
## Режимы, в которых подключён передний мост.
@export var transfer_front_modes: PackedStringArray = PackedStringArray()
@export var has_center_differential: bool = false

# ================================================================ ТРАНСМИССИЯ (ОБЩЕЕ)
@export_group("Трансмиссия")
## Общий КПД трансмиссии 0..1 (0 — неизвестно).
@export var drivetrain_efficiency: float = 0.0

# ================================================================ МОСТЫ
@export_group("Мосты")
@export var front_axle_type: String = ""
@export var rear_axle_type: String = ""
@export var front_final_drive_ratio: float = 0.0
@export var rear_final_drive_ratio: float = 0.0
@export var differential_type: String = ""
@export var has_locking_differentials: bool = false
@export var front_joint_type: String = ""

# ================================================================ ПОДВЕСКА И КОЛЁСА
@export_group("Подвеска и колёса")
@export var front_suspension_type: String = ""
@export var rear_suspension_type: String = ""
@export var spring_type: String = ""
@export var shock_absorber_type: String = ""
@export var wheel_size: String = ""
@export var recommended_tire_pressure_kpa: float = 0.0
@export var wheel_radius_m: float = 0.0

# ================================================================ РУЛЕВОЕ УПРАВЛЕНИЕ
@export_group("Рулевое управление")
@export var steering_type: String = ""
@export var has_power_steering: bool = false

# ================================================================ ТОРМОЗА
@export_group("Тормоза")
@export var service_brake_type: String = ""
@export var brake_circuits: int = 0
@export var brake_mechanism_type: String = ""
@export var has_vacuum_booster: bool = false
@export var parking_brake_type: String = ""
## Доля тормозного усилия рабочей системы на переднюю ось, 0..1 (0.5 — поровну).
@export var brake_front_bias: float = 0.0

# ================================================================ ЭЛЕКТРИКА
@export_group("Электрика")
@export var nominal_voltage_v: float = 0.0
@export var grounding_type: String = ""
@export var battery_capacity_ah: float = 0.0
@export var generator_model: String = ""
@export var generator_power_w: float = 0.0

# ================================================================ ДОСТОВЕРНОСТЬ
@export_group("Достоверность")
## Словарь «имя свойства → Confidence». Отсутствующие ключи — UNKNOWN.
@export var confidence: Dictionary = {}


func get_confidence(property: StringName) -> int:
	var key := String(property)
	if confidence.has(key):
		return clampi(int(confidence[key]), Confidence.UNKNOWN, Confidence.FACTORY_CONFIRMED)
	return Confidence.UNKNOWN


func set_confidence(property: StringName, level: int) -> void:
	var key := String(property)
	var lvl := clampi(level, Confidence.UNKNOWN, Confidence.FACTORY_CONFIRMED)
	if lvl == Confidence.UNKNOWN:
		confidence.erase(key)
	else:
		confidence[key] = lvl


func is_known(property: StringName) -> bool:
	return get_confidence(property) != Confidence.UNKNOWN


func confidence_label(property: StringName) -> String:
	return CONFIDENCE_LABELS.get(get_confidence(property), "неизвестно")


func validate() -> Dictionary:
	## Проверяет логическую согласованность спецификации.
	## Возвращает {"errors": PackedStringArray, "warnings": PackedStringArray}.
	## Ошибки — противоречия и недопустимые значения; предупреждения — пробелы
	## и подозрительные сочетания, не делающие спецификацию недействительной.
	var errors := PackedStringArray()
	var warnings := PackedStringArray()

	# --- Известные поля должны иметь допустимые значения; отрицательные недопустимы всегда
	for prop in POSITIVE_FLOAT_FIELDS:
		var v := float(get(prop))
		if is_nan(v) or is_inf(v) or v < 0.0:
			errors.append("Поле %s: недопустимое значение %s (ожидается положительное число)" % [prop, str(v)])
		elif is_known(prop) and v <= 0.0:
			errors.append("Поле %s помечено как известное (%s), но не заполнено (значение %s)" % [prop, confidence_label(prop), str(v)])
		elif not is_known(prop) and v > 0.0:
			warnings.append("Поле %s заполнено (%s), но достоверность UNKNOWN — укажите уровень достоверности" % [prop, str(v)])
	for prop in POSITIVE_INT_FIELDS:
		var v := int(get(prop))
		if v < 0:
			errors.append("Поле %s: недопустимое значение %d (ожидается целое положительное число)" % [prop, v])
		elif is_known(prop) and v <= 0:
			errors.append("Поле %s помечено как известное (%s), но не заполнено (значение %d)" % [prop, confidence_label(prop), v])
		elif not is_known(prop) and v > 0:
			warnings.append("Поле %s заполнено (%d), но достоверность UNKNOWN — укажите уровень достоверности" % [prop, v])
	for prop in TEXT_FIELDS:
		if is_known(prop) and str(get(prop)).strip_edges() == "":
			errors.append("Поле %s помечено как известное (%s), но не заполнено" % [prop, confidence_label(prop)])
	for prop in ARRAY_FIELDS:
		var arr = get(prop)
		var sz: int = arr.size() if arr != null else 0
		if is_known(prop) and sz == 0:
			errors.append("Поле %s помечено как известное (%s), но массив пуст" % [prop, confidence_label(prop)])
	for prop in BOOLEAN_FIELDS:
		if bool(get(prop)) and not is_known(prop):
			warnings.append("Поле %s установлено в true, но достоверность UNKNOWN — укажите уровень достоверности" % prop)
	for prop in DICTIONARY_FIELDS:
		var dict_value = get(prop)
		if not (dict_value is Dictionary):
			errors.append("Поле %s: ожидается словарь" % prop)
		elif is_known(prop) and (dict_value as Dictionary).is_empty():
			errors.append("Поле %s помечено как известное (%s), но словарь пуст" % [prop, confidence_label(prop)])
	if drivetrain_efficiency > 1.0:
		errors.append("КПД трансмиссии (%s) должен быть в пределах 0..1" % str(drivetrain_efficiency))
	if brake_front_bias > 1.0:
		errors.append("Распределение тормозов brake_front_bias (%s) должно быть в пределах 0..1" % str(brake_front_bias))

	# --- КПП: число передач и передаточные числа
	var gears := gearbox_forward_gears
	var ratios := gearbox_gear_ratios
	if gears == 0 and ratios.size() > 0:
		errors.append("Указаны передаточные числа КПП (%d), но число передач вперёд не задано (0)" % ratios.size())
	elif gears > 0 and ratios.size() != gears:
		errors.append("Количество передаточных чисел КПП (%d) не совпадает с числом передач вперёд (%d)" % [ratios.size(), gears])
	for i in ratios.size():
		var r := ratios[i]
		if is_nan(r) or is_inf(r) or r <= 0.0:
			errors.append("Передаточное число КПП №%d должно быть положительным (сейчас %s)" % [i + 1, str(r)])

	# --- Раздаточная коробка и режимы привода
	var tr := transfer_ratios
	var modes := drive_modes
	if not has_transfer_case:
		if tr.size() > 0:
			errors.append("Раздаточная коробка отсутствует, но заданы передаточные числа раздатки (%d)" % tr.size())
		if has_selectable_front_axle:
			errors.append("Раздаточная коробка отсутствует, но заявлен подключаемый передний мост")
		if modes.size() > 0:
			errors.append("Раздаточная коробка отсутствует, но заданы режимы привода (%d)" % modes.size())
		if has_center_differential:
			errors.append("Раздаточная коробка отсутствует, но заявлен межосевой дифференциал")
	else:
		for i in tr.size():
			var r := tr[i]
			if is_nan(r) or is_inf(r) or r <= 0.0:
				errors.append("Передаточное число раздаточной коробки №%d должно быть положительным (сейчас %s)" % [i + 1, str(r)])
		if tr.size() == 0 and not is_known("transfer_ratios"):
			warnings.append("Раздаточная коробка заявлена, но передаточные числа не заданы")
		if modes.size() == 0 and not is_known("drive_modes"):
			warnings.append("Раздаточная коробка заявлена, но режимы привода не заданы")
		if has_selectable_front_axle and modes.size() == 1:
			warnings.append("Подключаемый передний мост заявлен, но указан только один режим привода")
	var seen_modes := {}
	for i in modes.size():
		var m := str(modes[i]).strip_edges()
		if m == "":
			errors.append("Режим привода №%d пуст" % [i + 1])
		elif seen_modes.has(m):
			errors.append("Режим привода «%s» указан повторно" % m)
		else:
			seen_modes[m] = true
	# --- Явная карта режимов раздатки и подключаемый передний мост
	var mode_ratios: Dictionary = transfer_mode_ratios
	var front_modes := transfer_front_modes
	if not has_transfer_case:
		if mode_ratios.size() > 0:
			errors.append("Раздаточная коробка отсутствует, но задана карта режимов привода (%d)" % mode_ratios.size())
		if front_modes.size() > 0:
			errors.append("Раздаточная коробка отсутствует, но указаны режимы с передним мостом (%d)" % front_modes.size())
	else:
		if mode_ratios.size() > 0:
			if not is_known("transfer_mode_ratios"):
				warnings.append("Карта режимов раздатки заполнена, но достоверность UNKNOWN — укажите уровень достоверности")
			var seen_ratio_modes := {}
			for key in mode_ratios.keys():
				var mk := str(key).strip_edges()
				if mk == "":
					errors.append("Карта режимов раздатки: пустой режим")
					continue
				if seen_ratio_modes.has(mk):
					errors.append("Карта режимов раздатки: режим «%s» указан повторно" % mk)
				seen_ratio_modes[mk] = true
				if seen_modes.size() > 0 and not seen_modes.has(mk):
					errors.append("Карта режимов раздатки: режим «%s» отсутствует в drive_modes" % mk)
				var rv: Variant = mode_ratios[key]
				if typeof(rv) != TYPE_FLOAT and typeof(rv) != TYPE_INT:
					errors.append("Карта режимов раздатки: для «%s» задано не числовое значение" % mk)
					continue
				var ratio_value := float(rv)
				if is_nan(ratio_value) or is_inf(ratio_value) or ratio_value <= 0.0:
					errors.append("Карта режимов раздатки: для «%s» передаточное число должно быть положительным (сейчас %s)" % [mk, str(rv)])
				elif tr.size() > 0:
					var matched := false
					for tr_value in tr:
						if is_equal_approx(float(tr_value), ratio_value):
							matched = true
							break
					if not matched:
						errors.append("Карта режимов раздатки: число %s для «%s» отсутствует в transfer_ratios" % [str(ratio_value), mk])
			for m in modes:
				var ms := str(m).strip_edges()
				if ms != "" and not seen_ratio_modes.has(ms):
					errors.append("Карта режимов раздатки: не задано число для режима «%s»" % ms)
		if front_modes.size() > 0:
			if not is_known("transfer_front_modes"):
				warnings.append("Режимы с передним мостом заполнены, но достоверность UNKNOWN — укажите уровень достоверности")
			var seen_front := {}
			for i in front_modes.size():
				var fm := str(front_modes[i]).strip_edges()
				if fm == "":
					errors.append("Режимы с передним мостом: элемент №%d пуст" % [i + 1])
				elif seen_front.has(fm):
					errors.append("Режимы с передним мостом: режим «%s» указан повторно" % fm)
				else:
					seen_front[fm] = true
					if seen_modes.size() > 0 and not seen_modes.has(fm):
						errors.append("Режимы с передним мостом: режим «%s» отсутствует в drive_modes" % fm)
			if has_selectable_front_axle and seen_modes.size() > 1 and seen_front.size() >= seen_modes.size():
				errors.append("Подключаемый передний мост: все режимы привода указаны с передним мостом")

	# --- Двигатель: объём vs диаметр/ход/цилиндры, обороты момента
	if engine_cylinders > 0 and engine_bore_mm > 0.0 and engine_stroke_mm > 0.0 and engine_displacement_cm3 > 0.0:
		var calc := PI * 0.25 * engine_bore_mm * engine_bore_mm * engine_stroke_mm * float(engine_cylinders) / 1000.0
		if absf(calc - engine_displacement_cm3) > maxf(25.0, engine_displacement_cm3 * 0.02):
			errors.append("Рабочий объём двигателя (%s см³) не согласуется с диаметром/ходом/числом цилиндров (расчёт %.1f см³)" % [str(engine_displacement_cm3), calc])
	if engine_torque_rpm_min > 0.0 and engine_torque_rpm_max > 0.0 and engine_torque_rpm_min > engine_torque_rpm_max:
		errors.append("Обороты максимального момента: минимум (%s) больше максимума (%s)" % [str(engine_torque_rpm_min), str(engine_torque_rpm_max)])
	if engine_idle_rpm > 0.0 and engine_redline_rpm > 0.0 and engine_idle_rpm >= engine_redline_rpm:
		errors.append("Обороты холостого хода (%s) должны быть меньше максимальных оборотов (%s)" % [str(engine_idle_rpm), str(engine_redline_rpm)])
	if engine_power_rpm > 0.0 and engine_redline_rpm > 0.0 and engine_power_rpm > engine_redline_rpm:
		errors.append("Обороты максимальной мощности (%s) выше максимальных оборотов (%s)" % [str(engine_power_rpm), str(engine_redline_rpm)])
	# --- Кривая момента: структура, монотонность и согласованность с опорными величинами
	var curve_rpm := engine_torque_curve_rpm
	var curve_nm := engine_torque_curve_nm
	if curve_rpm.size() != curve_nm.size():
		errors.append("Кривая момента: число точек оборотов (%d) не совпадает с числом значений момента (%d)" % [curve_rpm.size(), curve_nm.size()])
	for i in curve_rpm.size():
		var cr := curve_rpm[i]
		if is_nan(cr) or is_inf(cr) or cr <= 0.0:
			errors.append("Кривая момента: обороты точки №%d должны быть положительными (сейчас %s)" % [i + 1, str(cr)])
		elif i > 0 and cr <= curve_rpm[i - 1]:
			errors.append("Кривая момента: обороты должны строго возрастать (точка №%d: %s после %s)" % [i + 1, str(cr), str(curve_rpm[i - 1])])
	for i in curve_nm.size():
		var ct := curve_nm[i]
		if is_nan(ct) or is_inf(ct) or ct < 0.0:
			errors.append("Кривая момента: момент точки №%d не может быть отрицательным (сейчас %s)" % [i + 1, str(ct)])
	if (curve_rpm.size() > 0 or curve_nm.size() > 0) and (not is_known("engine_torque_curve_rpm") or not is_known("engine_torque_curve_nm")):
		warnings.append("Кривая момента заполнена, но достоверность engine_torque_curve_rpm/engine_torque_curve_nm не указана")
	if curve_rpm.size() > 0 and curve_rpm.size() == curve_nm.size():
		if engine_torque_nm > 0.0:
			var max_curve_torque := 0.0
			for ct in curve_nm:
				max_curve_torque = maxf(max_curve_torque, ct)
			var torque_tol := maxf(1.0, engine_torque_nm * 0.02)
			if absf(max_curve_torque - engine_torque_nm) > torque_tol:
				errors.append("Максимум кривой момента (%.1f Н·м) не совпадает с engine_torque_nm (%.1f Н·м)" % [max_curve_torque, engine_torque_nm])
		if engine_power_hp > 0.0 and engine_power_rpm > 0.0:
			var expected_power_torque := engine_power_hp * METRIC_HP_TO_WATT / (2.0 * PI * engine_power_rpm / 60.0)
			if engine_power_rpm >= curve_rpm[0] and engine_power_rpm <= curve_rpm[curve_rpm.size() - 1]:
				var curve_at_power := _curve_torque_at(curve_rpm, curve_nm, engine_power_rpm)
				var power_tol := maxf(2.0, expected_power_torque * 0.03)
				if absf(curve_at_power - expected_power_torque) > power_tol:
					errors.append("Кривая момента при оборотах максимальной мощности (%s об/мин) даёт %.1f Н·м, а engine_power_hp/engine_power_rpm требуют %.1f Н·м" % [str(engine_power_rpm), curve_at_power, expected_power_torque])
			else:
				warnings.append("Кривая момента не покрывает обороты максимальной мощности (%s об/мин) — согласованность мощности не проверена" % str(engine_power_rpm))

	# --- Общая информация: массы
	if curb_weight_kg > 0.0 and gross_weight_kg > 0.0 and gross_weight_kg < curb_weight_kg:
		errors.append("Полная масса (%s кг) меньше снаряжённой (%s кг)" % [str(gross_weight_kg), str(curb_weight_kg)])

	# --- Мосты: главные передачи
	if is_known("front_final_drive_ratio") and is_known("rear_final_drive_ratio") \
			and front_final_drive_ratio > 0.0 and rear_final_drive_ratio > 0.0 \
			and not is_equal_approx(front_final_drive_ratio, rear_final_drive_ratio):
		warnings.append("Передаточные числа главных передач переднего (%s) и заднего (%s) мостов различаются" % [str(front_final_drive_ratio), str(rear_final_drive_ratio)])

	# --- Топливо: ГБО подразумевает второй вид топлива
	if has_lpg and not has_second_fuel_type:
		errors.append("Заявлено ГБО (has_lpg = true), но второй вид топлива не указан (has_second_fuel_type = false)")

	# --- Словарь достоверности: только существующие свойства и допустимые уровни
	var prop_names := {}
	for p in get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			prop_names[str(p["name"])] = true
	for key in confidence.keys():
		var k := str(key)
		if not prop_names.has(k):
			warnings.append("В confidence указано неизвестное свойство «%s»" % k)
		var lvl := int(confidence[key])
		if lvl < Confidence.UNKNOWN or lvl > Confidence.FACTORY_CONFIRMED:
			warnings.append("Для свойства «%s» указан недопустимый уровень достоверности %d" % [k, lvl])

	return {"errors": errors, "warnings": warnings}


func _curve_torque_at(rpm_values: PackedFloat32Array, torque_values: PackedFloat32Array, target_rpm: float) -> float:
	## Линейная интерполяция момента по опорным точкам кривой (для проверок validate()).
	for i in rpm_values.size():
		if target_rpm <= rpm_values[i]:
			if i == 0:
				return torque_values[0]
			var r0 := rpm_values[i - 1]
			var r1 := rpm_values[i]
			if r1 <= r0:
				return torque_values[i]
			var k := (target_rpm - r0) / (r1 - r0)
			return lerpf(torque_values[i - 1], torque_values[i], k)
	return torque_values[torque_values.size() - 1]


func is_valid() -> bool:
	return (validate()["errors"] as PackedStringArray).is_empty()
