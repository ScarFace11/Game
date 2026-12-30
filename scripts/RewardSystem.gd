class_name RewardSystem
extends Node
## Единая выдача наград через EconomyManager (монеты) и ResourceInventory
## (ресурсы). Ключ награды выдаётся не более одного раза за запуск сцены.

## Награда выдана; summary — краткий текст для HUD («+20 монет, Уголь ×2»).
signal reward_granted(key: StringName, source: StringName, detail: String, summary: String)

## Экономика для начисления монет.
@export var economy: EconomyManager
## Инвентарь для начисления ресурсов.
@export var inventory: ResourceInventory

var _granted: Dictionary = {}


func is_granted(key: StringName) -> bool:
	return _granted.has(key)


## Выдаёт награду один раз для ключа key.
## flawless/extra включают бонусы за качество и доп. условие.
## Возвращает {granted: bool, coins: int, resources: Dictionary, summary: String}.
func grant(key: StringName, reward: ChallengeReward, source: StringName, detail: String, flawless: bool = false, extra: bool = false) -> Dictionary:
	if key == &"" or reward == null or _granted.has(key):
		return {"granted": false, "coins": 0, "resources": {}, "summary": ""}
	_granted[key] = true
	var coins := reward.coins
	var stacks: Array[ResourceStack] = []
	stacks.append_array(reward.resources)
	if flawless:
		coins += reward.flawless_coins
		stacks.append_array(reward.flawless_resources)
	if extra:
		coins += reward.extra_coins
		stacks.append_array(reward.extra_resources)
	var added_resources: Dictionary = {}
	for stack in stacks:
		if stack == null or stack.resource_id == &"" or stack.amount <= 0 or inventory == null:
			continue
		var added := inventory.add(stack.resource_id, stack.amount, source)
		if added > 0:
			added_resources[stack.resource_id] = int(added_resources.get(stack.resource_id, 0)) + added
	if coins > 0 and economy != null:
		economy.add_coins(coins, source, detail)
	var parts := PackedStringArray()
	if coins > 0:
		parts.append("+%d монет" % coins)
	for resource_id in added_resources:
		parts.append("%s ×%d" % [_resource_name(resource_id), added_resources[resource_id]])
	var summary := ", ".join(parts)
	if summary.is_empty():
		summary = "награда не поместилась"
	reward_granted.emit(key, source, detail, summary)
	return {"granted": true, "coins": coins, "resources": added_resources, "summary": summary}


func _resource_name(resource_id: StringName) -> String:
	if inventory != null:
		var definition := inventory.get_definition(resource_id)
		if definition != null:
			return definition.display_name
	return String(resource_id)
