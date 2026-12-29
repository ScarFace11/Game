class_name Hud
extends CanvasLayer
## Игровой HUD: скорость, мощность двигателя и состояние тормоза.
## Только отображает публичные свойства TrainController и ничего не меняет.

## Локомотив, состояние которого отображается.
@export var train: TrainController

@onready var _speed_label: Label = %SpeedLabel
@onready var _power_bar: ProgressBar = %PowerBar
@onready var _power_value: Label = %PowerValue
@onready var _brake_label: Label = %BrakeLabel

var _braking_shown := false


func _process(_delta: float) -> void:
	if train == null:
		return
	_speed_label.text = "Скорость: %d км/ч" % roundi(train.speed_kmh)
	var power_percent := roundi(train.power * 100.0)
	_power_bar.value = power_percent
	_power_value.text = "%d %%" % power_percent
	_update_brake(train.brake)


func _update_brake(brake: float) -> void:
	var braking := brake > 0.05
	if braking:
		_brake_label.text = "Тормоз: %d %%" % roundi(brake * 100.0)
	if braking != _braking_shown:
		_braking_shown = braking
		var color := Color(1.0, 0.55, 0.4) if braking else Color(0.8, 0.84, 0.88)
		_brake_label.add_theme_color_override("font_color", color)
	if not braking:
		_brake_label.text = "Тормоз: выключен"
