class_name TrainController
extends Node3D
## Движение локомотива вдоль Curve3D.
## Скорость меняется только через ускорение, торможение и сопротивление —
## мгновенного изменения скорости нет, вся логика идёт в _physics_process().

@export_group("Track")
## Путь, по которому движется локомотив (Path3D с Curve3D).
@export var track_path: NodePath
## Начальная позиция вдоль пути, м.
@export var start_distance := 8.0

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
var _power := 0.0
var _brake := 0.0
var _distance := 0.0
var _curve: Curve3D
var _path_offset := Transform3D.IDENTITY
var _path_length := 0.0


## Текущая скорость, м/с.
var speed_mps: float:
	get:
		return _speed

## Текущая скорость, км/ч.
var speed_kmh: float:
	get:
		return _speed * 3.6

## Текущая мощность двигателя, 0..1.
var power: float:
	get:
		return _power

## Текущее торможение, 0..1.
var brake: float:
	get:
		return _brake

## Пройденное расстояние вдоль пути, м.
var distance: float:
	get:
		return _distance


func _ready() -> void:
	var path := get_node_or_null(track_path) as Path3D
	if path == null or path.curve == null or path.curve.get_baked_length() <= 0.0:
		push_error("TrainController: не найден Path3D с непустой Curve3D по пути '%s'." % track_path)
		set_physics_process(false)
		return
	_curve = path.curve
	_path_offset = path.global_transform
	_path_length = _curve.get_baked_length()
	_distance = clampf(start_distance, 0.0, _path_length)
	_apply_transform()


func _physics_process(delta: float) -> void:
	_update_controls(delta)
	_update_speed(delta)
	_move_along_track(delta)


func _update_controls(delta: float) -> void:
	var throttle_held := Input.is_action_pressed("train_power")
	_power = move_toward(_power, 1.0 if throttle_held else 0.0, _control_rate(throttle_held, power_build_rate, power_release_rate) * delta)

	var brake_held := Input.is_action_pressed("train_brake")
	_brake = move_toward(_brake, 1.0 if brake_held else 0.0, _control_rate(brake_held, brake_build_rate, brake_release_rate) * delta)


func _control_rate(held: bool, build_rate: float, release_rate: float) -> float:
	return build_rate if held else release_rate


func _update_speed(delta: float) -> void:
	var acceleration := _power * max_acceleration
	acceleration -= drag_linear * _speed + drag_quadratic * _speed * _speed
	acceleration -= _brake * max_brake_deceleration
	_speed = clampf(_speed + acceleration * delta, 0.0, max_speed_kmh / 3.6)


func _move_along_track(delta: float) -> void:
	_distance += _speed * delta
	if _distance >= _path_length:
		# Конец участка: поезд останавливается у тупика и не сходит с рельсов.
		_distance = _path_length
		_speed = 0.0
	_apply_transform()


func _apply_transform() -> void:
	global_transform = _path_offset * _curve.sample_baked_with_rotation(_distance, true)
