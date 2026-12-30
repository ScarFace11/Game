class_name TrainCamera
extends Node3D
## Орбитальная камера от третьего лица: следует за целью, вращается мышью
## и приближается колесом. Сглаживание экспоненциальное, не зависит от FPS.

## Объект, за которым следует камера (локомотив).
@export var target: Node3D

@export_group("Orbit")
## Высота точки, вокруг которой вращается камера, относительно низа локомотива, м.
@export var look_height := 2.4
## Начальное расстояние до цели, м.
@export var distance := 15.0
## Минимальное приближение, м.
@export var min_distance := 6.0
## Максимальное отдаление, м.
@export var max_distance := 32.0
## Шаг приближения за одно деление колеса мыши, м.
@export var zoom_step := 2.0
@export var initial_pitch_degrees := 24.0
@export var min_pitch_degrees := -5.0
@export var max_pitch_degrees := 65.0
@export var mouse_sensitivity := 0.003

@export_group("Smoothing")
## Скорость экспоненциального сглаживания слежения, 1/с.
@export var follow_smoothing := 8.0
## Скорость экспоненциального сглаживания приближения, 1/с.
@export var zoom_smoothing := 10.0

var _yaw := 0.0
var _pitch := 0.0
var _distance := 0.0
var _target_distance := 0.0
var _pivot := Vector3.ZERO
var _mouse_captured := true


func _ready() -> void:
	_pitch = deg_to_rad(initial_pitch_degrees)
	_distance = clampf(distance, min_distance, max_distance)
	_target_distance = _distance
	if target != null:
		_pivot = _target_point()
	_update_rig()
	_set_mouse_captured(true)


func _process(delta: float) -> void:
	if target == null:
		return
	# 1 - exp(-k * dt) — доля пути к цели за кадр, одинаковая при любом FPS.
	_pivot = _pivot.lerp(_target_point(), 1.0 - exp(-follow_smoothing * delta))
	_distance = lerpf(_distance, _target_distance, 1.0 - exp(-zoom_smoothing * delta))
	_update_rig()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _mouse_captured:
		var motion := event as InputEventMouseMotion
		_yaw -= motion.relative.x * mouse_sensitivity
		# Инвертированная вертикаль: движение мыши вниз поднимает камеру, вверх — опускает.
		_pitch += motion.relative.y * mouse_sensitivity
		_pitch = clampf(_pitch, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))
	elif event is InputEventMouseButton and event.pressed:
		var button := event as InputEventMouseButton
		if not _mouse_captured:
			_set_mouse_captured(true)
		elif button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_distance = clampf(_target_distance - zoom_step, min_distance, max_distance)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_distance = clampf(_target_distance + zoom_step, min_distance, max_distance)
	elif event.is_action_pressed("ui_cancel"):
		# Освобождаем курсор, чтобы можно было закрыть окно; клик возвращает камеру.
		_set_mouse_captured(false)


## Возвращает захват мыши после выхода из депо или другого освобождения курсора.
func capture_mouse() -> void:
	_set_mouse_captured(true)


## Собственный флаг нужен, потому что в headless-режиме Input.mouse_mode не меняется.
func _set_mouse_captured(captured: bool) -> void:
	_mouse_captured = captured
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


## Текущее расстояние от камеры до точки вращения, м.
var current_distance: float:
	get:
		return _distance


func _target_point() -> Vector3:
	return target.global_position + Vector3(0.0, look_height, 0.0)


func _update_rig() -> void:
	var cos_pitch := cos(_pitch)
	var offset := Vector3(sin(_yaw) * cos_pitch, sin(_pitch), cos(_yaw) * cos_pitch) * _distance
	# Пределы pitch не дают направлению взгляда совпасть с вектором UP.
	global_transform = Transform3D(Basis.IDENTITY, _pivot + offset).looking_at(_pivot, Vector3.UP)
