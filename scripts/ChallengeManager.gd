class_name ChallengeManager
extends Node
## Испытания игрока: доступные/активные/выполненные/проваленные, лимит
## одновременно активных, прогресс по 6 типам, награды через RewardSystem.
## Определения и параметры — в ChallengeDefinition (.tres), логика типов здесь.

signal challenge_started(progress: ChallengeProgress)
signal challenge_progressed(progress: ChallengeProgress)
signal challenge_completed(progress: ChallengeProgress, result: Dictionary)
signal challenge_failed(progress: ChallengeProgress, reason: String)
signal challenge_finished(progress: ChallengeProgress)

## Локомотив, за состоянием которого следят испытания.
@export var train: TrainController
## Сеть путей (для контрольных точек, подъёмов и участков).
@export var network: TrackNetwork
## Инвентарь (сбор ресурсов и учёт фактического расхода угля).
@export var inventory: ResourceInventory
## Единая выдача наград.
@export var rewards: RewardSystem
## Определения доступных испытаний.
@export var definitions: Array[ChallengeDefinition] = []
## Испытания, запускаемые сразу при старте сцены.
@export var auto_start_ids: Array[StringName] = []
## Сколько испытаний может быть активно одновременно.
@export var max_active := 3
## Выключатель логики (используется тестами предыдущих этапов).
@export var enabled := true

var _active: Array[ChallengeProgress] = []
var _progress_by_id: Dictionary = {}
var _status_by_id: Dictionary = {}
var _last_coal := 0
var _serial := 0


func _ready() -> void:
	if network == null and train != null:
		network = train.network
	if inventory == null and train != null:
		inventory = train.inventory
	if inventory != null:
		_last_coal = inventory.get_amount(&"coal")
		inventory.resource_changed.connect(_on_resource_changed)
		inventory.resource_added.connect(_on_resource_added)
	for definition in definitions:
		if definition != null and definition.id != &"":
			_status_by_id[definition.id] = ChallengeProgress.State.AVAILABLE
	for id in auto_start_ids:
		start_challenge(id)


func _unhandled_input(event: InputEvent) -> void:
	if enabled and event.is_action_pressed("debug_start_challenge"):
		if debug_start_next():
			get_viewport().set_input_as_handled()


func has_capacity() -> bool:
	return enabled and _active.size() < max_active


func get_definitions() -> Array[ChallengeDefinition]:
	return definitions


func get_active() -> Array[ChallengeProgress]:
	var result: Array[ChallengeProgress] = []
	result.append_array(_active)
	return result


func get_available() -> Array[ChallengeDefinition]:
	var result: Array[ChallengeDefinition] = []
	for definition in definitions:
		if definition != null and get_state(definition.id) == ChallengeProgress.State.AVAILABLE:
			result.append(definition)
	return result


## Состояние испытания по id (AVAILABLE, если ещё не запускалось/не найдено).
func get_state(challenge_id: StringName) -> ChallengeProgress.State:
	return _status_by_id.get(challenge_id, ChallengeProgress.State.AVAILABLE)


## Прогресс последнего запуска испытания (включая завершённые и проваленные).
func get_progress(challenge_id: StringName) -> ChallengeProgress:
	return _progress_by_id.get(challenge_id) as ChallengeProgress


func find_definition(challenge_id: StringName) -> ChallengeDefinition:
	for definition in definitions:
		if definition != null and definition.id == challenge_id:
			return definition
	return null


## Запускает доступное испытание по id. false — занято, уже запущено или лимит.
func start_challenge(challenge_id: StringName) -> bool:
	if not enabled or not has_capacity():
		return false
	if get_state(challenge_id) != ChallengeProgress.State.AVAILABLE:
		return false
	var definition := find_definition(challenge_id)
	if definition == null:
		return false
	_status_by_id[challenge_id] = ChallengeProgress.State.ACTIVE
	_begin(definition, false, StringName("challenge:%s" % challenge_id))
	return true


## Запускает временное испытание (из случайного события). Награда защищена
## ключом reward_key; null — нет места или менеджер выключен.
func start_temporary(definition: ChallengeDefinition, reward_key: StringName = &"") -> ChallengeProgress:
	if not enabled or not has_capacity() or definition == null:
		return null
	var key := reward_key
	if key == &"":
		_serial += 1
		key = StringName("temp:%s:%d" % [definition.id, _serial])
	return _begin(definition, true, key)


