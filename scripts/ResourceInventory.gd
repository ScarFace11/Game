class_name ResourceInventory
extends Node
## Хранилище ресурсов игрока. Ресурсы задаются ResourceDefinition (.tres),
## логика ресурсов не размазывается по условиям. Лимит задаётся через
## set_cap (0 — без лимита); топливо устанавливает лимит угля.

## Количество ресурса изменилось (любое изменение).
signal resource_changed(resource_id: StringName, amount: int)
## Ресурс добавлен; source — откуда (&"pickup", &"refuel", &"initial" и т.п.).
signal resource_added(resource_id: StringName, amount: int, source: StringName)

## Определения ресурсов, доступных игроку.
@export var definitions: Array[ResourceDefinition] = []

var _amounts: Dictionary = {}
var _caps: Dictionary = {}
var _definitions_by_id: Dictionary = {}


func _ready() -> void:
	for definition in definitions:
		if definition == null:
			continue
		_definitions_by_id[definition.id] = definition
		if not _amounts.has(definition.id):
			_amounts[definition.id] = 0


func get_definitions() -> Array[ResourceDefinition]:
	return definitions


func get_definition(resource_id: StringName) -> ResourceDefinition:
	return _definitions_by_id.get(resource_id) as ResourceDefinition


## Лимит хранения ресурса; 0 — без лимита.
func get_cap(resource_id: StringName) -> int:
	return int(_caps.get(resource_id, 0))


func set_cap(resource_id: StringName, cap: int) -> void:
	_caps[resource_id] = maxi(cap, 0)
	if cap > 0 and get_amount(resource_id) > cap:
		_amounts[resource_id] = cap
		resource_changed.emit(resource_id, cap)


func get_amount(resource_id: StringName) -> int:
	return int(_amounts.get(resource_id, 0))


## Сколько ещё поместится; для ресурса без лимита — очень большое число.
func get_space(resource_id: StringName) -> int:
	var cap := get_cap(resource_id)
	if cap <= 0:
		return 1 << 30
	return maxi(cap - get_amount(resource_id), 0)


## Добавляет ресурс с учётом лимита. Возвращает фактически добавленное количество.
func add(resource_id: StringName, amount: int, source: StringName = &"") -> int:
	if amount <= 0:
		return 0
	var added := mini(amount, get_space(resource_id))
	if added <= 0:
		return 0
	_amounts[resource_id] = get_amount(resource_id) + added
	resource_changed.emit(resource_id, int(_amounts[resource_id]))
	resource_added.emit(resource_id, added, source)
	return added


## Снимает ресурс с учёта. Возвращает фактически снятое количество.
func remove(resource_id: StringName, amount: int) -> int:
	if amount <= 0:
		return 0
	var removed := mini(amount, get_amount(resource_id))
	if removed <= 0:
		return 0
	_amounts[resource_id] = get_amount(resource_id) - removed
	resource_changed.emit(resource_id, int(_amounts[resource_id]))
	return removed
