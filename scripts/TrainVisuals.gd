class_name TrainVisuals
extends Node3D
## Визуальная часть локомотива: вращает колёса пропорционально скорости поезда.

## Радиус колёс, м. Должен совпадать с радиусом колёс в модели.
@export var wheel_radius := 0.55

var _train: TrainController
var _wheels: Array[Node3D] = []


func _ready() -> void:
	_train = get_parent() as TrainController
	if _train == null:
		# Модель используется как витрина в депо: вращать колёса не от чего.
		set_physics_process(false)
	for child in $Wheels.get_children():
		if child is Node3D:
			_wheels.append(child)


func _physics_process(_delta: float) -> void:
	if _train == null or wheel_radius <= 0.0:
		return
	# Отрицательный угол вокруг X катит колесо вперёд (в сторону -Z).
	# Угол колеса задаётся пройденным путём, а не шагом кадра: не зависит от FPS.
	var angle := -_train.distance / wheel_radius
	for wheel in _wheels:
		wheel.rotation.x = angle