## Отладочный запуск следующего доступного испытания (клавиша F6).
func debug_start_next() -> bool:
	for definition in definitions:
		if definition != null and get_state(definition.id) == ChallengeProgress.State.AVAILABLE:
			return start_challenge(definition.id)
	return false


func _begin(definition: ChallengeDefinition, temporary: bool, key: StringName) -> ChallengeProgress:
	var progress := ChallengeProgress.new()
	progress.definition = definition
	progress.state = ChallengeProgress.State.ACTIVE
	progress.reward_key = key
	progress.is_temporary = temporary
	if not temporary:
		_progress_by_id[definition.id] = progress
	_init_runtime(progress)
	_active.append(progress)
	challenge_started.emit(progress)
	return progress


func _init_runtime(p: ChallengeProgress) -> void:
	var rt := {"notified_quarter": 0, "overheated": false}
	if train != null and train.engine != null and train.engine.is_overheated():
		rt["overheated"] = true
	match p.definition.type:
		ChallengeDefinition.Type.SPEED_CONTROL:
			rt["in_range_time"] = 0.0
			rt["was_in_range"] = false
		ChallengeDefinition.Type.FUEL_ECONOMY:
			rt["start_distance"] = train.distance if train != null else 0.0
			rt["burned"] = 0
		ChallengeDefinition.Type.TIMED_CHECKPOINT:
			rt["initial_remaining"] = _remaining_to_checkpoint(p.definition)
		ChallengeDefinition.Type.COLLECT_RESOURCES:
			rt["collected"] = 0
		ChallengeDefinition.Type.CLIMB:
			rt["entered"] = false
			var cur := train.current_segment if train != null else null
			# Старт в самом начале сегмента считается входом в него.
			rt["last_segment_id"] = cur.segment_id if cur != null and train.segment_distance > 1.0 else &""
		ChallengeDefinition.Type.CAREFUL_DRIVING:
			rt["entered"] = false
			rt["violated"] = false
			var current := train.current_segment if train != null else null
			rt["last_segment_id"] = current.segment_id if current != null else &""
	p.runtime = rt


func _physics_process(delta: float) -> void:
	if not enabled or train == null or _active.is_empty():
		return
	for progress in _active.duplicate():
		if progress.state == ChallengeProgress.State.ACTIVE:
			_tick(progress, delta)


func _tick(p: ChallengeProgress, delta: float) -> void:
	p.elapsed += delta
	if train.engine != null and train.engine.is_overheated():
		p.runtime["overheated"] = true
	match p.definition.type:
		ChallengeDefinition.Type.SPEED_CONTROL:
			_tick_speed_control(p, delta)
		ChallengeDefinition.Type.FUEL_ECONOMY:
			_tick_fuel_economy(p)
		ChallengeDefinition.Type.TIMED_CHECKPOINT:
			_tick_timed_checkpoint(p)
		ChallengeDefinition.Type.COLLECT_RESOURCES:
			_tick_collect(p)
		ChallengeDefinition.Type.CLIMB:
			_tick_climb(p, delta)
		ChallengeDefinition.Type.CAREFUL_DRIVING:
			_tick_careful(p)
	if p.state != ChallengeProgress.State.ACTIVE:
		return
	if p.definition.time_limit > 0.0 and p.elapsed >= p.definition.time_limit - 0.000001:
		_fail(p, "Время вышло")


func _tick_speed_control(p: ChallengeProgress, delta: float) -> void:
	var d := p.definition
	var rt := p.runtime
	var required := maxf(d.required_time, 0.001)
	var in_range := train.speed_kmh >= d.min_speed_kmh - 0.0001 and train.speed_kmh <= d.max_speed_kmh + 0.0001
	if in_range:
		rt["was_in_range"] = true
		rt["in_range_time"] = float(rt.get("in_range_time", 0.0)) + delta
		var t := float(rt["in_range_time"])
		_set_progress(p, t / required, "%.1f / %.1f с" % [minf(t, required), required])
		if t >= required - 0.000001:
			_complete(p)
	else:
		if bool(rt.get("was_in_range", false)):
			p.add_violation()
			rt["was_in_range"] = false
		var t := 0.0 if d.reset_on_exit else maxf(float(rt.get("in_range_time", 0.0)) - d.decay_per_second * delta, 0.0)
		rt["in_range_time"] = t
		_set_progress(p, t / required, "%.1f / %.1f с" % [minf(t, required), required])


