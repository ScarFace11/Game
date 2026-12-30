class_name DepotUI
extends Control
## Интерфейс депо: сводка локомотива и сессии, текущие характеристики,
## категории улучшений, карточки с ценами и эффектами, кнопки покупки и
## уведомления. Только отображает данные UpgradeManager/LocomotiveStats и
## передаёт выбор игрока менеджеру; покупку и расчёт выполняют игровые системы.

## Цвета интерфейса (в тон HUD и панелям депо).
const COLOR_TEXT := Color(0.93, 0.95, 0.97)
const COLOR_MUTED := Color(0.62, 0.68, 0.75)
const COLOR_GOLD := Color(0.95, 0.76, 0.35)
const COLOR_ACCENT := Color(0.95, 0.62, 0.18)
const COLOR_DARK := Color(0.06, 0.07, 0.09)
const COLOR_OK := Color(0.78, 0.92, 0.72)
const COLOR_ERROR := Color(1.0, 0.62, 0.55)
## Порядок вкладок категорий.
const CATEGORY_ORDER: Array[UpgradeDefinition.Category] = [
	UpgradeDefinition.Category.ENGINE,
	UpgradeDefinition.Category.FUEL,
	UpgradeDefinition.Category.BRAKES,
	UpgradeDefinition.Category.RUNNING_GEAR,
]
## Строки панели текущих характеристик: ключ LocomotiveStats, подпись, формат.
const STAT_ROWS: Array[Dictionary] = [
	{"stat": &"engine_power", "label": "Мощность двигателя", "format": "%.2f м/с²"},
	{"stat": &"effective_max_speed_kmh", "label": "Макс. скорость", "format": "%.0f км/ч"},
	{"stat": &"max_coal", "label": "Объём бака", "format": "%.0f"},
	{"stat": &"coal_consumption", "label": "Расход топлива", "format": "%.3f ед./с"},
	{"stat": &"heating_rate", "label": "Нагрев котла", "format": "%.2f °C/с"},
	{"stat": &"boiler_efficiency", "label": "Эффективность котла", "format": "×%.2f"},
	{"stat": &"overheat_temperature", "label": "Порог перегрева", "format": "%.0f °C"},
	{"stat": &"brake_deceleration", "label": "Торможение", "format": "%.2f м/с²"},
	{"stat": &"wheel_efficiency", "label": "Ходовая часть", "format": "×%.2f"},
]
## Как показывать эффект улучшения в карточке: ключ эффекта → характеристика,
## подпись и формат (для составных эффектов показывается итоговая величина).
const CARD_STATS: Dictionary = {
	&"engine_power": {"stat": &"engine_power", "label": "Мощность двигателя", "format": "%.2f м/с²"},
	&"heating_rate": {"stat": &"heating_rate", "label": "Нагрев котла", "format": "%.2f °C/с"},
	&"boiler_efficiency": {"stat": &"boiler_efficiency", "label": "Эффективность котла", "format": "×%.2f"},
	&"overheat_resistance": {"stat": &"overheat_temperature", "label": "Порог перегрева", "format": "%.0f °C"},
	&"max_coal": {"stat": &"max_coal", "label": "Объём бака", "format": "%.0f"},
	&"fuel_efficiency": {"stat": &"coal_consumption", "label": "Расход топлива", "format": "%.3f ед./с"},
	&"braking_efficiency": {"stat": &"brake_deceleration", "label": "Торможение", "format": "%.2f м/с²"},
	&"wheel_efficiency": {"stat": &"wheel_efficiency", "label": "Ходовая часть", "format": "×%.2f"},
	&"max_speed_kmh": {"stat": &"max_speed_kmh", "label": "Макс. скорость", "format": "%.0f км/ч"},
	&"allowed_max_speed_kmh": {"stat": &"allowed_max_speed_kmh", "label": "Допустимая скорость", "format": "%.0f км/ч"},
}

## Сколько секунд висит всплывающее уведомление.
@export var toast_duration := 3.5

