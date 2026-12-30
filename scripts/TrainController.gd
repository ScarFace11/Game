class_name TrainController
extends Node3D
## Движение локомотива по сети сегментов TrackNetwork.
## Положение задаётся парой (сегмент, расстояние вдоль его Curve3D); при
## достижении конца сегмента поезд переходит на следующий по выбранной ветке
## развилки, сохраняя скорость. Скорость меняется только через ускорение,
## торможение и сопротивление в _physics_process().

@export_group("Track")
## Сеть путей, по которой движется локомотив.
@export var network: TrackNetwork
## Идентификатор сегмента, на котором стартует локомотив.
@export var start_segment_id: StringName = &"start"
## Начальная позиция вдоль стартового сегмента, м.
@export var start_distance := 8.0

@export_group("Engine")
## Топливная система локомотива (необязательна: без неё тяга не ограничена топливом).
@export var fuel: FuelSystem
## Система температуры/эффективности двигателя (необязательна).
@export var engine: EngineSystem
## Инвентарь игрока (для топливной системы; задаётся в Main.tscn).
@export var inventory: ResourceInventory
## Единый источник характеристик (необязателен: без него действуют значения полей ниже).
@export var stats: LocomotiveStats

@export_group("Speed")
## Максимальная допустимая скорость, км/ч (ограничение скорости).
@export var max_speed_kmh := 60.0

@export_group("Forces")
## Ускорение при полной мощности, м/с².
@export var max_acceleration := 0.9
## Замедление при полном торможении, м/с².
@export var max_brake_deceleration := 1.8
## Линейный коэффициент сопротивления движению, 1/с.
@export var drag_linear := 0.02
## Квадратичный коэффициент сопротивления движению, 1/м.
@export var drag_quadratic := 0.0008

@export_group("Controls")
## Скорость нарастания мощности при удержании W, долей/с.
@export var power_build_rate := 0.5
## Скорость сброса мощности при отпускании W, долей/с.
@export var power_release_rate := 0.8
## Скорость нарастания торможения при удержании S, долей/с.
@export var brake_build_rate := 1.5
## Скорость сброса торможения при отпускании S, долей/с.
@export var brake_release_rate := 2.5

var _speed := 0.0
var _throttle := 0.0
var _brake := 0.0
var _total_distance := 0.0
var _segment: TrackSegment
var _segment_distance := 0.0


## Текущая скорость, м/с.
var speed_mps: float:
	get:
		return _speed

## Текущая скорость, км/ч.
var speed_kmh: float:
	get:
		return _speed * 3.6

## Текущая мощность двигателя (эффективная тяга), 0..1: положение регулятора,
## умноженное на эффективность двигателя; 0 при отсутствии топлива.
var power: float:
	get:
		if fuel != null and fuel.is_empty():
			return 0.0
		return _throttle * (engine.efficiency if engine != null else 1.0)

## Положение регулятора (нажатие W), 0..1, независимо от топлива и нагрева.
var throttle: float:
	get:
		return _throttle

## Текущее торможение, 0..1.
var brake: float:
	get:
		return _brake

## Пройденный по сети путь, м.
var distance: float:
	get:
		return _total_distance

## Сегмент, на котором сейчас находится локомотив.
var current_segment: TrackSegment:
	get:
		return _segment

## Расстояние от начала текущего сегмента, м.
var segment_distance: float:
	get:
		return _segment_distance


func _apply_stats() -> void:
	if stats == null:
		return
	max_acceleration = stats.get_value(&"engine_power")
	max_speed_kmh = stats.get_value(&"effective_max_speed_kmh")
	max_brake_deceleration = stats.get_value(&"brake_deceleration")
	brake_build_rate = stats.get_value(&"brake_build_rate")
	drag_linear = stats.get_value(&"drag_linear")
	drag_quadratic = stats.get_value(&"drag_quadratic")
	_speed = minf(_speed, max_speed_kmh / 3.6)


func _ready() -> void:
	if stats != null:
		if not stats.stats_changed.is_connected(_apply_stats):
			stats.stats_changed.connect(_apply_stats)
		_apply_stats()
		var visuals := get_node_or_null("Model/UpgradeVisuals") as UpgradeVisualController
		if visuals != null:
			visuals.bind_upgrades(stats.get_upgrade_manager())
	if network == null:
		push_error("TrainController: не задана сеть путей (network).")
		set_physics_process(false)
		return
	var segment := network.get_segment(start_segment_id)
	if segment == null:
		push_error("TrainController: в сети нет стартового сегмента '%s'." % start_segment_id)
		set_physics_process(false)
		return
	_segment = segment
	_segment_distance = clampf(start_distance, 0.0, segment.get_length())
	_apply_transform()


func _physics_process(delta: float) -> void:
	_update_controls(delta)
	_update_speed(delta)
	_advance(delta)


## Развилка, к которой поезд приближается (доступно переключение), или null.
func approaching_junction() -> TrackSegment:
	if _segment == null or network == null or not network.is_junction(_segment):
		return null
	if _segment.get_length() - _segment_distance <= network.junction_approach_distance:
		return _segment
	return null


func _unhandled_input(event: InputEvent) -> void:
	var junction := approaching_junction()
	if junction == null:
		return
	if event.is_action_pressed("train_switch_prev"):
		network.select_relative(junction, -1)
	elif event.is_action_pressed("train_switch_next"):
		network.select_relative(junction, 1)
	elif event.is_action_pressed("train_confirm"):
		network.confirm_selection(junction)


func _update_controls(delta: float) -> void:
	var throttle_held := Input.is_action_pressed("train_power")
	_throttle = move_toward(_throttle, 1.0 if throttle_held else 0.0, _control_rate(throttle_held, power_build_rate, power_release_rate) * delta)

	var brake_held := Input.is_action_pressed("train_brake")
	_brake = move_toward(_brake, 1.0 if brake_held else 0.0, _control_rate(brake_held, brake_build_rate, brake_release_rate) * delta)


func _control_rate(held: bool, build_rate: float, release_rate: float) -> float:
	return build_rate if held else release_rate


func _update_speed(delta: float) -> void:
	var acceleration := power * max_acceleration
	acceleration -= drag_linear * _speed + drag_quadratic * _speed * _speed
	acceleration -= _brake * max_brake_deceleration
	_speed = clampf(_speed + acceleration * delta, 0.0, max_speed_kmh / 3.6)


## Продвигает поезд на скорость * delta, при необходимости переходя на
## следующие сегменты. Скорость при переходе не меняется.
func _advance(delta: float) -> void:
	var remaining := _speed * delta
	while remaining > 0.0:
		var length := _segment.get_length()
		var to_end := length - _segment_distance
		if remaining < to_end:
			_segment_distance += remaining
			_total_distance += remaining
			break
		# Дошли ровно до конца сегмента.
		_segment_distance = length
		_total_distance += to_end
		remaining -= to_end
		var junction := _segment if network.is_junction(_segment) else null
		var next := network.get_active_next(_segment)
		if next == null:
			# Тупик: поезд останавливается у конца пути.
			_speed = 0.0
			break
		_segment = next
		_segment_distance = 0.0
		if junction != null:
			network.reset_junction(junction)
	_apply_transform()


func _apply_transform() -> void:
	global_transform = _segment.global_transform * _segment.get_frame(_segment_distance)
