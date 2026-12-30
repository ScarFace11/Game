class_name ChallengeDefinition
extends Resource
## Описание испытания (статические данные, .tres в resources/challenges).
## Логика типов и расчёт прогресса — в ChallengeManager; здесь только параметры
## и короткие тексты для HUD.

enum Type { SPEED_CONTROL, FUEL_ECONOMY, TIMED_CHECKPOINT, COLLECT_RESOURCES, CLIMB, CAREFUL_DRIVING }
enum ExtraCondition { NONE, FINISH_EARLY, NO_OVERHEAT }

## Уникальный идентификатор испытания.
@export var id: StringName
## Название для HUD и уведомлений.
@export var title := ""
## Краткое описание (одна строка).
@export var description := ""
## Тип условия.
@export var type: Type = Type.SPEED_CONTROL
## Награда за выполнение.
@export var reward: ChallengeReward

@export_group("Speed control")
## Нижняя граница диапазона скорости, км/ч.
@export var min_speed_kmh := 20.0
## Верхняя граница диапазона скорости, км/ч.
@export var max_speed_kmh := 45.0
## Сколько секунд нужно пробыть в диапазоне.
@export var required_time := 8.0
## Скорость уменьшения прогресса вне диапазона, с прогресса за секунду.
@export var decay_per_second := 1.0
## Сбрасывать прогресс в ноль при выходе из диапазона (вместо уменьшения).
@export var reset_on_exit := false

@export_group("Fuel economy")
## Дистанция, которую нужно пройти, м.
@export var required_distance := 200.0
## Максимальный фактический расход угля на этой дистанции, ед.
@export var max_fuel_burn := 8

@export_group("Checkpoint / segment")
## Сегмент контрольной точки, подъёма или участка.
@export var target_segment_id: StringName = &""
## Расстояние контрольной точки от начала сегмента, м.
@export var target_distance := 0.0

@export_group("Collect resources")
## Какой ресурс считать; пусто — любой.
@export var target_resource: StringName = &""
## Сколько единиц ресурсов нужно собрать.
@export var required_amount := 5

@export_group("Zone")
## Начало участка от начала сегмента, м.
@export var zone_start := 0.0
## Конец участка, м; -1 — до конца сегмента.
@export var zone_end := -1.0
## Проваливать испытание при превышении скорости (иначе — штраф качеству).
@export var fail_on_violation := false
## Допуск превышения скорости, км/ч.
@export var speed_tolerance_kmh := 0.25

@export_group("Limits and quality")
## Ограничение времени, с; 0 — без ограничения.
@export var time_limit := 0.0
## Дополнительное условие для бонуса.
@export var extra_condition: ExtraCondition = ExtraCondition.NONE
## Доля time_limit, в которую нужно уложиться для FINISH_EARLY.
@export var extra_time_fraction := 0.75


## Краткая формулировка цели для HUD.
func goal_text(network: TrackNetwork = null, inventory: ResourceInventory = null) -> String:
	match type:
		Type.SPEED_CONTROL:
			return "%d–%d км/ч · %d с" % [roundi(min_speed_kmh), roundi(max_speed_kmh), roundi(required_time)]
		Type.FUEL_ECONOMY:
			return "%d м · не более %d угля" % [roundi(required_distance), max_fuel_burn]
		Type.TIMED_CHECKPOINT:
			var name := _segment_name(network, target_segment_id)
			if target_distance > 0.0:
				return "Точка: «%s» +%d м · %d с" % [name, roundi(target_distance), roundi(time_limit)]
			return "Точка: «%s» · %d с" % [name, roundi(time_limit)]
		Type.COLLECT_RESOURCES:
			if target_resource == &"":
				return "Собрать %d ресурсов" % required_amount
			return "Собрать «%s» ×%d" % [_resource_name(inventory, target_resource), required_amount]
		Type.CLIMB:
			return "Пройти подъём «%s»" % _segment_name(network, target_segment_id)
		Type.CAREFUL_DRIVING:
			return "«%s»: не быстрее %d км/ч" % [_segment_name(network, target_segment_id), roundi(max_speed_kmh)]
	return title


func _segment_name(network: TrackNetwork, segment_id: StringName) -> String:
	if network != null:
		var segment := network.get_segment(segment_id)
		if segment != null:
			return segment.get_display_name()
	return String(segment_id)


func _resource_name(inventory: ResourceInventory, resource_id: StringName) -> String:
	if inventory != null:
		var definition := inventory.get_definition(resource_id)
		if definition != null:
			return definition.display_name
	return String(resource_id)
