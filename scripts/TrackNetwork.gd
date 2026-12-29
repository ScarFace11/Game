class_name TrackNetwork
extends Node3D
## Сеть связанных сегментов пути. Сегменты — дочерние узлы TrackSegment.
## Сеть проверяет совместимость соединений, строит визуал пути, хранит
## состояние развилок (выбранная и подтверждённая ветка) и отладочный вид.
## Движением поезда не управляет: только отвечает на запросы о следующих сегментах.

## Испускается при смене выбранной/подтверждённой ветки или сбросе развилки.
signal junction_changed(segment: TrackSegment)

@export_group("Track")
## Профиль пути (колея, рельсы, шпалы, балласт). Если не задан — значения по умолчанию.
@export var profile: TrackProfile
## Идентификатор сегмента, с которого начинается движение по умолчанию.
@export var start_segment_id: StringName = &"start"

@export_group("Connections")
## Допустимое расстояние между концом одного сегмента и началом следующего, м.
@export var connection_position_tolerance := 0.05
## Допустимый угол между направлениями движения на стыке, градусы.
@export var connection_angle_tolerance_degrees := 3.0

@export_group("Junctions")
## Расстояние до конца сегмента, с которого доступно переключение развилки, м.
@export var junction_approach_distance := 75.0

@export_group("Debug")
## Показывать отладочную визуализацию сети (переключается и клавишей F3).
@export var debug_visuals := false

var _segments: Array[TrackSegment] = []
var _by_id: Dictionary = {}
var _outgoing: Dictionary = {}
var _selected: Dictionary = {}
var _confirmed: Dictionary = {}
var _connection_errors := PackedStringArray()
var _debug_view: TrackDebugView


func _ready() -> void:
	if profile == null:
		profile = TrackProfile.new()
	if not junction_changed.is_connected(_on_junction_changed):
		junction_changed.connect(_on_junction_changed)
	_collect_segments()
	_build_connections()
	for segment in _segments:
		segment.add_child(TrackBuilder.build_segment(segment, profile))
	if debug_visuals:
		set_debug_enabled(true)


func _collect_segments() -> void:
	for child in get_children():
		if not child is TrackSegment:
			continue
		var segment := child as TrackSegment
		if segment.curve == null or segment.curve.point_count < 2 or segment.get_length() <= 0.0:
			_report_error("сегмент '%s' пропущен: нет непустой Curve3D." % segment.name)
			continue
		if segment.segment_id == &"":
			_report_error("сегмент '%s' пропущен: не задан segment_id." % segment.name)
			continue
		if _by_id.has(segment.segment_id):
			_report_error("сегмент '%s' пропущен: segment_id '%s' уже занят." % [segment.name, segment.segment_id])
			continue
		_segments.append(segment)
		_by_id[segment.segment_id] = segment
		var empty: Array[TrackSegment] = []
		_outgoing[segment] = empty


func _build_connections() -> void:
	for segment in _segments:
		var outgoing: Array[TrackSegment] = _outgoing[segment]
		for path in segment.next_segment_paths:
			var next := segment.get_node_or_null(path) as TrackSegment
			if next == null or not _outgoing.has(next):
				_report_error("соединение '%s' -> '%s' отклонено: следующий сегмент не найден." % [segment.segment_id, path])
				continue
			if outgoing.has(next):
				_report_error("соединение '%s' -> '%s' отклонено: повтор." % [segment.segment_id, next.segment_id])
				continue
			var reason := validate_join(segment.get_end_global_frame(), next.get_start_global_frame())
			if not reason.is_empty():
				_report_error("соединение '%s' -> '%s' отклонено: %s" % [segment.segment_id, next.segment_id, reason])
				continue
			outgoing.append(next)
		if outgoing.size() > 1:
			_selected[segment] = 0
			_confirmed[segment] = 0


