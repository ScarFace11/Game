class_name Hud
extends CanvasLayer
## Игровой HUD: скорость, мощность, тормоз, уголь, температура и предупреждения;
## монеты и ресурсы; панель развилки; панель заправки; панель испытаний и
## событий; всплывающие уведомления. Только читает публичные свойства и
## слушает сигналы, ничего в них не меняя.

## Локомотив, состояние которого отображается.
@export var train: TrainController
## Инвентарь ресурсов игрока.
@export var inventory: ResourceInventory
## Экономика (монеты).
@export var economy: EconomyManager
## Ближайшая точка заправки (панель показывается только в радиусе действия).
@export var station: RefuelStation
## Испытания (панель активных испытаний и уведомления).
@export var challenges: ChallengeManager
## Случайные события (строка активного события и уведомления).
@export var events: EventManager
## Единая выдача наград (уведомления о наградах).
@export var rewards: RewardSystem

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
@onready var _challenges_panel: PanelContainer = %ChallengesPanel
@onready var _challenges_list: VBoxContainer = %ChallengesList
@onready var _event_label: Label = %EventLabel

var _braking_shown := false
var _resource_labels: Dictionary = {}
var _challenge_rows: Array[Dictionary] = []
var _toast_time_left := 0.0
var _bar_bg := StyleBoxFlat.new()
var _bar_fill := StyleBoxFlat.new()


func _ready() -> void:
	_bar_bg.bg_color = Color(0.2, 0.22, 0.26, 0.9)
	_bar_bg.set_corner_radius_all(3)
	_bar_fill.bg_color = Color(0.95, 0.72, 0.25, 1.0)
	_bar_fill.set_corner_radius_all(3)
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
	if rewards != null:
		rewards.reward_granted.connect(_on_reward_granted)
	if challenges != null:
		challenges.challenge_started.connect(_on_challenge_started)
		challenges.challenge_progressed.connect(_on_challenge_progressed)
		challenges.challenge_completed.connect(_on_challenge_completed)
		challenges.challenge_failed.connect(_on_challenge_failed)
		challenges.challenge_finished.connect(_on_challenge_finished)
	if events != null:
		events.event_started.connect(_on_event_started)
		events.event_finished.connect(_on_event_finished)
	_toast_panel.visible = false
	_refuel_panel.visible = false
	_event_label.visible = false
	_challenges_panel.visible = false
	_rebuild_challenge_rows()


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
	_update_challenges()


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
	if source == &"distance" or source == &"challenge" or source == &"event":
		return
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


# --- Испытания и события ---

func _rebuild_challenge_rows() -> void:
	for child in _challenges_list.get_children():
		child.queue_free()
	_challenge_rows.clear()
	if challenges == null:
		return
	for active in challenges.get_active():
		var definition := active.definition
		if definition == null:
			continue
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 1)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_challenges_list.add_child(row)
		var title := Label.new()
		title.add_theme_font_size_override("font_size", 15)
		title.add_theme_color_override("font_color", Color(0.93, 0.95, 0.97))
		row.add_child(title)
		var description := Label.new()
		description.text = definition.description
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.add_theme_font_size_override("font_size", 11)
		description.add_theme_color_override("font_color", Color(0.62, 0.68, 0.75))
		row.add_child(description)
		var goal := Label.new()
		goal.text = "Цель: %s" % definition.goal_text(challenges.network, challenges.inventory)
		goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		goal.add_theme_font_size_override("font_size", 11)
		goal.add_theme_color_override("font_color", Color(0.82, 0.86, 0.9))
		row.add_child(goal)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0.0, 6.0)
		bar.show_percentage = false
		bar.add_theme_stylebox_override("background", _bar_bg)
		bar.add_theme_stylebox_override("fill", _bar_fill)
		row.add_child(bar)
		var detail := Label.new()
		detail.add_theme_font_size_override("font_size", 11)
		detail.add_theme_color_override("font_color", Color(0.76, 0.82, 0.88))
		row.add_child(detail)
		_challenge_rows.append({"progress": active, "title": title, "bar": bar, "detail": detail})


func _update_challenges() -> void:
	var has_event := events != null and events.is_active()
	_event_label.visible = has_event
	if has_event:
		var definition := events.get_active_definition()
		_event_label.text = "Событие: %s — %s" % [definition.title, events.get_active_detail()]
	for row in _challenge_rows:
		var active := row["progress"] as ChallengeProgress
		if active == null or active.definition == null:
			continue
		var state_text := "активно"
		if active.violations > 0:
			state_text = "нарушений: %d" % active.violations
		(row["title"] as Label).text = "%s — %s" % [active.definition.title, state_text]
		(row["bar"] as ProgressBar).value = active.progress * 100.0
		var parts := PackedStringArray()
		parts.append("%d %%" % roundi(active.progress * 100.0))
		if not active.detail.is_empty():
			parts.append(active.detail)
		var left := active.time_left()
		if left >= 0.0:
			parts.append("осталось %d с" % ceili(left))
		(row["detail"] as Label).text = " · ".join(parts)
	_challenges_panel.visible = not _challenge_rows.is_empty() or has_event


func _on_challenge_started(progress: ChallengeProgress) -> void:
	_rebuild_challenge_rows()
	show_toast("Испытание начато: %s" % progress.definition.title)


func _on_challenge_progressed(progress: ChallengeProgress) -> void:
	show_toast("Испытание «%s»: %d %%" % [progress.definition.title, roundi(progress.progress * 100.0)])


func _on_challenge_completed(progress: ChallengeProgress, result: Dictionary) -> void:
	var summary := String(result.get("summary", ""))
	var text := "Испытание выполнено: %s" % progress.definition.title
	if not summary.is_empty():
		text += " · Награда: " + summary
	show_toast(text)


func _on_challenge_failed(progress: ChallengeProgress, reason: String) -> void:
	show_toast("Испытание провалено: %s — %s" % [progress.definition.title, reason])


func _on_challenge_finished(_progress: ChallengeProgress) -> void:
	_rebuild_challenge_rows()


func _on_event_started(definition: EventDefinition, detail: String) -> void:
	show_toast("Событие: %s — %s" % [definition.title, detail])


func _on_event_finished(definition: EventDefinition, success: bool, message: String) -> void:
	var prefix := "Событие выполнено" if success else "Событие завершено"
	show_toast("%s: %s — %s" % [prefix, definition.title, message])


func _on_reward_granted(_key: StringName, _source: StringName, detail: String, summary: String) -> void:
	show_toast("Награда: %s — %s" % [summary, detail])