@onready var _locomotive_name: Label = %LocomotiveName
@onready var _coins_label: Label = %CoinsLabel
@onready var _resources_label: Label = %ResourcesLabel
@onready var _stats_grid: GridContainer = %StatsGrid
@onready var _card_list: VBoxContainer = %CardList
@onready var _toast_panel: PanelContainer = %ToastPanel
@onready var _toast_label: Label = %ToastLabel
@onready var _tab_engine: Button = %TabEngine
@onready var _tab_fuel: Button = %TabFuel
@onready var _tab_brakes: Button = %TabBrakes
@onready var _tab_running_gear: Button = %TabRunningGear

var _economy: EconomyManager
var _inventory: ResourceInventory
var _upgrades: UpgradeManager
var _stats: LocomotiveStats
var _selected_category: UpgradeDefinition.Category = UpgradeDefinition.Category.ENGINE
var _stat_value_labels: Dictionary = {}
var _cards: Dictionary = {}
var _toast_time_left := 0.0

var _style_card: StyleBoxFlat
var _style_tab_normal: StyleBoxFlat
var _style_tab_hover: StyleBoxFlat
var _style_tab_pressed: StyleBoxFlat
var _style_tab_hover_pressed: StyleBoxFlat
var _style_tab_disabled: StyleBoxFlat
var _style_buy_normal: StyleBoxFlat
var _style_buy_hover: StyleBoxFlat
var _style_buy_pressed: StyleBoxFlat
var _style_buy_disabled: StyleBoxFlat


func _ready() -> void:
	_build_styles()
	_style_tabs()
	_build_stats_grid()
	_toast_panel.visible = false
	_tab_engine.pressed.connect(_select_category.bind(UpgradeDefinition.Category.ENGINE))
	_tab_fuel.pressed.connect(_select_category.bind(UpgradeDefinition.Category.FUEL))
	_tab_brakes.pressed.connect(_select_category.bind(UpgradeDefinition.Category.BRAKES))
	_tab_running_gear.pressed.connect(_select_category.bind(UpgradeDefinition.Category.RUNNING_GEAR))
	_set_tabs_enabled(false)
	_rebuild_cards()
	_refresh()


func _process(delta: float) -> void:
	if _toast_time_left <= 0.0:
		return
	_toast_time_left -= delta
	if _toast_time_left <= 0.0:
		_toast_panel.visible = false


func _exit_tree() -> void:
	_unbind()


## Подключает состояние сессии и подписки на изменения; можно вызывать повторно.
func bind_session(economy: EconomyManager, inventory: ResourceInventory, upgrades: UpgradeManager = null) -> void:
	_unbind()
	_economy = economy
	_inventory = inventory
	_upgrades = upgrades
	_stats = upgrades.stats if upgrades != null else null
	if _economy != null and not _economy.coins_changed.is_connected(_on_coins_changed):
		_economy.coins_changed.connect(_on_coins_changed)
	if _inventory != null and not _inventory.resource_changed.is_connected(_on_resource_changed):
		_inventory.resource_changed.connect(_on_resource_changed)
	if _upgrades != null:
		if not _upgrades.changed.is_connected(_on_upgrades_changed):
			_upgrades.changed.connect(_on_upgrades_changed)
		if not _upgrades.upgrade_purchased.is_connected(_on_upgrade_purchased):
			_upgrades.upgrade_purchased.connect(_on_upgrade_purchased)
		if not _upgrades.purchase_failed.is_connected(_on_purchase_failed):
			_upgrades.purchase_failed.connect(_on_purchase_failed)
	if is_node_ready():
		_selected_category = UpgradeDefinition.Category.ENGINE
		_set_tabs_enabled(_upgrades != null)
		_sync_tabs()
		_rebuild_cards()
		_refresh()


func _unbind() -> void:
	if _economy != null and is_instance_valid(_economy) and _economy.coins_changed.is_connected(_on_coins_changed):
		_economy.coins_changed.disconnect(_on_coins_changed)
	if _inventory != null and is_instance_valid(_inventory) and _inventory.resource_changed.is_connected(_on_resource_changed):
		_inventory.resource_changed.disconnect(_on_resource_changed)
	if _upgrades != null and is_instance_valid(_upgrades):
		if _upgrades.changed.is_connected(_on_upgrades_changed):
			_upgrades.changed.disconnect(_on_upgrades_changed)
		if _upgrades.upgrade_purchased.is_connected(_on_upgrade_purchased):
			_upgrades.upgrade_purchased.disconnect(_on_upgrade_purchased)
		if _upgrades.purchase_failed.is_connected(_on_purchase_failed):
			_upgrades.purchase_failed.disconnect(_on_purchase_failed)
	_economy = null
	_inventory = null
	_upgrades = null
	_stats = null


