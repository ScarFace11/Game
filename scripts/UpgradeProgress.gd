class_name UpgradeProgress
extends Resource
## Прогресс улучшений игрока: id улучшения → текущий уровень.
## Хранится в памяти сессии; сохранение на диск — этап 8.

## Уровни по идентификаторам улучшений.
@export var levels: Dictionary = {}


func get_level(id: StringName) -> int:
	return maxi(int(levels.get(id, 0)), 0)


func set_level(id: StringName, level: int) -> void:
	levels[id] = maxi(level, 0)


func get_all_levels() -> Dictionary:
	return levels.duplicate()
