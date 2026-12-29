class_name TrainVisuals
extends Node3D
## Визуальная часть локомотива: вращает колёса пропорционально скорости поезда.

## Радиус колёс, м. Должен совпадать с радиусом колёс в модели.
@export var wheel_radius := 0.55

var _train: TrainController
var _wheels: Array[Node3D] = []


func _ready() -> void:
	_train = get_parent() as TrainController
	for child in $Wheels.get_children():
		if child is Node3D:
			_wheels.append(child)


func _process(delta: float) -> void:
	if _train == null or wheel_radius <= 0.0:
		return
	# Отрицательный угол вокруг X катит колесо вперёд (в сторону -Z).
	var angle := -_train.speed_mps * delta / wheel_radius
	for wheel in _wheels:
		wheel.rotate_x(angle)
