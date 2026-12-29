class_name Hud
extends CanvasLayer
## Игровой HUD: скорость, мощность, тормоз, уголь, температура и предупреждения;
## монеты и ресурсы; панель развилки; панель заправки; всплывающие уведомления.
## Только читает публичные свойства TrainController/TrackNetwork/RefuelStation
## и слушает сигналы ResourceInventory/EconomyManager, ничего в них не меняя.

## Локомотив, состояние которого отображается.
@export var train: TrainController
## Инвентарь ресурсов игрока.
@export var inventory: ResourceInventory
## Экономика (монеты).
@export var economy: EconomyManager
## Ближайшая точка заправки (панель показывается только в радиусе действия).
@export var station: RefuelStation

@export_group("Notifications")
## Сколько секунд висит всплывающее уведомление.
@export var toast_duration := 3.5

@onready var _speed_label: Label = %SpeedLabel
@onready var _power_bar: ProgressBar = %PowerBar
@onready var _power_value: Label = %PowerValue
@onready var _brake_label: Label = %BrakeLabel
@onready var _fuel_bar: ProgressBar = %FuelBar
@onready var _fuel_value: Label = %FuelValue
@onready var _temp_bar: ProgressBar = %TempBar
@onready var _temp_value: Label = %TempValue
@onready var _warning_label: Label = %WarningLabel
@onready var _coins_label: Label = %CoinsLabel
@onready var _resource_list: VBoxContainer = %ResourceList
@onready var _refuel_panel: PanelContainer = %RefuelPanel
@onready var _refuel_text: Label = %RefuelText
@onready var _toast_panel: PanelContainer = %ToastPanel
@onready var _toast_label: Label = %ToastLabel
@onready var _junction_panel: PanelContainer = %JunctionPanel
@onready var _junction_title: Label = %JunctionTitle
@onready var _junction_choices: RichTextLabel = %JunctionChoices

var _braking_shown := false
var _resource_labels: Dictionary = {}
var _toast_time_left := 0.0


func _ready() -> void:
	_build_resource_rows()
	if inventory != null:
		inventory.resource_changed.connect(_on_resource_changed)
		inventory.resource_added.connect(_on_resource_added)
	if economy != null:
		economy.coins_changed.connect(_on_coins_changed)
		economy.coins_added.connect(_on_coins_added)
		_coins_label.text = "Монеты: %d" % economy.coins
	if station != null:
		station.refueled.connect(_on_refueled)
		station.refuel_failed.connect(_on_refuel_failed)
	_toast_panel.visible = false
	_refuel_panel.visible = false


func _process(delta: float) -> void:
	_update_toast(delta)
	if train == null:
		return
	_speed_label.text = "Скорость: %d км/ч" % roundi(train.speed_kmh)
	var power_percent := roundi(train.power * 100.0)
	_power_bar.value = power_percent
	_power_value.text = "%d %%" % power_percent
	_update_brake(train.brake)
	_update_engine()
	_update_refuel()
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


func _update_engine() -> void:
	var warnings := PackedStringArray()
	var fuel_color := Color(0.93, 0.95, 0.97)
	if train.fuel != null:
		var fuel_now := train.fuel.fuel()
		_fuel_bar.max_value = train.fuel.max_coal
		_fuel_bar.value = fuel_now
		_fuel_value.text = "%d / %d" % [fuel_now, train.fuel.max_coal]
		if train.fuel.is_empty():
			warnings.append("Нет угля — двигатель не тянет")
			fuel_color = Color(1.0, 0.42, 0.36)
		elif train.fuel.is_low():
			warnings.append("Мало угля")
			fuel_color = Color(1.0, 0.72, 0.3)
	_fuel_value.add_theme_color_override("font_color", fuel_color)
	var temp_color := Color(0.93, 0.95, 0.97)
	if train.engine != null:
		_temp_bar.max_value = train.engine.max_temperature
		_temp_bar.value = train.engine.temperature
		_temp_value.text = "%d °C" % roundi(train.engine.temperature)
		if train.engine.is_overheated():
			temp_color = Color(1.0, 0.42, 0.36)
			warnings.append("Перегрев! Эффективность %d %%" % roundi(train.engine.efficiency * 100.0))
		elif train.engine.temperature > lerpf(train.engine.overheat_temperature, train.engine.ambient_temperature, 0.25):
			temp_color = Color(1.0, 0.72, 0.3)
	_temp_value.add_theme_color_override("font_color", temp_color)
	_warning_label.text = "\n".join(warnings)
	_warning_label.visible = not warnings.is_empty()


func _update_refuel() -> void:
	if station == null or not station.is_train_in_range():
		_refuel_panel.visible = false
		return
	_refuel_panel.visible = true
	_refuel_text.text = station.get_prompt()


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


# --- Ресурсы, монеты, заправка: обновление по сигналам ---

func _build_resource_rows() -> void:
	for child in _resource_list.get_children():
		child.queue_free()
	_resource_labels.clear()
	if inventory == null:
		return
	for definition in inventory.get_definitions():
		if definition == null:
			continue
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 16)
		label.add_theme_color_override("font_color", definition.color.lerp(Color(0.93, 0.95, 0.97), 0.35))
		_resource_list.add_child(label)
		_resource_labels[definition.id] = label
		_update_resource_label(definition.id, inventory.get_amount(definition.id))


func _update_resource_label(resource_id: StringName, amount: int) -> void:
	if inventory == null or not _resource_labels.has(resource_id):
		return
	var definition := inventory.get_definition(resource_id)
	var display_name := definition.display_name if definition != null else String(resource_id)
	(_resource_labels[resource_id] as Label).text = "%s: %d" % [display_name, amount]


func _resource_name(resource_id: StringName) -> String:
	if inventory != null:
		var definition := inventory.get_definition(resource_id)
		if definition != null:
			return definition.display_name
	return String(resource_id)


func _on_resource_changed(resource_id: StringName, amount: int) -> void:
	_update_resource_label(resource_id, amount)


func _on_resource_added(resource_id: StringName, amount: int, source: StringName) -> void:
	if source == &"pickup":
		show_toast("Собрано: %s ×%d" % [_resource_name(resource_id), amount])


func _on_coins_changed(coins: int) -> void:
	_coins_label.text = "Монеты: %d" % coins


func _on_coins_added(amount: int, source: StringName, detail: String) -> void:
	if source != &"distance":
		show_toast("+%d монет — %s" % [amount, detail])


func _on_refueled(amount: int, cost: int) -> void:
	show_toast("Заправлено: +%d угля за %d монет" % [amount, cost])


func _on_refuel_failed(message: String) -> void:
	show_toast(message)


## Показывает всплывающее уведомление (последнее заменяет предыдущее).
func show_toast(text: String) -> void:
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_time_left = toast_duration


func _update_toast(delta: float) -> void:
	if _toast_time_left <= 0.0:
		return
	_toast_time_left -= delta
	if _toast_time_left <= 0.0:
		_toast_panel.visible = false
