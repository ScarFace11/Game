class_name UpgradeDefinition
extends Resource
## Статические данные улучшения компонента локомотива (.tres в resources/upgrades).
## Логика покупки и уровни — в UpgradeManager и UpgradeProgress.

enum Category { ENGINE, FUEL, BRAKES, RUNNING_GEAR }

## Уникальный идентификатор улучшения.
@export var id: StringName
## Название для интерфейса и уведомлений.
@export var title := ""
## Краткое описание (одна строка).
@export var description := ""
## Категория компонента.
@export var category: Category = Category.ENGINE
## Максимальный уровень.
@export var max_level := 5
## Стоимость первого уровня в монетах.
@export var base_coins := 10
## Во сколько раз растёт стоимость каждого следующего уровня.
@export var cost_growth := 1.5
## Базовое количество материалов для первого уровня.
@export var base_resources: Array[ResourceStack] = []
## Эффекты на характеристики за уровень.
@export var effects: Array[UpgradeEffect] = []


## Стоимость уровня level (0 — первый) с округлением вверх; растёт с уровнем.
static func scaled_cost(base_amount: int, growth: float, level: int) -> int:
	if base_amount <= 0 or level < 0:
		return 0
	return maxi(1, ceili(float(base_amount) * pow(maxf(growth, 1.0), float(level)) - 0.000001))


## Стоимость следующего уровня в монетах при текущем уровне current_level.
func coins_cost(current_level: int) -> int:
	if current_level < 0 or current_level >= max_level:
		return 0
	return scaled_cost(base_coins, cost_growth, current_level)


## Стоимость следующего уровня в материалах: {resource_id: amount}.
func resources_cost(current_level: int) -> Dictionary:
	var result: Dictionary = {}
	if current_level < 0 or current_level >= max_level:
		return result
	for stack in base_resources:
		if stack == null or stack.resource_id == &"" or stack.amount <= 0:
			continue
		var amount := int(result.get(stack.resource_id, 0)) + scaled_cost(stack.amount, cost_growth, current_level)
		result[stack.resource_id] = amount
	return result


## Итоговый вклад каждого эффекта на уровне level:
## [{stat, mode, per_level, total}], где total — суммарное изменение от уровня.
func total_effects(level: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var lvl := clampi(level, 0, max_level)
	for effect in effects:
		if effect == null:
			continue
		result.append({
			"stat": effect.stat,
			"mode": effect.mode,
			"per_level": effect.per_level,
			"total": effect.per_level * float(lvl),
		})
	return result