# --- Публичные методы для сцены и проверок ---

## Переключает категорию улучшений и перестраивает карточки.
func select_category(category: UpgradeDefinition.Category) -> void:
	_select_category(category)


func get_selected_category() -> UpgradeDefinition.Category:
	return _selected_category


## Карточка улучшения текущей категории (null, если её нет на экране).
func get_card(id: StringName) -> Control:
	var entry: Dictionary = _cards.get(id, {})
	return entry.get("card") as Control


func get_card_button(id: StringName) -> Button:
	var entry: Dictionary = _cards.get(id, {})
	return entry.get("button") as Button


# --- Построение интерфейса ---

func _build_styles() -> void:
	_style_card = _make_style(Color(0.075, 0.09, 0.115, 0.85), Color(1, 1, 1, 0.1), 12.0, 12.0, 10)
	_style_tab_normal = _make_style(Color(0.08, 0.1, 0.13, 0.85), Color(1, 1, 1, 0.12), 6.0, 8.0, 8)
	_style_tab_hover = _make_style(Color(0.16, 0.18, 0.22, 0.95), Color(1, 1, 1, 0.2), 6.0, 8.0, 8)
	_style_tab_pressed = _make_style(Color(0.95, 0.72, 0.25, 0.95), Color(1, 1, 1, 0.2), 6.0, 8.0, 8)
	_style_tab_hover_pressed = _make_style(Color(0.98, 0.78, 0.32, 0.98), Color(1, 1, 1, 0.2), 6.0, 8.0, 8)
	_style_tab_disabled = _make_style(Color(0.07, 0.08, 0.1, 0.6), Color(1, 1, 1, 0.06), 6.0, 8.0, 8)
	_style_buy_normal = _make_style(Color(0.12, 0.14, 0.17, 0.95), Color(0.95, 0.72, 0.25, 0.45), 12.0, 8.0, 8)
	_style_buy_hover = _make_style(Color(0.95, 0.62, 0.18, 0.95), Color(1, 1, 1, 0.2), 12.0, 8.0, 8)
	_style_buy_pressed = _make_style(Color(0.84, 0.52, 0.14, 1.0), Color(1, 1, 1, 0.2), 12.0, 8.0, 8)
	_style_buy_disabled = _make_style(Color(0.08, 0.09, 0.11, 0.7), Color(1, 1, 1, 0.06), 12.0, 8.0, 8)