func _tick_fuel_economy(p: ChallengeProgress) -> void:
	var d := p.definition
	var traveled := maxf(train.distance - float(p.runtime.get("start_distance", train.distance)), 0.0)
	var burned := int(p.runtime.get("burned", 0))
	var required := maxf(d.required_distance, 0.001)
	_set_progress(p, traveled / required, "%d / %d м · %d / %d угля" % [roundi(minf(traveled, required)), roundi(required), burned, d.max_fuel_burn])
	if burned > d.max_fuel_burn:
		_fail(p, "Перерасход угля: %d > %d" % [burned, d.max_fuel_burn])
	elif traveled >= required - 0.000001:
		_complete(p)


func _tick_timed_checkpoint(p: ChallengeProgress) -> void:
	var d := p.definition
	var target := network.get_segment(d.target_segment_id) if network != null else null
	if target == null:
		return
	var target_distance := d.target_distance if d.target_distance > 0.0 else target.get_length()
	if train.current_segment == target and train.segment_distance >= target_distance - 0.0001:
		_set_progress(p, 1.0, "Точка достигнута")
		_complete(p)
		return
	var remaining := _remaining_to_checkpoint(d)
	var initial := float(p.runtime.get("initial_remaining", -1.0))
	if remaining >= 0.0 and initial > 0.0:
		_set_progress(p, 1.0 - remaining / initial, "До точки: %d м" % roundi(remaining))


func _tick_collect(p: ChallengeProgress) -> void:
	var d := p.definition
	var collected := int(p.runtime.get("collected", 0))
	_set_progress(p, float(collected) / maxf(float(d.required_amount), 1.0), "%d / %d" % [collected, d.required_amount])
	if collected >= d.required_amount:
		_complete(p)


func _tick_climb(p: ChallengeProgress, delta: float) -> void:
	var d := p.definition
	var target := network.get_segment(d.target_segment_id) if network != null else null
	if target == null or train.current_segment == null:
		return
	var rt := p.runtime
	var current_id := train.current_segment.segment_id
	var last_id := StringName(rt.get("last_segment_id", &""))
	var entered := bool(rt.get("entered", false))
	if train.current_segment == target:
		# Порог входа растёт с шагом кадра, чтобы редкий кадр не пропускал начало подъёма.
		var entry_window := maxf(1.0, absf(train.speed_mps) * delta + 0.25)
		if not entered and last_id != target.segment_id and train.segment_distance <= entry_window:
			entered = true
			rt["entered"] = true
		if entered:
			var length := maxf(target.get_length(), 0.001)
			_set_progress(p, train.segment_distance / length, "%d / %d м" % [roundi(minf(train.segment_distance, length)), roundi(length)])
			if train.segment_distance >= length - 0.05:
				_complete(p)
				return
	elif entered and last_id == target.segment_id:
		_set_progress(p, 1.0, "Подъём пройден")
		_complete(p)
		return
	rt["last_segment_id"] = current_id


func _tick_careful(p: ChallengeProgress) -> void:
	var d := p.definition
	var target := network.get_segment(d.target_segment_id) if network != null else null
	if target == null or train.current_segment == null:
		return
	var length := target.get_length()
	var zone_start := clampf(d.zone_start, 0.0, length)
	var zone_end := length if d.zone_end < 0.0 else clampf(d.zone_end, zone_start, length)
	var rt := p.runtime
	var current_id := train.current_segment.segment_id
	var last_id := StringName(rt.get("last_segment_id", &""))
	var entered := bool(rt.get("entered", false))
	if train.current_segment == target:
		var sd := train.segment_distance
		if not entered and sd >= zone_start - 0.001 and sd <= zone_end + 0.001:
			entered = true
			rt["entered"] = true
		if entered:
			if not bool(rt.get("violated", false)) and train.speed_kmh > d.max_speed_kmh + d.speed_tolerance_kmh:
				rt["violated"] = true
				p.add_violation()
				if d.fail_on_violation:
					_fail(p, "Превышение скорости: %d км/ч > %d" % [roundi(train.speed_kmh), roundi(d.max_speed_kmh)])
					return
			var span := maxf(zone_end - zone_start, 0.001)
			var frac := clampf((sd - zone_start) / span, 0.0, 1.0)
			_set_progress(p, frac, "%d / %d км/ч · %d м" % [roundi(train.speed_kmh), roundi(d.max_speed_kmh), roundi(maxf(zone_end - sd, 0.0))])
			if sd >= zone_end - 0.05:
				_set_progress(p, 1.0)
				_complete(p)
				return
	elif entered and last_id == target.segment_id:
		_set_progress(p, 1.0)
		_complete(p)
		return
	rt["last_segment_id"] = current_id


