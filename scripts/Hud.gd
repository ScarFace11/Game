class_name Hud
extends CanvasLayer
## Игровой HUD: скорость, мощность двигателя, состояние тормоза и панель
## приближающейся развилки. Только читает публичные свойства TrainController
## и TrackNetwork и ничего в них не меняет.

## Локомотив, состояние которого отображается.
@export var train: TrainController

@onready var _speed_label: Label = %SpeedLabel
@onready var _power_bar: ProgressBar = %PowerBar
@onready var _power_value: Label = %PowerValue
@onready var _brake_label: Label = %BrakeLabel
@onready var _junction_panel: PanelContainer = %JunctionPanel
@onready var _junction_title: Label = %JunctionTitle
@onready var _junction_choices: RichTextLabel = %JunctionChoices

var _braking_shown := false


func _process(_delta: float) -> void:
	if train == null:
		return
	_speed_label.text = "Скорость: %d км/ч" % roundi(train.speed_kmh)
	var power_percent := roundi(train.power * 100.0)
	_power_bar.value = power_percent
	_power_value.text = "%d %%" % power_percent
	_update_brake(train.brake)
	_update_junction()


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


## Панель развилки видна, только пока поезд в зоне переключения.
func _update_junction() -> void:
	if train.network == null:
		_junction_panel.visible = false
		return
	var junction := train.approaching_junction()
	if junction == null:
		_junction_panel.visible = false
		return
	_junction_panel.visible = true
	var network := train.network
	var remaining := maxf(junction.get_length() - train.segment_distance, 0.0)
	_junction_title.text = "Развилка — до стрелки %d м" % roundi(remaining)
	var choices := network.get_outgoing(junction)
	var selected := network.get_selected_index(junction)
	var confirmed := network.get_confirmed_index(junction)
	var lines := PackedStringArray()
	for i in choices.size():
		# Экранируем квадратные скобки, чтобы имя не ломало BBCode.
		var choice_name := choices[i].get_display_name().replace("[", "[lb]")
		var suffix := " (подтверждено)" if i == confirmed else ""
		if i == selected:
			lines.append("[color=#ffd166]> %s%s[/color]" % [choice_name, suffix])
		elif i == confirmed:
			lines.append("[color=#9fb3c8]  %s%s[/color]" % [choice_name, suffix])
		else:
			lines.append("[color=#d7dee6]  %s[/color]" % choice_name)
	lines.append("[color=#93a4b8]A / D — переключить, E — подтвердить[/color]")
	_junction_choices.text = "\n".join(lines)
