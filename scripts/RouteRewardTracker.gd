class_name RouteRewardTracker
extends Node
## Начисляет монеты за новый пройденный путь, первое посещение участков
## (вехи) и первое завершение маршрута (прибытие в тупик). Повторное
## прохождение тех же участков награду-веху не даёт; за путь монеты идут
## только за фактически пройденные метры (накопление, без начисления за кадр).

## Начислена награда (для уведомлений HUD; дистанционные — молча).
signal reward_granted(amount: int, source: StringName, detail: String)

## Локомотив, за которым ведётся учёт.
@export var train: TrainController
## Сеть путей (для определения тупиков).
@export var network: TrackNetwork
## Экономика, куда начисляются монеты.
@export var economy: EconomyManager

@export_group("Rewards")
## Сколько монет начисляется за метр пройденного пути.
@export var coins_per_meter := 0.1
## Награда за первое посещение участка (веха), монет.
@export var milestone_reward := 5
## Награда за первое прибытие в тупик (завершение маршрута), монет.
@export var completion_reward := 25

var _last_distance := 0.0
var _distance_budget := 0.0
var _visited: Dictionary = {}
var _completed: Dictionary = {}


func _ready() -> void:
	if train == null or network == null or economy == null:
		push_error("RouteRewardTracker: не заданы train, network или economy.")
		set_physics_process(false)
		return
	_last_distance = train.distance
	# Стартовый участок не считается вехой.
	var start := train.current_segment
	if start != null:
		_visited[start.segment_id] = true


func is_segment_rewarded(segment_id: StringName) -> bool:
	return _visited.has(segment_id)


func is_route_completed(segment_id: StringName) -> bool:
	return _completed.has(segment_id)


func _physics_process(_delta: float) -> void:
	if train == null or train.current_segment == null:
		return
	# 1. Награда за фактически пройденный путь (накопительно, без потерь на округлении).
	var delta_distance := train.distance - _last_distance
	_last_distance = train.distance
	if delta_distance > 0.0:
		_distance_budget += delta_distance * coins_per_meter
	var whole := int(floor(_distance_budget))
	if whole > 0:
		_distance_budget -= float(whole)
		_award(whole, &"distance", "")
	# 2. Веха за первое посещение транзитного участка — один раз на сегмент.
	var segment := train.current_segment
	var id := segment.segment_id
	var terminal := network.get_choice_count(segment) == 0
	if not _visited.has(id):
		_visited[id] = true
		if not terminal:
			_award(milestone_reward, &"milestone", "Участок «%s»" % segment.get_display_name())
	# 3. Завершение маршрута — первое прибытие в тупик (конец сегмента), один раз.
	if terminal and not _completed.has(id) and train.segment_distance >= segment.get_length() - 0.01:
		_completed[id] = true
		_award(completion_reward, &"completion", "Маршрут пройден: %s" % segment.get_display_name())


func _award(amount: int, source: StringName, detail: String) -> void:
	if amount <= 0:
		return
	economy.add_coins(amount, source, detail)
	if source != &"distance":
		reward_granted.emit(amount, source, detail)
