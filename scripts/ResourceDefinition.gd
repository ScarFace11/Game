class_name ResourceDefinition
extends Resource
## Описание ресурса игрока (статические данные, .tres в resources/items).

## Уникальный идентификатор ресурса.
@export var id: StringName
## Отображаемое название для HUD и уведомлений.
@export var display_name := ""
## Описание ресурса (для будущих экранов депо/улучшений).
@export_multiline var description := ""
## Цвет маркера ресурса на карте и в интерфейсе.
@export var color := Color(0.8, 0.8, 0.8)
