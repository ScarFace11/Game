class_name EventManager
extends Node
## Случайные события на маршруте: генерация по вероятности/частоте/дистанции,
## не более одного активного события, без повтора типа подряд, с отключением
## типов и привязкой к сегментам маршрута. Не меняет скорость и не двигает поезд.

signal event_started(definition: EventDefinition, detail: String)
signal event_finished(definition: EventDefinition, success: bool, message: String)

## Локомотив (позиция, скорость, сегмент).
@export var train: TrainController
## Сеть путей.
@export var network: TrackNetwork
## Инвентарь (тайники и проверка места).
@export var inventory: ResourceInventory
## Испытания (для временного испытания события).
@export var challenges: ChallengeManager
## Единая выдача наград.
@export var rewards: RewardSystem
## Контейнер для временных тайников/маркеров (обычно узел Pickups).
@export var pickups_root: Node3D
## Определения событий.
@export var definitions: Array[EventDefinition] = []
## Общий выключатель логики.
@export var enabled := true
## Автоматическая генерация (отладочный запуск работает и при false).
@export var auto_generate := true
## Битовая маска включённых типов (отключение типов событий).
@export_flags("Обнаружение ресурсов:1", "Заброшенный груз:2", "Временное испытание:4", "Ограничение скорости:8", "Альтернативный маршрут:16") var enabled_types := 31
## Интервал между попытками генерации, с (частота).
@export var check_interval := 12.0
## Вероятность запуска события за одну попытку, 0..1.
@export var chance := 0.35
## Задержка до первой попытки генерации, с.
@export var initial_delay := 20.0
## Минимальный путь между стартами событий, м.
@export var min_distance_between_events := 180.0
## Сколько секунд живёт событие до истечения (кроме временного испытания).
@export var max_event_duration := 90.0
## На каком расстоянии впереди появляются тайник/груз, м.
@export var spawn_ahead_distance := 30.0
## Радиус обнаружения заброшенного груза, м.
@export var cargo_radius := 10.0
## Длина зоны временного ограничения скорости, м.
@export var speed_limit_zone_length := 90.0
## Зерно ГПСЧ; 0 — случайное.
@export var random_seed := 0

var _rng := RandomNumberGenerator.new()
var _next_check_in := 0.0
var _last_event_distance := -INF
var _last_type := -1
var _serial := 0
var _active: Dictionary = {}


func _ready() -> void:
	if network == null and train != null:
		network = train.network
	if inventory == null and train != null:
		inventory = train.inventory
	if random_seed != 0:
		_rng.seed = random_seed
	else:
		_rng.randomize()
	_next_check_in = initial_delay
	if challenges != null:
		challenges.challenge_finished.connect(_on_challenge_finished)


func _unhandled_input(event: InputEvent) -> void:
	if enabled and event.is_action_pressed("debug_force_event"):
		if debug_trigger_random():
			get_viewport().set_input_as_handled()


func is_active() -> bool:
	return not _active.is_empty()


func get_active_definition() -> EventDefinition:
	return _active.get("definition") as EventDefinition if not _active.is_empty() else null


func get_active_detail() -> String:
	return String(_active.get("detail", "")) if not _active.is_empty() else ""


## Принудительный запуск конкретного события по id (отладка/тесты).
## Игнорирует маску типов, вероятность и запрет повтора, но не запускает
## второе событие одновременно и проверяет достижимость на текущем маршруте.
func trigger_event(event_id: StringName) -> bool:
	if not enabled or not _active.is_empty():
		return false
	for definition in definitions:
		if definition != null and definition.id == event_id:
			return _begin(definition, true)
	return false


## Отладочный принудительный запуск случайного подходящего события (F4):
## без проверки вероятности, интервала и дистанции; маска типов и запрет
## повтора подряд сохраняются.
func debug_trigger_random() -> bool:
	if not enabled or not _active.is_empty():
		return false
	return _trigger_random()


func _physics_process(delta: float) -> void:
	if not enabled or train == null:
		return
	if not _active.is_empty():
		_update_active(delta)
		return
	if not auto_generate:
		return
	_next_check_in -= delta
	if _next_check_in > 0.0:
		return
	_next_check_in = maxf(check_interval, 0.1)
	if train.distance - _last_event_distance < min_distance_between_events:
		return
	if _rng.randf() >= chance:
		return
	_trigger_random()


func _trigger_random() -> bool:
	var candidates: Array[EventDefinition] = []
	var total := 0.0
	for definition in definitions:
		if definition == null or not definition.enabled:
			continue
		if int(definition.type) == _last_type:
			continue
		if not _can_start(definition, false):
			continue
		var weight := maxf(definition.weight, 0.001)
		candidates.append(definition)
		total += weight
	if candidates.is_empty() or total <= 0.0:
		return false
	var roll := _rng.randf() * total
	var chosen: EventDefinition = candidates[candidates.size() - 1]
	for definition in candidates:
		roll -= maxf(definition.weight, 0.001)
		if roll <= 0.0:
			chosen = definition
			break
	return _begin(chosen, false)