func _make_style(bg: Color, border: Color, margin_h: float, margin_v: float, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_h
	style.content_margin_right = margin_h
	style.content_margin_top = margin_v
	style.content_margin_bottom = margin_v
	return style


func _style_tabs() -> void:
	for button in _tab_buttons():
		button.toggle_mode = true
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_stylebox_override("normal", _style_tab_normal)
		button.add_theme_stylebox_override("hover", _style_tab_hover)
		button.add_theme_stylebox_override("pressed", _style_tab_pressed)
		button.add_theme_stylebox_override("hover_pressed", _style_tab_hover_pressed)
		button.add_theme_stylebox_override("disabled", _style_tab_disabled)
		button.add_theme_color_override("font_color", COLOR_TEXT)
		button.add_theme_color_override("font_hover_color", COLOR_TEXT)
		button.add_theme_color_override("font_pressed_color", COLOR_DARK)
		button.add_theme_color_override("font_hover_pressed_color", COLOR_DARK)
		button.add_theme_color_override("font_disabled_color", Color(0.5, 0.53, 0.58))
		button.add_theme_font_size_override("font_size", 12)


func _tab_buttons() -> Array[Button]:
	return [_tab_engine, _tab_fuel, _tab_brakes, _tab_running_gear]


func _tab_button(category: UpgradeDefinition.Category) -> Button:
	match category:
		UpgradeDefinition.Category.ENGINE:
			return _tab_engine
		UpgradeDefinition.Category.FUEL:
			return _tab_fuel
		UpgradeDefinition.Category.BRAKES:
			return _tab_brakes
		UpgradeDefinition.Category.RUNNING_GEAR:
			return _tab_running_gear
	return _tab_engine


func _set_tabs_enabled(enabled: bool) -> void:
	for button in _tab_buttons():
		button.disabled = not enabled


func _build_stats_grid() -> void:
	for row in STAT_ROWS:
		var name_label := Label.new()
		name_label.text = String(row["label"])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_label.add_theme_font_size_override("font_size", 13)
		name_label.add_theme_color_override("font_color", COLOR_MUTED)
		_stats_grid.add_child(name_label)
		var value_label := Label.new()
		value_label.text = "—"
		value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.add_theme_font_size_override("font_size", 13)
		value_label.add_theme_color_override("font_color", COLOR_TEXT)
		_stats_grid.add_child(value_label)
		_stat_value_labels[row["stat"]] = value_label


func _select_category(category: UpgradeDefinition.Category) -> void:
	_selected_category = category
	_sync_tabs()
	_rebuild_cards()
	_refresh_cards()


func _sync_tabs() -> void:
	if _upgrades == null:
		return
	for category in CATEGORY_ORDER:
		var button := _tab_button(category)
		if category == _selected_category:
			button.button_pressed = true
		elif button.button_pressed:
			button.button_pressed = false


func _rebuild_cards() -> void:
	for child in _card_list.get_children():
		_card_list.remove_child(child)
		child.queue_free()
	_cards.clear()
	if _upgrades == null:
		_card_list.add_child(_make_info_label("Нет подключённой сессии депо."))
		return
	var count := 0
	for definition in _upgrades.get_definitions():
		if definition == null or definition.category != _selected_category:
			continue
		_create_card(definition)
		count += 1
	if count == 0:
		_card_list.add_child(_make_info_label("В этой категории пока нет улучшений."))


func _make_info_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", COLOR_MUTED)
	return label


func _create_card(definition: UpgradeDefinition) -> void:
	var id := definition.id
	var card := PanelContainer.new()
	card.name = "Card_" + String(id)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# PASS: колесо мыши над карточкой прокручивает список, но панель ловит события.
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_theme_stylebox_override("panel", _style_card)
	_card_list.add_child(card)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 8)
	box.add_child(header)
	var title_row := HBoxContainer.new()
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_theme_constant_override("separation", 8)
	header.add_child(title_row)
	var title := Label.new()
	title.name = "Title"
	title.text = definition.title
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	title_row.add_child(title)
	var level_label := Label.new()
	level_label.name = "Level"
	level_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	level_label.add_theme_font_size_override("font_size", 13)
	level_label.add_theme_color_override("font_color", COLOR_GOLD)
	title_row.add_child(level_label)

	var description := Label.new()
	description.name = "Description"
	description.text = definition.description
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	description.add_theme_font_size_override("font_size", 12)
	description.add_theme_color_override("font_color", COLOR_MUTED)
	box.add_child(description)

	var stats_label := Label.new()
	stats_label.name = "Stats"
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_label.add_theme_font_size_override("font_size", 13)
	stats_label.add_theme_color_override("font_color", Color(0.85, 0.89, 0.93))
	box.add_child(stats_label)

	var cost_label := Label.new()
	cost_label.name = "Cost"
	cost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_label.add_theme_font_size_override("font_size", 13)
	cost_label.add_theme_color_override("font_color", Color(0.92, 0.86, 0.7))
	box.add_child(cost_label)

	var status_label := Label.new()
	status_label.name = "Status"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.add_theme_color_override("font_color", COLOR_MUTED)
	box.add_child(status_label)

	var button := Button.new()
	button.name = "Buy"
	button.text = "Купить"
	button.custom_minimum_size = Vector2(0.0, 36.0)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _style_buy_normal)
	button.add_theme_stylebox_override("hover", _style_buy_hover)
	button.add_theme_stylebox_override("pressed", _style_buy_pressed)
	button.add_theme_stylebox_override("disabled", _style_buy_disabled)
	button.add_theme_color_override("font_color", COLOR_GOLD)
	button.add_theme_color_override("font_hover_color", COLOR_DARK)
	button.add_theme_color_override("font_pressed_color", COLOR_DARK)
	button.add_theme_color_override("font_disabled_color", Color(0.55, 0.58, 0.63))
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(_on_buy_pressed.bind(id))
	box.add_child(button)

	_cards[id] = {
		"card": card,
		"level": level_label,
		"stats": stats_label,
		"cost": cost_label,
		"status": status_label,
		"button": button,
		"definition": definition,
	}


