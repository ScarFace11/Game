class_name ResourceStack
extends Resource
## Количество одного ресурса в составе награды (ChallengeReward).

## Идентификатор ресурса из ResourceInventory (&"coal", &"scrap_metal" и т.п.).
@export var resource_id: StringName
## Сколько единиц выдать.
@export var amount := 1