func _set_progress(p: ChallengeProgress, value: float, detail: String = "") -> void:
	p.progress = clampf(value, 0.0, 1.0)
	if not detail.is_empty():
		p.detail = detail
	var quarter := int(floor(p.progress * 4.0 + 0.0001))
	var last := int(p.runtime.get("notified_quarter", 0))
	if quarter > last:
		p.runtime["notified_quarter"] = quarter
		if quarter < 4:
			challenge_progressed.emit(p)


func _remaining_to_checkpoint(d: ChallengeDefinition) -> float:
	if network == null or train == null or train.current_segment == null:
		return -1.0
	var target := network.get_segment(d.target_segment_id)
	if target == null:
		return -1.0
	var target_distance := d.target_distance if d.target_distance > 0.0 else target.get_length()
	var segment: TrackSegment = train.current_segment
	var distance := 0.0
	var first := true
	var guard := 0
	while segment != null and guard < 64:
		if segment == target:
			if first:
				return maxf(target_distance - train.segment_distance, 0.0)
			return distance + target_distance
		if first:
			distance += segment.get_length() - train.segment_distance
			first = false
		else:
			distance += segment.get_length()
		segment = network.get_active_next(segment)
		guard += 1
	return -1.0


func _check_extra(p: ChallengeProgress) -> bool:
	var d := p.definition
	match d.extra_condition:
		ChallengeDefinition.ExtraCondition.FINISH_EARLY:
			return d.time_limit > 0.0 and p.elapsed <= d.time_limit * d.extra_time_fraction + 0.000001
		ChallengeDefinition.ExtraCondition.NO_OVERHEAT:
			var overheated := bool(p.runtime.get("overheated", false))
			if train != null and train.engine != null and train.engine.is_overheated():
				overheated = true
			return not overheated
	return false


func _complete(p: ChallengeProgress) -> void:
	if p.state != ChallengeProgress.State.ACTIVE:
		return
	p.state = ChallengeProgress.State.COMPLETED
	p.progress = 1.0
	p.extra_achieved = _check_extra(p)
	var result := {"granted": false, "coins": 0, "resources": {}, "summary": ""}
	if rewards != null and p.reward_key != &"":
		result = rewards.grant(p.reward_key, p.definition.reward, &"challenge", "Испытание «%s»" % p.definition.title, p.flawless, p.extra_achieved)
	p.rewarded = bool(result.get("granted", false))
	p.reward_summary = String(result.get("summary", ""))
	if not p.is_temporary:
		_status_by_id[p.definition.id] = ChallengeProgress.State.COMPLETED
	_active.erase(p)
	challenge_completed.emit(p, result)
	challenge_finished.emit(p)


func _fail(p: ChallengeProgress, reason: String) -> void:
	if p.state != ChallengeProgress.State.ACTIVE:
		return
	p.state = ChallengeProgress.State.FAILED
	p.fail_reason = reason
	if not p.is_temporary:
		_status_by_id[p.definition.id] = ChallengeProgress.State.FAILED
	_active.erase(p)
	challenge_failed.emit(p, reason)
	challenge_finished.emit(p)


func _on_resource_changed(resource_id: StringName, amount: int) -> void:
	if resource_id != &"coal":
		return
	if amount < _last_coal:
		var burned := _last_coal - amount
		for progress in _active:
			if progress.definition.type == ChallengeDefinition.Type.FUEL_ECONOMY:
				progress.runtime["burned"] = int(progress.runtime.get("burned", 0)) + burned
	_last_coal = amount


func _on_resource_added(resource_id: StringName, amount: int, source: StringName) -> void:
	if source != &"pickup":
		return
	for progress in _active:
		if progress.definition.type != ChallengeDefinition.Type.COLLECT_RESOURCES:
			continue
		if progress.definition.target_resource == &"" or progress.definition.target_resource == resource_id:
			progress.runtime["collected"] = int(progress.runtime.get("collected", 0)) + amount
