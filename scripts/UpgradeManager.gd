class_name UpgradeManager
extends Node
## Покупка и учёт улучшений локомотива. Определения — UpgradeDefinition (.tres),
## уровни игрока — UpgradeProgress. Покупка атомарна: сначала все проверки,
## затем списание монет и материалов через EconomyManager/ResourceInventory,
## повышение уровня и сигнал changed (LocomotiveStats пересчитывает итоги).

## Уровень улучшения изменился (после успешной покупки).
signal changed
## Улучшение куплено: id и новый уровень.
signal upgrade_purchased(upgrade_id: StringName, new_level: int)
## Покупка отклонена: id и причина (&"unknown", &"max_level", &"no_coins",
## &"no_materials", &"unavailable", &"busy").
signal purchase_failed(upgrade_id: StringName, reason: StringName)

## Экономика (монеты).
@export var economy: EconomyManager
## Инвентарь (материалы).
@export var inventory: ResourceInventory
## Характеристики локомотива, которые пересчитываются после покупки.
@export var stats: LocomotiveStats
## Определения доступных улучшений.
@export var definitions: Array[UpgradeDefinition] = []
## Прогресс игрока; если не задан, создаётся пустой в памяти сессии.
@export var progress: UpgradeProgress

var _by_id: Dictionary = {}
var _initialized := false
var _purchasing := false


func _ready() -> void:
	_ensure_ready()


func _ensure_ready() -> void:
	if _initialized:
		return
	_initialized = true
	if progress == null:
		progress = UpgradeProgress.new()
	for definition in definitions:
		if definition == null:
			continue
		if not _is_valid_definition(definition):
			continue
		if _by_id.has(definition.id):
			push_error("UpgradeManager: повторяющийся id улучшения '%s'." % definition.id)
			continue
		_by_id[definition.id] = definition
	if stats != null:
		stats.bind_upgrades(self)


func _has_resource_definition(resource_id: StringName) -> bool:
	if inventory == null:
		return true
	for definition in inventory.get_definitions():
		if definition != null and definition.id == resource_id:
			return true
	return false


func _is_valid_definition(definition: UpgradeDefinition) -> bool:
	if definition.id == &"":
		push_error("UpgradeManager: у улучшения пустой id.")
		return false
	if definition.title.is_empty():
		push_error("UpgradeManager: у улучшения '%s' нет названия." % definition.id)
		return false
	if definition.max_level < 1:
		push_error("UpgradeManager: у улучшения '%s' max_level < 1." % definition.id)
		return false
	if definition.base_coins < 0 or definition.cost_growth < 1.0:
		push_error("UpgradeManager: у улучшения '%s' некорректная стоимость." % definition.id)
		return false
	for resource_id in definition.resources_cost(0):
		if not _has_resource_definition(resource_id):
			push_error("UpgradeManager: улучшение '%s' требует неизвестный ресурс '%s'." % [definition.id, resource_id])
			return false
	if stats != null:
		for effect in definition.effects:
			if effect == null or effect.stat == &"" or not stats.has_base_stat(effect.stat):
				push_error("UpgradeManager: улучшение '%s' содержит некорректный эффект." % definition.id)
				return false
	return true


func get_definitions() -> Array[UpgradeDefinition]:
	return definitions


func get_definition(id: StringName) -> UpgradeDefinition:
	_ensure_ready()
	return _by_id.get(id) as UpgradeDefinition


func get_level(id: StringName) -> int:
	_ensure_ready()
	if not _by_id.has(id):
		return 0
	return mini(progress.get_level(id), (_by_id[id] as UpgradeDefinition).max_level)


func get_max_level(id: StringName) -> int:
	var definition := get_definition(id)
	return definition.max_level if definition != null else 0


func is_maxed(id: StringName) -> bool:
	var definition := get_definition(id)
	return definition != null and get_level(id) >= definition.max_level


## Стоимость следующего уровня: {"coins": int, "resources": {resource_id: int}};
## пустой словарь, если улучшение неизвестно или уже максимально.
func get_next_cost(id: StringName) -> Dictionary:
	var definition := get_definition(id)
	if definition == null:
		return {}
	var level := get_level(id)
	if level >= definition.max_level:
		return {}
	return {"coins": definition.coins_cost(level), "resources": definition.resources_cost(level)}


## Причина, по которой покупка невозможна (пустая строка — можно покупать).
func get_purchase_error(id: StringName) -> StringName:
	var definition := get_definition(id)
	if definition == null:
		return &"unknown"
	var level := get_level(id)
	if level >= definition.max_level:
		return &"max_level"
	var coins := definition.coins_cost(level)
	if coins > 0:
		if economy == null:
			return &"unavailable"
		if not economy.can_afford(coins):
			return &"no_coins"
	var resources := definition.resources_cost(level)
	if not resources.is_empty() and inventory == null:
		return &"unavailable"
	for resource_id in resources:
		if inventory.get_amount(resource_id) < int(resources[resource_id]):
			return &"no_materials"
	return &""


func can_purchase(id: StringName) -> bool:
	return get_purchase_error(id) == &""


## Покупает следующий уровень улучшения. Возвращает
## {"success": bool, "reason": StringName, "level": int, "coins_spent": int, "resources_spent": Dictionary}.
func purchase(id: StringName) -> Dictionary:
	_ensure_ready()
	if _purchasing:
		return _result(false, &"busy", get_level(id))
	var definition := get_definition(id)
	var reason := get_purchase_error(id)
	if definition == null or reason != &"":
		purchase_failed.emit(id, reason)
		return _result(false, reason, get_level(id))
	var level := get_level(id)
	var coins := definition.coins_cost(level)
	var resources := definition.resources_cost(level)
	# Все проверки уже пройдены; дальше только безусловные списания и повышение
	# уровня. Флаг блокирует повторную покупку из обработчиков сигналов.
	_purchasing = true
	if coins > 0 and (economy == null or not economy.spend(coins)):
		_purchasing = false
		var spend_reason: StringName = &"unavailable" if economy == null else &"no_coins"
		purchase_failed.emit(id, spend_reason)
		return _result(false, spend_reason, level)
	var spent: Dictionary = {}
	var materials_ok := true
	for resource_id in resources:
		var amount := int(resources[resource_id])
		var removed := 0
		if inventory != null:
			removed = inventory.remove(resource_id, amount)
		if removed > 0:
			spent[resource_id] = removed
		if removed < amount:
			materials_ok = false
			break
	if not materials_ok:
		# Откат: материалы и монеты возвращаются, если списание материалов не удалось.
		for resource_id in spent:
			inventory.add(resource_id, int(spent[resource_id]), &"rollback")
		if coins > 0 and economy != null:
			economy.add_coins(coins, &"rollback", "upgrade:%s" % id)
		_purchasing = false
		purchase_failed.emit(id, &"no_materials")
		return _result(false, &"no_materials", level)
	var new_level := level + 1
	progress.set_level(id, new_level)
	changed.emit()
	upgrade_purchased.emit(id, new_level)
	_purchasing = false
	var result := _result(true, &"", new_level)
	result["coins_spent"] = coins
	result["resources_spent"] = spent
	return result


func _result(success: bool, reason: StringName, level: int) -> Dictionary:
	return {"success": success, "reason": reason, "level": level, "coins_spent": 0, "resources_spent": {}}
