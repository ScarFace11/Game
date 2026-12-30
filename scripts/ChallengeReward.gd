class_name ChallengeReward
extends Resource
## Настраиваемая награда за испытание или событие: базовая, за прохождение
## без нарушений и за дополнительное условие. Выдаётся только через RewardSystem.

@export_group("Base")
## Монеты за выполнение.
@export var coins := 0
## Ресурсы за выполнение.
@export var resources: Array[ResourceStack] = []

@export_group("Flawless")
## Доплата монетами, если испытание пройдено без нарушений.
@export var flawless_coins := 0
## Дополнительные ресурсы за прохождение без нарушений.
@export var flawless_resources: Array[ResourceStack] = []

@export_group("Extra condition")
## Доплата монетами за выполнение дополнительного условия.
@export var extra_coins := 0
## Дополнительные ресурсы за выполнение дополнительного условия.
@export var extra_resources: Array[ResourceStack] = []
