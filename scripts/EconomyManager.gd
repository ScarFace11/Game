class_name EconomyManager
extends Node
## Валюта игрока (монеты). Все изменения проходят через add_coins/spend;
## интерфейс только читает coins и слушает сигналы.

## Баланс монет изменился.
signal coins_changed(coins: int)
## Начислены монеты; source — &"distance", &"milestone", &"completion" и т.п.
signal coins_added(amount: int, source: StringName, detail: String)

## Стартовый баланс монет.
@export var starting_coins := 30

var _coins := 0

## Текущий баланс монет.
var coins: int:
	get:
		return _coins


func _ready() -> void:
	_coins = maxi(starting_coins, 0)
	coins_changed.emit(_coins)


func can_afford(amount: int) -> bool:
	return amount >= 0 and _coins >= amount


func add_coins(amount: int, source: StringName = &"other", detail: String = "") -> void:
	if amount <= 0:
		return
	_coins += amount
	coins_changed.emit(_coins)
	coins_added.emit(amount, source, detail)


## Списывает монеты; возвращает false, если денег не хватает.
func spend(amount: int) -> bool:
	if amount < 0 or _coins < amount:
		return false
	_coins -= amount
	coins_changed.emit(_coins)
	return true