# --- Обновление данных ---

func _refresh() -> void:
	if not is_node_ready():
		return
	_refresh_summary()
	_refresh_stats()
	_refresh_cards()


func _refresh_summary() -> void:
	if _stats != null and _stats.config != null and not _stats.config.display_name.is_empty():
		_locomotive_name.text = _stats.config.display_name
	else:
		_locomotive_name.text = "Локомотив"
	_coins_label.text = "Монеты: %d" % _economy.coins if _economy != null else "Монеты: —"
	if _inventory == null:
		_resources_label.text = "Ресурсы: —"
		return
	var parts := PackedStringArray()
	for definition in _inventory.get_definitions():
		if definition != null:
			parts.append("%s: %d" % [definition.display_name, _inventory.get_amount(definition.id)])
	_resources_label.text = "Ресурсы: " + " · ".join(parts)


func _refresh_stats() -> void:
	for row in STAT_ROWS:
		var label := _stat_value_labels.get(row["stat"]) as Label
		if label == null:
			continue
		if _stats == null:
			label.text = "—"
		else:
			label.text = String(row["format"]) % _stats.get_value(row["stat"])


func _refresh_cards() -> void:
	if _upgrades == null or _stats == null:
		return
	var current := _stats.get_values()
	for id in _cards:
		var entry: Dictionary = _cards[id]
		var definition := entry["definition"] as UpgradeDefinition
		var level := _upgrades.get_level(id)
		var maxed := level >= definition.max_level
		var preview := _stats.preview_next_level(id) if not maxed else current
		(entry["level"] as Label).text = "Уровень %d / %d" % [level, definition.max_level]
		(entry["stats"] as Label).text = _format_effect_changes(definition, maxed, current, preview)
		if maxed:
			(entry["cost"] as Label).text = "Стоимость: —"
		else:
			var cost := _upgrades.get_next_cost(id)
			(entry["cost"] as Label).text = _format_cost(int(cost.get("coins", 0)), cost.get("resources", {}))
		var error := _upgrades.get_purchase_error(id)
		var status_text := _status_text(id, error)
		var status_label := entry["status"] as Label
		status_label.text = status_text
		status_label.add_theme_color_override("font_color", COLOR_OK if error == &"" else COLOR_ERROR)
		var button := entry["button"] as Button
		button.disabled = error != &""
		button.text = _button_text(error)
		button.tooltip_text = status_text


func _format_effect_changes(definition: UpgradeDefinition, maxed: bool, current: Dictionary, preview: Dictionary) -> String:
	var lines := PackedStringArray()
	var seen: Dictionary = {}
	for effect in definition.effects:
		if effect == null:
			continue
		var info := _card_stat_info(effect.stat)
		var key: StringName = info["stat"]
		if seen.has(key):
			continue
		seen[key] = true
		var label: String = info["label"]
		var fmt: String = info["format"]
		var now_text := fmt % float(current.get(key, 0.0))
		if maxed:
			lines.append("%s: %s (максимум)" % [label, now_text])
		else:
			var next_text := fmt % float(preview.get(key, 0.0))
			lines.append("%s: %s → %s" % [label, now_text, next_text])
	return "\n".join(lines)


func _card_stat_info(stat: StringName) -> Dictionary:
	if CARD_STATS.has(stat):
		return CARD_STATS[stat]
	return {"stat": stat, "label": String(stat), "format": "%.2f"}


