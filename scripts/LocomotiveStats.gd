class_name LocomotiveStats
extends Node
## Единый источник характеристик локомотива: базовые значения из LocomotiveConfig
## и итоговые с учётом уровней улучшений из UpgradeManager.
## При изменении улучшений пересчитывает итог и сообщает stats_changed;
## TrainController, FuelSystem и EngineSystem применяют значения только отсюда.

## Итоговые характеристики пересчитаны.
signal stats_changed

## Базовые характеристики локомотива.
@export var config: LocomotiveConfig
## Топливная система (для текущего запаса угля).
@export var fuel: FuelSystem

var _upgrades: UpgradeManager
var _final: Dictionary = {}


func _ready() -> void:
	recalculate()


## Подключает менеджер улучшений; пересчитывает и применяет итоговые значения.
func bind_upgrades(manager: UpgradeManager) -> void:
	if _upgrades == manager:
		return
	if _upgrades != null and _upgrades.changed.is_connected(recalculate):
		_upgrades.changed.disconnect(recalculate)
	_upgrades = manager
	if _upgrades != null and not _upgrades.changed.is_connected(recalculate):
		_upgrades.changed.connect(recalculate)
	recalculate()


## Менеджер улучшений, к которому привязаны характеристики (может быть null).
func get_upgrade_manager() -> UpgradeManager:
	return _upgrades


## Базовые значения всех характеристик (до улучшений).
func get_base_stats() -> Dictionary:
	if config == null:
		return {}
	return {
		&"engine_power": config.engine_power,
		&"max_speed_kmh": config.max_speed_kmh,
		&"allowed_max_speed_kmh": config.allowed_max_speed_kmh,
		&"boiler_efficiency": config.boiler_efficiency,
		&"heating_rate": config.heating_rate,
		&"cooling_rate": config.cooling_rate,
		&"overheat_temperature": config.overheat_temperature,
		&"max_temperature": config.max_temperature,
		&"min_efficiency": config.min_efficiency,
		&"overheat_resistance": config.overheat_resistance,
		&"max_coal": float(config.max_coal),
		&"idle_burn_rate": config.idle_burn_rate,
		&"full_power_burn_rate": config.full_power_burn_rate,
		&"fuel_efficiency": config.fuel_efficiency,
		&"braking_efficiency": config.braking_efficiency,
		&"max_brake_deceleration": config.max_brake_deceleration,
		&"brake_build_rate": config.brake_build_rate,
		&"wheel_efficiency": config.wheel_efficiency,
		&"drag_linear": config.drag_linear,
		&"drag_quadratic": config.drag_quadratic,
	}


## Есть ли у характеристик базовое значение с таким ключом (для проверки эффектов).
func has_base_stat(stat: StringName) -> bool:
	return get_base_stats().has(stat)


## Пересчитывает итоговые характеристики из базы и текущих уровней улучшений.
func recalculate() -> void:
	if get_base_stats().is_empty():
		push_error("LocomotiveStats: не задан config.")
		return
	_final = _compute({})
	stats_changed.emit()


## Характеристики, которые получились бы при покупке следующего уровня улучшения
## (без изменения текущего состояния и без сигнала stats_changed).
func preview_next_level(upgrade_id: StringName) -> Dictionary:
	if get_base_stats().is_empty() or _upgrades == null:
		return get_values()
	var definition := _upgrades.get_definition(upgrade_id)
	if definition == null:
		return get_values()
	var level := _upgrades.get_level(upgrade_id)
	if level >= definition.max_level:
		return get_values()
	return _compute({upgrade_id: level + 1})


## Итоговые характеристики для текущих уровней с точечными заменами level_overrides.
func _compute(level_overrides: Dictionary) -> Dictionary:
	var base := get_base_stats()
	var v := base.duplicate()
	if _upgrades != null:
		for definition in _upgrades.get_definitions():
			if definition == null:
				continue
			var level := int(level_overrides.get(definition.id, _upgrades.get_level(definition.id)))
			level = clampi(level, 0, definition.max_level)
			if level <= 0:
				continue
			for effect in definition.effects:
				if effect == null or not base.has(effect.stat):
					continue
				if effect.mode == UpgradeEffect.Mode.ADD_PERCENT:
					v[effect.stat] = float(v[effect.stat]) + float(base[effect.stat]) * effect.per_level * float(level)
				else:
					v[effect.stat] = float(v[effect.stat]) + effect.per_level * float(level)
	# Производные значения, ограничения и пересчёт связанных величин.
	v[&"heating_rate"] = maxf(float(v[&"heating_rate"]), 0.0)
	v[&"cooling_rate"] = maxf(float(v[&"cooling_rate"]), 0.0)
	v[&"overheat_temperature"] = float(base[&"overheat_temperature"]) + float(v[&"overheat_resistance"])
	v[&"max_temperature"] = maxf(float(base[&"max_temperature"]) + float(v[&"overheat_resistance"]), float(v[&"overheat_temperature"]))
	v[&"min_efficiency"] = clampf(float(v[&"min_efficiency"]), 0.0, 1.0)
	v[&"boiler_efficiency"] = maxf(float(v[&"boiler_efficiency"]), 0.01)
	v[&"max_coal"] = float(maxi(roundi(float(v[&"max_coal"])), 1))
	v[&"fuel_efficiency"] = maxf(float(v[&"fuel_efficiency"]), 0.01)
	v[&"idle_burn_rate"] = float(base[&"idle_burn_rate"]) / float(v[&"fuel_efficiency"])
	v[&"full_power_burn_rate"] = float(base[&"full_power_burn_rate"]) / float(v[&"fuel_efficiency"])
	v[&"coal_consumption"] = float(v[&"idle_burn_rate"]) + float(v[&"full_power_burn_rate"])
	v[&"braking_efficiency"] = maxf(float(v[&"braking_efficiency"]), 0.01)
	v[&"brake_deceleration"] = float(base[&"max_brake_deceleration"]) * float(v[&"braking_efficiency"])
	v[&"brake_build_rate"] = float(base[&"brake_build_rate"]) * float(v[&"braking_efficiency"])
	v[&"wheel_efficiency"] = maxf(float(v[&"wheel_efficiency"]), 0.01)
	v[&"drag_linear"] = float(base[&"drag_linear"]) / float(v[&"wheel_efficiency"])
	v[&"drag_quadratic"] = float(base[&"drag_quadratic"]) / float(v[&"wheel_efficiency"])
	v[&"max_speed_kmh"] = maxf(float(v[&"max_speed_kmh"]), 0.0)
	v[&"allowed_max_speed_kmh"] = maxf(float(v[&"allowed_max_speed_kmh"]), 0.0)
	v[&"effective_max_speed_kmh"] = minf(float(v[&"max_speed_kmh"]), float(v[&"allowed_max_speed_kmh"]))
	return v


## Итоговое значение характеристики (current_coal читается из топливной системы).
func get_value(stat: StringName) -> float:
	if stat == &"current_coal":
		return float(fuel.fuel()) if fuel != null else 0.0
	if _final.is_empty():
		recalculate()
	return float(_final.get(stat, 0.0))


## Базовое значение характеристики (без улучшений).
func get_base_value(stat: StringName) -> float:
	return float(get_base_stats().get(stat, 0.0))


## Копия всех итоговых характеристик.
func get_values() -> Dictionary:
	if _final.is_empty():
		recalculate()
	return _final.duplicate()