func _type_enabled(type: int) -> bool:
	return (enabled_types & (1 << type)) != 0


func _can_start(definition: EventDefinition, ignore_type_mask: bool) -> bool:
	if definition == null or not definition.enabled or definition.id == &"":
		return false
	if train == null or train.current_segment == null:
		return false
	if not ignore_type_mask and not _type_enabled(int(definition.type)):
		return false
	if not definition.route_segments.is_empty() and not definition.route_segments.has(train.current_segment.segment_id):
		return false
	match definition.type:
		EventDefinition.Type.RESOURCE_DISCOVERY:
			if inventory == null or inventory.get_definition(definition.resource_id) == null:
				return false
			if inventory.get_space(definition.resource_id) <= 0:
				return false
			return not _pick_spot_along_route(spawn_ahead_distance).is_empty()
		EventDefinition.Type.ABANDONED_CARGO:
			return not _pick_spot_along_route(spawn_ahead_distance).is_empty()
		EventDefinition.Type.TEMPORARY_CHALLENGE:
			if challenges == null or not challenges.has_capacity():
				return false
			var temp := definition.temporary_challenge
			if temp == null or temp.time_limit <= 0.0:
				return false
			return _challenge_startable(temp)
		EventDefinition.Type.SPEED_LIMIT:
			return not _speed_limit_spot().is_empty()
		EventDefinition.Type.ALTERNATIVE_ROUTE:
			return _alternative_route_info(definition).size() == 2
	return false


func _challenge_startable(definition: ChallengeDefinition) -> bool:
	match definition.type:
		ChallengeDefinition.Type.TIMED_CHECKPOINT, ChallengeDefinition.Type.CLIMB, ChallengeDefinition.Type.CAREFUL_DRIVING:
			if network == null:
				return false
			var target := network.get_segment(definition.target_segment_id)
			return target != null and _is_segment_ahead(target, true)
	return true


func _is_segment_ahead(target: TrackSegment, allow_current: bool) -> bool:
	if network == null or train == null or train.current_segment == null or target == null:
		return false
	if train.current_segment == target:
		return allow_current
	var segment := network.get_active_next(train.current_segment)
	var guard := 0
	while segment != null and guard < 64:
		if segment == target:
			return true
		segment = network.get_active_next(segment)
		guard += 1
	return false


## Точка впереди по текущему активному маршруту: {segment_id, distance} или {}.
func _pick_spot_along_route(ahead: float) -> Dictionary:
	if network == null or train == null or train.current_segment == null:
		return {}
	var segment := train.current_segment
	var remaining := ahead
	var guard := 0
	while segment != null and guard < 32:
		var start := train.segment_distance if segment == train.current_segment else 0.0
		var available := segment.get_length() - start
		if remaining <= available - 5.0:
			return {"segment_id": segment.segment_id, "distance": start + remaining}
		# За развилкой ветка ещё не выбрана — не ставим туда тайник.
		if network.is_junction(segment):
			return {}
		remaining -= available
		segment = network.get_active_next(segment)
		guard += 1
	return {}


func _speed_limit_spot() -> Dictionary:
	if train == null or train.current_segment == null:
		return {}
	var length := train.current_segment.get_length()
	var zone_start := train.segment_distance + 15.0
	var zone_end := minf(length, zone_start + speed_limit_zone_length)
	if zone_start >= length or zone_end - zone_start < 30.0:
		return {}
	return {"segment_id": train.current_segment.segment_id, "start": zone_start, "end": zone_end}


func _alternative_route_info(definition: EventDefinition) -> Array:
	if network == null:
		return []
	var junction := network.get_segment(definition.junction_segment_id)
	var branch := network.get_segment(definition.alternative_branch_id)
	if junction == null or branch == null or not network.is_junction(junction):
		return []
	if not network.get_outgoing(junction).has(branch):
		return []
	if not _is_segment_ahead(junction, true):
		return []
	return [junction, branch]