## Проверяет совместимость стыка: конец from_frame и начало to_frame.
## Возвращает пустую строку, если стык допустим, иначе — причину отказа.
func validate_join(from_frame: Transform3D, to_frame: Transform3D) -> String:
	var gap := from_frame.origin.distance_to(to_frame.origin)
	if gap > connection_position_tolerance:
		return "точки соединения разнесены на %.3f м (допуск %.3f м)" % [gap, connection_position_tolerance]
	var from_forward := (-from_frame.basis.z).normalized()
	var to_forward := (-to_frame.basis.z).normalized()
	var angle := rad_to_deg(from_forward.angle_to(to_forward))
	if angle > connection_angle_tolerance_degrees:
		return "направления расходятся на %.1f° (допуск %.1f°)" % [angle, connection_angle_tolerance_degrees]
	return ""


func _report_error(message: String) -> void:
	_connection_errors.append(message)
	push_error("TrackNetwork: " + message)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_toggle"):
		set_debug_enabled(not is_debug_enabled())
		get_viewport().set_input_as_handled()


# --- Доступ к сегментам и соединениям ---

func get_segments() -> Array[TrackSegment]:
	var result: Array[TrackSegment] = []
	for segment in _segments:
		result.append(segment)
	return result


func get_segment(segment_id: StringName) -> TrackSegment:
	return _by_id.get(segment_id) as TrackSegment


func get_start_segment() -> TrackSegment:
	return get_segment(start_segment_id)


## Исходящие соединения сегмента в порядке вариантов развилки.
func get_outgoing(segment: TrackSegment) -> Array[TrackSegment]:
	var result: Array[TrackSegment] = []
	if segment == null or not _outgoing.has(segment):
		return result
	var source: Array[TrackSegment] = _outgoing[segment]
	for next in source:
		result.append(next)
	return result


func get_choice_count(segment: TrackSegment) -> int:
	if segment == null or not _outgoing.has(segment):
		return 0
	return (_outgoing[segment] as Array).size()


func is_junction(segment: TrackSegment) -> bool:
	return get_choice_count(segment) > 1


## Следующий сегмент по подтверждённой ветке; null — тупик.
func get_active_next(segment: TrackSegment) -> TrackSegment:
	if segment == null or not _outgoing.has(segment):
		return null
	var outgoing: Array[TrackSegment] = _outgoing[segment]
	if outgoing.is_empty():
		return null
	if outgoing.size() == 1:
		return outgoing[0]
	return outgoing[int(_confirmed.get(segment, 0))]


## Ошибки, обнаруженные при построении сети (отклонённые соединения и т.п.).
func get_connection_errors() -> PackedStringArray:
	return _connection_errors


# --- Развилки ---

func get_selected_index(segment: TrackSegment) -> int:
	return int(_selected.get(segment, 0))


func get_confirmed_index(segment: TrackSegment) -> int:
	return int(_confirmed.get(segment, 0))


## Циклически сдвигает выбранную (ещё не подтверждённую) ветку развилки.
func select_relative(segment: TrackSegment, step: int) -> void:
	if not is_junction(segment):
		return
	var count := get_choice_count(segment)
	var current := get_selected_index(segment)
	var next := posmod(current + step, count)
	if next == current:
		return
	_selected[segment] = next
	junction_changed.emit(segment)


## Подтверждает выбранную ветку — именно по ней поедет поезд.
func confirm_selection(segment: TrackSegment) -> void:
	if not is_junction(segment):
		return
	_confirmed[segment] = get_selected_index(segment)
	junction_changed.emit(segment)


## Сброс развилки после её прохождения: выбор снова по умолчанию (первая ветка).
func reset_junction(segment: TrackSegment) -> void:
	if not is_junction(segment):
		return
	_selected[segment] = 0
	_confirmed[segment] = 0
	junction_changed.emit(segment)


# --- Отладочный вид ---

func is_debug_enabled() -> bool:
	return _debug_view != null


func set_debug_enabled(enabled: bool) -> void:
	debug_visuals = enabled
	if enabled:
		if _debug_view == null:
			_debug_view = TrackDebugView.new()
			_debug_view.name = "Debug"
			add_child(_debug_view)
			_debug_view.build(self, get_segments(), _outgoing)
		_debug_view.visible = true
	elif _debug_view != null:
		_debug_view.queue_free()
		_debug_view = null


func _on_junction_changed(_segment: TrackSegment) -> void:
	if _debug_view != null:
		_debug_view.refresh_junctions()
