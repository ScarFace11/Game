class_name FuelSystem
extends Node
## Топливо паровоза: запас угля хранится в ResourceInventory (ресурс &"coal")
## и расходуется, пока двигатель работает (мощность > 0). При нуле угля
## TrainController не создаёт тягу.

signal fuel_changed(fuel: int, max_fuel: int)

## Инвентарь игрока, в котором хранится уголь.
@export var inventory: ResourceInventory
## Максимальный запас угля (бункер).
@export var max_coal := 100
## Начальный запас угля при старте сцены.
@export var initial_coal := 50
## Расход на холостом ходу при работающем двигателе, ед./с.
@export var idle_burn_rate := 0.04
## Добавка к расходу при полной мощности, ед./с.
@export var full_power_burn_rate := 0.32
## Доля запаса, ниже которой HUD показывает предупреждение.
@export var low_fuel_fraction := 0.2

var _train: TrainController
var _burn_accumulator := 0.0


func _apply_stats() -> void:
	if _train == null or _train.stats == null:
		return
	max_coal = maxi(roundi(_train.stats.get_value(&"max_coal")), 1)
	idle_burn_rate = _train.stats.get_value(&"idle_burn_rate")
	full_power_burn_rate = _train.stats.get_value(&"full_power_burn_rate")
	if inventory != null:
		# При увеличении вместимости лимит растёт, а текущий уголь не меняется
		# и не добавляется: бесплатного топлива нет.
		inventory.set_cap(&"coal", max_coal)
		fuel_changed.emit(fuel(), max_coal)


func _ready() -> void:
	_train = get_parent() as TrainController
	if inventory == null and _train != null:
		inventory = _train.inventory
	if _train != null and _train.stats != null:
		if not _train.stats.stats_changed.is_connected(_apply_stats):
			_train.stats.stats_changed.connect(_apply_stats)
		_apply_stats()
	if inventory == null:
		push_error("FuelSystem: не задан inventory.")
		set_physics_process(false)
		return
	inventory.set_cap(&"coal", max_coal)
	if initial_coal > 0:
		inventory.add(&"coal", mini(initial_coal, max_coal), &"initial")
	if not inventory.resource_changed.is_connected(_on_resource_changed):
		inventory.resource_changed.connect(_on_resource_changed)


## Текущий запас угля, ед.
func fuel() -> int:
	return inventory.get_amount(&"coal") if inventory != null else 0


func is_empty() -> bool:
	return fuel() <= 0


func is_full() -> bool:
	return fuel() >= max_coal


func is_low() -> bool:
	return not is_empty() and fuel_fraction() <= low_fuel_fraction


func fuel_fraction() -> float:
	return clampf(float(fuel()) / float(max_coal), 0.0, 1.0) if max_coal > 0 else 0.0


## Загружает не больше свободного места в бункере; возвращает добавленное.
func refuel(amount: int, source: StringName = &"refuel") -> int:
	if inventory == null or amount <= 0:
		return 0
	return inventory.add(&"coal", mini(amount, maxi(max_coal - fuel(), 0)), source)


func _physics_process(delta: float) -> void:
	if _train == null or inventory == null:
		return
	var power := _train.power
	if power <= 0.0 or is_empty():
		_burn_accumulator = 0.0
		return
	_burn_accumulator += (idle_burn_rate + full_power_burn_rate * power) * delta
	var whole := int(floor(_burn_accumulator))
	if whole > 0:
		_burn_accumulator -= float(whole)
		inventory.remove(&"coal", whole)


func _on_resource_changed(resource_id: StringName, _amount: int) -> void:
	if resource_id == &"coal":
		fuel_changed.emit(fuel(), max_coal)
