class_name VehicleState
extends RefCounted
## Динамическое состояние конкретного экземпляра автомобиля (этап 1 — каркас).
##
## Хранит только собственные общие/устойчивые данные и ссылку на VehicleSpec.
## Не содержит ссылок на Van, World, узлы сцены или визуальные объекты и не
## выполняет физических расчётов. Быстрые параметры подсистем (обороты, передачи,
## уровень/давление/температура масла и т. п.) остаются в VanPowertrain и
## VanLubrication.
##
## На этом этапе состояние хранит:
##  - spec — ссылку на спецификацию экземпляра (не копию; сама спецификация пока
##    не сериализуется, отдельной системы идентификации/загрузки ресурсов нет);
##  - odometer_m — общий пробег автомобиля, м (устойчивое общее данное, переживает
##    начало нового рейса);
##  - версию формата сериализации FORMAT_VERSION.

const FORMAT_VERSION := 1

## Ссылка на спецификацию экземпляра. Владелец — Van; состояние её не копирует.
var spec: VehicleSpec

## Общий пробег автомобиля, м. Не сбрасывается в reset_trip().
var odometer_m: float = 0.0


func _init(vehicle_spec: VehicleSpec = null) -> void:
	spec = vehicle_spec
	reset_new_vehicle()


func reset_new_vehicle() -> void:
	## Новый экземпляр автомобиля: сбрасываются только собственные поля VehicleState.
	## Подсистемы (VanPowertrain, VanLubrication и т. п.) не затрагиваются.
	odometer_m = 0.0


func reset_trip() -> void:
	## Начало нового рейса. Временных данных рейса в VehicleState этапа 1 нет,
	## поэтому метод намеренно ничего не сбрасывает: пробег и будущие устойчивые
	## данные (износ, повреждения, утечки, уровни) не принадлежат рейсу.
	## Подсистемы и их быстрые параметры также не затрагиваются.
	pass


func to_dict() -> Dictionary:
	## Безопасный контракт сериализации: только явно разрешённые устойчивые
	## служебные данные. Ссылка на VehicleSpec, подсистемы и узлы сцены не
	## сериализуются. Возвращаемый словарь не разделяет изменяемые данные с объектом.
	return {
		"version": FORMAT_VERSION,
		"odometer_m": odometer_m,
	}


func from_dict(data: Variant) -> bool:
	## Восстановление из словаря. При любой ошибке (не словарь, отсутствие
	## обязательного поля, неверный тип/диапазон, неизвестная версия, лишние ключи)
	## возвращает false и не изменяет объект. Восстанавливаются только явно
	## разрешённые поля; произвольные свойства из словаря не применяются.
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = data
	for key in d.keys():
		if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
			return false
		var key_name := str(key)
		if key_name != "version" and key_name != "odometer_m":
			return false
	if not d.has("version") or not d.has("odometer_m"):
		return false
	var version_value: Variant = d["version"]
	if typeof(version_value) != TYPE_INT or int(version_value) != FORMAT_VERSION:
		return false
	var odo_value: Variant = d["odometer_m"]
	if typeof(odo_value) != TYPE_FLOAT and typeof(odo_value) != TYPE_INT:
		return false
	var odo := float(odo_value)
	if is_nan(odo) or is_inf(odo) or odo < 0.0:
		return false
	# Все проверки пройдены — только теперь изменяем состояние.
	odometer_m = odo
	return true
