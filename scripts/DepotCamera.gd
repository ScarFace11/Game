class_name DepotCamera
extends Node3D
## Камера осмотра локомотива в депо: вращение вокруг цели мышью, приближение
## колесом, ограничения угла и дистанции, плавное сглаживание. Луч физики не
## даёт камере пройти сквозь стены, пол, потолок и крупные предметы депо.

## Точка, вокруг которой вращается камера (локомотив в депо).
@export var target: Node3D

@export_group("Orbit")
## Высота точки вращения над началом цели, м.
@export var look_height := 2.0
## Начальное расстояние до цели, м.
@export var distance := 10.0
## Минимальное приближение, м (не даёт камере войти в модель локомотива).
@export var min_distance := 5.5
## Максимальное отдаление, м.
@export var max_distance := 14.0
## Шаг приближения за одно деление колеса мыши, м.
@export var zoom_step := 1.0
@export var initial_yaw_degrees := 35.0
@export var initial_pitch_degrees := 22.0
@export var min_pitch_degrees := -8.0
@export var max_pitch_degrees := 70.0
@export var mouse_sensitivity := 0.003

@export_group("Collision")
## Слой физики препятствий депо (стены, пол, потолок, предметы).
@export_flags_3d_physics var collision_mask := 1
## Зазор от камеры до препятствия, м.
@export var collision_margin := 0.4
## Наименьшее допустимое расстояние при упоре в препятствие, м.
@export var min_collision_distance := 0.5

@export_group("Smoothing")
## Скорость экспоненциального сглаживания поворота, 1/с.
@export var rotation_smoothing := 14.0
## Скорость экспоненциального сглаживания приближения, 1/с.
@export var zoom_smoothing := 10.0

var _yaw := 0.0
var _target_yaw := 0.0
var _pitch := 0.0
var _target_pitch := 0.0
var _distance := 0.0
var _target_distance := 0.0
var _collision_distance := 0.0
var _mouse_captured := true


func _ready() -> void:
	_yaw = deg_to_rad(initial_yaw_degrees)
	_target_yaw = _yaw
	_pitch = deg_to_rad(initial_pitch_degrees)
	_target_pitch = _pitch
	_distance = clampf(distance, min_distance, max_distance)
	_target_distance = _distance
	_update_rig()
	_set_mouse_captured(true)


func _process(delta: float) -> void:
	if target == null:
		return
	_yaw = lerp_angle(_yaw, _target_yaw, 1.0 - exp(-rotation_smoothing * delta))
	_pitch = lerpf(_pitch, _target_pitch, 1.0 - exp(-rotation_smoothing * delta))
	_distance = lerpf(_distance, _target_distance, 1.0 - exp(-zoom_smoothing * delta))
	_update_rig()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _mouse_captured:
		var motion := event as InputEventMouseMotion
		_yaw_target_add(-motion.relative.x * mouse_sensitivity, motion.relative.y * mouse_sensitivity)
	elif event is InputEventMouseButton and event.pressed:
		var button := event as InputEventMouseButton
		# Пока курсор виден и находится над интерфейсом, камера не реагирует
		# на колесо и клики (страховка на случай, если событие не поглощено GUI).
		if not _mouse_captured and _is_pointer_over_ui():
			return
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_distance = clampf(_target_distance - zoom_step, min_distance, max_distance)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_distance = clampf(_target_distance + zoom_step, min_distance, max_distance)
		elif not _mouse_captured and button.button_index == MOUSE_BUTTON_LEFT:
			_set_mouse_captured(true)
	elif event.is_action_pressed("ui_cancel"):
		_set_mouse_captured(false)


func _is_pointer_over_ui() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	var hovered := viewport.gui_get_hovered_control()
	return hovered != null and hovered.mouse_filter != Control.MOUSE_FILTER_IGNORE


func _yaw_target_add(yaw_delta: float, pitch_delta: float) -> void:
	_target_yaw += yaw_delta
	_target_pitch += pitch_delta
	_target_pitch = clampf(_target_pitch, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))


## Текущий угол поворота вокруг цели, градусы.
var yaw_degrees: float:
	get:
		return rad_to_deg(_yaw)


## Текущий вертикальный угол, градусы.
var pitch_degrees: float:
	get:
		return rad_to_deg(_pitch)


## Расстояние с учётом сглаживания и препятствий (фактическое), м.
var current_distance: float:
	get:
		return _collision_distance


## Желаемое расстояние с учётом зума (до препятствий), м.
var requested_distance: float:
	get:
		return _distance


## Собственный флаг нужен, потому что в headless-режиме Input.mouse_mode не меняется.
func _set_mouse_captured(captured: bool) -> void:
	_mouse_captured = captured
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func _update_rig() -> void:
	if target == null:
		return
	var pivot := target.global_position + Vector3(0.0, look_height, 0.0)
	var cos_pitch := cos(_pitch)
	var direction := Vector3(sin(_yaw) * cos_pitch, sin(_pitch), cos(_yaw) * cos_pitch)
	var allowed := _distance
	if is_inside_tree():
		var world := get_world_3d()
		if world != null:
			var space := world.direct_space_state
			if space != null:
				var query := PhysicsRayQueryParameters3D.create(pivot, pivot + direction * _distance, collision_mask)
				query.collide_with_areas = false
				query.collide_with_bodies = true
				var hit := space.intersect_ray(query)
				if not hit.is_empty():
					var hit_position: Vector3 = hit["position"]
					allowed = clampf(pivot.distance_to(hit_position) - collision_margin, min_collision_distance, _distance)
	_collision_distance = allowed
	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera != null:
		camera.global_transform = Transform3D(Basis.IDENTITY, pivot + direction * allowed).looking_at(pivot, Vector3.UP)