func _begin(definition: EventDefinition, ignore_type_mask: bool) -> bool:
	if not _can_start(definition, ignore_type_mask):
		return false
	var serial := _serial + 1
	var key := StringName("event:%s:%d" % [definition.id, serial])
	var runtime := {"key": key, "node": null}
	var detail := ""
	match definition.type:
		EventDefinition.Type.RESOURCE_DISCOVERY:
			var spot := _pick_spot_along_route(spawn_ahead_distance)
			if spot.is_empty():
				return false
			var pickup := ResourcePickup.new()
			pickup.name = "EventPickup_%d" % serial
			pickup.network = network
			pickup.segment_id = StringName(spot["segment_id"])
			pickup.distance_along = float(spot["distance"])
			pickup.lateral_offset = 3.8
			pickup.height = 1.0
			pickup.definition = inventory.get_definition(definition.resource_id)
			pickup.amount = definition.amount
			pickup.inventory = inventory
			pickup.target = train
			_container().add_child(pickup)
			pickup.collected.connect(_on_event_pickup_collected.bind(pickup))
			runtime["node"] = pickup
			detail = "Тайник: %s ×%d впереди" % [_resource_name(definition.resource_id), definition.amount]
		EventDefinition.Type.ABANDONED_CARGO:
			var spot := _pick_spot_along_route(spawn_ahead_distance)
			if spot.is_empty():
				return false
			var marker := _create_cargo_marker(spot, serial)
			runtime["node"] = marker
			detail = "Заброшенный груз впереди"
		EventDefinition.Type.TEMPORARY_CHALLENGE:
			var challenge := challenges.start_temporary(definition.temporary_challenge, StringName("event:%s:%d:challenge" % [definition.id, serial]))
			if challenge == null:
				return false
			runtime["challenge"] = challenge
			detail = "Временное испытание: %s" % definition.temporary_challenge.title
		EventDefinition.Type.SPEED_LIMIT:
			var spot := _speed_limit_spot()
			if spot.is_empty():
				return false
			runtime["segment_id"] = StringName(spot["segment_id"])
			runtime["start"] = float(spot["start"])
			runtime["end"] = float(spot["end"])
			runtime["limit"] = definition.speed_limit_kmh
			runtime["entered"] = false
			runtime["violated"] = false
			detail = "Ограничение %d км/ч впереди" % roundi(definition.speed_limit_kmh)
		EventDefinition.Type.ALTERNATIVE_ROUTE:
			var info := _alternative_route_info(definition)
			if info.size() != 2:
				return false
			var junction: TrackSegment = info[0]
			var branch: TrackSegment = info[1]
			runtime["junction"] = junction
			runtime["branch"] = branch
			runtime["last_segment_id"] = train.current_segment.segment_id
			detail = "Развилка «%s»: выберите «%s» (A/D, E)" % [junction.get_display_name(), branch.get_display_name()]
	_serial = serial
	_active = {
		"definition": definition,
		"runtime": runtime,
		"detail": detail,
		"elapsed": 0.0,
		"key": key,
	}
	_last_type = int(definition.type)
	_last_event_distance = train.distance
	event_started.emit(definition, detail)
	return true


func _container() -> Node:
	return pickups_root if pickups_root != null else self


func _create_cargo_marker(spot: Dictionary, serial: int) -> MeshInstance3D:
	var marker := MeshInstance3D.new()
	marker.name = "EventCargo_%d" % serial
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.4, 1.0, 1.8)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.78, 0.52, 0.18)
	material.emission_enabled = true
	material.emission = material.albedo_color
	material.emission_energy_multiplier = 0.5
	material.roughness = 0.6
	mesh.material = material
	marker.mesh = mesh
	var segment := network.get_segment(StringName(spot["segment_id"]))
	var frame := segment.global_transform * segment.get_frame(float(spot["distance"]))
	var position := frame.origin + frame.basis.x * -4.5 + frame.basis.y * 0.6
	_container().add_child(marker)
	marker.global_position = position
	return marker


func _resource_name(resource_id: StringName) -> String:
	if inventory != null:
		var definition := inventory.get_definition(resource_id)
		if definition != null:
			return definition.display_name
	return String(resource_id)


func _update_active(delta: float) -> void:
	if _active.is_empty() or train == null or train.current_segment == null:
		return
	var definition: EventDefinition = _active["definition"]
	var runtime: Dictionary = _active["runtime"]
	if definition.type != EventDefinition.Type.TEMPORARY_CHALLENGE:
		_active["elapsed"] = float(_active["elapsed"]) + delta
	match definition.type:
		EventDefinition.Type.RESOURCE_DISCOVERY:
			var pickup = runtime.get("node")
			if pickup == null or not is_instance_valid(pickup):
				_finish_active(false, "Тайник исчез")
				return
			_active["detail"] = "Тайник: %s ×%d — заберите по пути" % [_resource_name(definition.resource_id), definition.amount]
		EventDefinition.Type.ABANDONED_CARGO:
			var marker = runtime.get("node")
			if marker == null or not is_instance_valid(marker):
				_finish_active(false, "Груз исчез")
				return
			var distance := train.global_position.distance_to((marker as Node3D).global_position)
			_active["detail"] = "До груза: %d м" % roundi(distance)
			if distance <= cargo_radius:
				_finish_active(true, "Груз найден")
				return
		EventDefinition.Type.TEMPORARY_CHALLENGE:
			var challenge = runtime.get("challenge")
			if challenge is ChallengeProgress:
				_active["detail"] = "Временное испытание: %s" % (challenge as ChallengeProgress).definition.title
		EventDefinition.Type.SPEED_LIMIT:
			_update_speed_limit(runtime)
		EventDefinition.Type.ALTERNATIVE_ROUTE:
			_update_alternative_route(runtime, definition)
	if _active.is_empty() or definition.type == EventDefinition.Type.TEMPORARY_CHALLENGE:
		return
	if float(_active["elapsed"]) >= max_event_duration:
		_finish_active(false, "Событие истекло")