func _format_cost(coins: int, resources: Dictionary) -> String:
	var parts := PackedStringArray()
	if coins > 0:
		parts.append("%d %s" % [coins, _plural(coins, "монета", "монеты", "монет")])
	for resource_id in resources:
		parts.append("%s ×%d" % [_resource_name(resource_id), int(resources[resource_id])])
	if parts.is_empty():
		return "Стоимость: —"
	return "Стоимость: " + " · ".join(parts)


func _plural(amount: int, one: String, few: String, many: String) -> String:
	var mod100 := amount % 100
	if mod100 >= 11 and mod100 <= 14:
		return many
	var mod10 := amount % 10
	if mod10 == 1:
		return one
	if mod10 >= 2 and mod10 <= 4:
		return few
	return many


func _resource_name(resource_id: StringName) -> String:
	if _inventory != null:
		var definition := _inventory.get_definition(resource_id)
		if definition != null:
			return definition.display_name
	return String(resource_id)


# --- Состояния покупки и уведомления ---

func _button_text(error: StringName) -> String:
	match error:
		&"":
			return "Купить"
		&"max_level":
			return "Максимальный уровень"
		&"no_coins":
			return "Недостаточно монет"
		&"no_materials":
			return "Недостаточно материалов"
	return "Покупка недоступна"


func _status_text(id: StringName, error: StringName) -> String:
	match error:
		&"":
			return "Доступно для покупки"
		&"max_level":
			return "Максимальный уровень достигнут"
		&"no_coins":
			var cost := _upgrades.get_next_cost(id)
			var needed := int(cost.get("coins", 0))
			var have := _economy.coins if _economy != null else 0
			return "Не хватает монет: нужно %d, есть %d" % [needed, have]
		&"no_materials":
			var cost := _upgrades.get_next_cost(id)
			var resources: Dictionary = cost.get("resources", {})
			var lacking := PackedStringArray()
			for resource_id in resources:
				var needed := int(resources[resource_id])
				var have := _inventory.get_amount(resource_id) if _inventory != null else 0
				if have < needed:
					lacking.append("%s: нужно %d, есть %d" % [_resource_name(resource_id), needed, have])
			if lacking.is_empty():
				return "Недостаточно материалов"
			return "Не хватает материалов — " + ", ".join(lacking)
		&"unavailable":
			return "Покупка недоступна: не подключены экономика или инвентарь"
		&"unknown":
			return "Улучшение не найдено"
		&"busy":
			return "Покупка уже выполняется"
	return "Покупка недоступна"


func _on_buy_pressed(id: StringName) -> void:
	if _upgrades == null:
		return
	_upgrades.purchase(id)


func _on_coins_changed(_coins: int) -> void:
	_refresh()


func _on_resource_changed(_resource_id: StringName, _amount: int) -> void:
	_refresh()


func _on_upgrades_changed() -> void:
	_refresh()


func _on_upgrade_purchased(upgrade_id: StringName, new_level: int) -> void:
	_refresh()
	var title := String(upgrade_id)
	var max_level := 0
	if _upgrades != null:
		var definition := _upgrades.get_definition(upgrade_id)
		if definition != null:
			title = definition.title
			max_level = definition.max_level
	var suffix := " (максимальный уровень)" if max_level > 0 and new_level >= max_level else ""
	_show_toast("Куплено: %s — уровень %d%s" % [title, new_level, suffix], true)


func _on_purchase_failed(upgrade_id: StringName, reason: StringName) -> void:
	_refresh()
	var title := String(upgrade_id)
	if _upgrades != null:
		var definition := _upgrades.get_definition(upgrade_id)
		if definition != null:
			title = definition.title
	var detail := _status_text(upgrade_id, reason)
	if not detail.is_empty():
		detail = detail.substr(0, 1).to_lower() + detail.substr(1)
	_show_toast("Не удалось купить «%s»: %s" % [title, detail], false)


func _show_toast(text: String, success: bool) -> void:
	_toast_label.text = text
	_toast_label.add_theme_color_override("font_color", COLOR_OK if success else COLOR_ERROR)
	_toast_panel.visible = true
	_toast_time_left = toast_duration
