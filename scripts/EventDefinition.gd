class_name EventDefinition
extends Resource
## Описание случайного события (статические данные, .tres в resources/events).
## Логика типов и генерации — в EventManager; здесь только параметры и тексты.

enum Type { RESOURCE_DISCOVERY, ABANDONED_CARGO, TEMPORARY_CHALLENGE, SPEED_LIMIT, ALTERNATIVE_ROUTE }

## Уникальный идентификатор события.
@export var id: StringName
## Название для HUD и уведомлений.
@export var title := ""
## Краткое описание для HUD и уведомлений.
@export var description := ""
## Тип события.
@export var type: Type = Type.RESOURCE_DISCOVERY
## Награда за успешное завершение (выдаётся через RewardSystem).
@export var reward: ChallengeReward
## Вес при случайном выборе среди подходящих событий.
@export var weight := 1.0
## Включено ли событие в случайную генерацию.
@export var enabled := true
## Привязка к маршруту: если не пусто, событие генерируется только на этих сегментах.
@export var route_segments: Array[StringName] = []

@export_group("Resource discovery")
## Какой ресурс появляется в тайнике.
@export var resource_id: StringName = &"coal"
## Сколько единиц ресурса в тайнике.
@export var amount := 1

@export_group("Temporary challenge")
## Временное испытание, запускаемое этим событием (reward — у испытания).
@export var temporary_challenge: ChallengeDefinition

@export_group("Speed limit")
## Временное ограничение скорости, км/ч (не меняет физику поезда).
@export var speed_limit_kmh := 30.0

@export_group("Alternative route")
## Сегмент-развилка, на которой есть реальная альтернативная ветка.
@export var junction_segment_id: StringName = &""
## Идентификатор реальной ветки в TrackNetwork, ведущей по альтернативному маршруту.
@export var alternative_branch_id: StringName = &""