func _update_speed_limit(runtime: Dictionary) -> void:
	var current := train.current_segment
	var segment_id: StringName = runtime["segment_id"]
	var limit := float(runtime["limit"])
	if current.segment_id != segment_id:
		if bool(runtime.get("entered", false)):
			_finish_active(true, "Ограничение %d км/ч соблюдено" % roundi(limit))
		return
	var sd := train.segment_distance
	var zone_start := float(runtime["start"])
	var zone_end := float(runtime["end"])
	if not bool(runtime.get("entered", false)):
		if sd < zone_start - 0.001:
			_active["detail"] = "Ограничение %d км/ч через %d м" % [roundi(limit), roundi(maxf(zone_start - sd, 0.0))]
			return
		runtime["entered"] = true
	if not bool(runtime.get("violated", false)) and train.speed_kmh > limit + 0.25:
		runtime["violated"] = true
		_finish_active(false, "Ограничение %d км/ч нарушено (%d км/ч)" % [roundi(limit), roundi(train.speed_kmh)])
		return
	_active["detail"] = "Ограничение %d км/ч · до конца участка %d м" % [roundi(limit), roundi(maxf(zone_end - sd, 0.0))]
	if sd >= zone_end - 0.05:
		_finish_active(true, "Ограничение %d км/ч соблюдено" % roundi(limit))


func _update_alternative_route(runtime: Dictionary, definition: EventDefinition) -> void:
	var junction: TrackSegment = runtime.get("junction")
	var branch: TrackSegment = runtime.get("branch")
	if junction == null or branch == null:
		return
	var current_id := train.current_segment.segment_id
	var last_id := StringName(runtime.get("last_segment_id", current_id))
	if last_id == junction.segment_id and current_id != junction.segment_id:
		if current_id == branch.segment_id:
			_finish_active(true, "Выбрана альтернативная ветка «%s»" % branch.get_display_name())
		else:
			_finish_active(false, "Выбрана другая ветка")
		return
	runtime["last_segment_id"] = current_id
	_active["detail"] = "Развилка «%s»: выберите «%s» (A/D, E)" % [junction.get_display_name(), branch.get_display_name()]


func _finish_active(success: bool, message: String) -> void:
	if _active.is_empty():
		return
	var definition: EventDefinition = _active["definition"]
	var runtime: Dictionary = _active["runtime"]
	var key := StringName(_active["key"])
	var node = runtime.get("node")
	if node != null and is_instance_valid(node):
		node.queue_free()
	var final_message := message
	if success and definition.type != EventDefinition.Type.TEMPORARY_CHALLENGE and definition.reward != null and rewards != null:
		var result := rewards.grant(key, definition.reward, &"event", "Событие «%s»" % definition.title)
		var summary := String(result.get("summary", ""))
		if not summary.is_empty():
			final_message += " · Награда: " + summary
	_active.clear()
	event_finished.emit(definition, success, final_message)


func _on_event_pickup_collected(_definition: ResourceDefinition, _amount: int, pickup: ResourcePickup) -> void:
	if _active.is_empty() or _active["definition"].type != EventDefinition.Type.RESOURCE_DISCOVERY:
		return
	if _active["runtime"].get("node") == pickup:
		_finish_active(true, "Тайник найден")


func _on_challenge_finished(progress: ChallengeProgress) -> void:
	if _active.is_empty():
		return
	var definition: EventDefinition = _active["definition"]
	if definition.type != EventDefinition.Type.TEMPORARY_CHALLENGE:
		return
	if _active["runtime"].get("challenge") != progress:
		return
	var success := progress.state == ChallengeProgress.State.COMPLETED
	var message := "Испытание выполнено" if success else "Испытание провалено: %s" % progress.fail_reason
	if success and not progress.reward_summary.is_empty():
		message += " · Награда: " + progress.reward_summary
	_finish_active(success, message)
