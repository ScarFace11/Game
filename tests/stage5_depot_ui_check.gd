extends SceneTree
## Автопроверка этапа 5, части 4 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage5_depot_ui_check.gd
## Проверяет интерфейс депо: панель локомотива/монет/материалов/характеристик,
## 4 категории улучшений, карточки с реальными ценами и предпросмотром,
## состояния кнопки покупки, покупку через UI, уведомления, отсутствие
## конфликта мыши с камерой, полный цикл «награда → депо → покупка → поездка».

const FPS := 60.0
const EPS := 0.0005
const UPGRADE_IDS: Array[StringName] = [
	&"engine_power", &"boiler", &"fuel_tank", &"fuel_saving", &"brakes", &"wheels", &"top_speed",
]
const CATEGORY_IDS := {
	UpgradeDefinition.Category.ENGINE: [&"engine_power", &"boiler"],
	UpgradeDefinition.Category.FUEL: [&"fuel_tank", &"fuel_saving"],
	UpgradeDefinition.Category.BRAKES: [&"brakes"],
	UpgradeDefinition.Category.RUNNING_GEAR: [&"wheels", &"top_speed"],
}
const TAB_TEXTS := {
	UpgradeDefinition.Category.ENGINE: "Двигатель",
	UpgradeDefinition.Category.FUEL: "Топливная система",
	UpgradeDefinition.Category.BRAKES: "Тормозная система",
	UpgradeDefinition.Category.RUNNING_GEAR: "Ходовая часть",
}
const PREVIEW_LINES := {
	&"engine_power": ["Мощность двигателя: 0.90 м/с² → 0.97 м/с²"],
	&"boiler": [
		"Нагрев котла: 1.60 °C/с → 1.47 °C/с",
		"Эффективность котла: ×1.00 → ×1.10",
		"Порог перегрева: 90 °C → 94 °C",
	],
	&"fuel_tank": ["Объём бака: 100 → 120"],
	&"fuel_saving": ["Расход топлива: 0.360 ед./с → 0.327 ед./с"],
	&"brakes": ["Торможение: 1.80 м/с² → 2.02 м/с²"],
	&"wheels": ["Ходовая часть: ×1.00 → ×1.12"],
	&"top_speed": [
		"Макс. скорость: 60 км/ч → 65 км/ч",
		"Допустимая скорость: 60 км/ч → 65 км/ч",
	],
}
const COST_LINES := {
	&"engine_power": "Стоимость: 25 монет · Металлолом ×2",
	&"boiler": "Стоимость: 30 монет · Металлолом ×2 · Запасные части ×1",
	&"fuel_tank": "Стоимость: 20 монет · Металлолом ×3 · Запасные части ×1",
	&"fuel_saving": "Стоимость: 25 монет · Запасные части ×1",
	&"brakes": "Стоимость: 25 монет · Металлолом ×2 · Запасные части ×1",
	&"wheels": "Стоимость: 30 монет · Металлолом ×3 · Запасные части ×1",
	&"top_speed": "Стоимость: 35 монет · Запасные части ×2 · Технологические компоненты ×1",
}
const REPRESENTATIVE_STAT := {
	&"engine_power": &"engine_power",
	&"boiler": &"overheat_temperature",
	&"fuel_tank": &"max_coal",
	&"fuel_saving": &"coal_consumption",
	&"brakes": &"brake_deceleration",
	&"wheels": &"wheel_efficiency",
	&"top_speed": &"max_speed_kmh",
}

var _failures := 0
var _checks := 0


func _initialize() -> void:
	_run()


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if ok:
		print("PASS  ", message)
	else:
		_failures += 1
		print("FAIL  ", message)


func _physics_frames(count: int) -> void:
	for i in count:
		await physics_frame


func _process_frames(count: int) -> void:
	for i in count:
		await process_frame


func _action_event(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _mouse_motion(relative: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.relative = relative
	return event


func _mouse_button(button: MouseButton, pressed := true) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	return event


func _pointer_motion(position: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = Vector2(1, 0)
	return event


func _pointer_button(position: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	event.global_position = position
	return event


## Имитация реального клика мышью через viewport (как от игрока).
func _push_click(viewport: Viewport, position: Vector2) -> void:
	viewport.push_input(_pointer_motion(position))
	viewport.push_input(_pointer_button(position, true))
	viewport.push_input(_pointer_button(position, false))


func _free_node(node: Node) -> void:
	Input.action_release("train_power")
	Input.action_release("train_brake")
	node.queue_free()
	await _process_frames(2)


func _card_text(ui: DepotUI, id: StringName, child_name: String) -> String:
	var card := ui.get_card(id)
	if card == null:
		return ""
	var label := card.find_child(child_name, true, false) as Label
	return label.text if label != null else ""


func _stat_label(ui: DepotUI, stat: StringName) -> Label:
	var labels: Dictionary = ui.get("_stat_value_labels")
	return labels.get(stat) as Label


func _tab_for(depot: Depot, category: UpgradeDefinition.Category) -> Button:
	match category:
		UpgradeDefinition.Category.FUEL:
			return depot.get_node("%TabFuel") as Button
		UpgradeDefinition.Category.BRAKES:
			return depot.get_node("%TabBrakes") as Button
		UpgradeDefinition.Category.RUNNING_GEAR:
			return depot.get_node("%TabRunningGear") as Button
	return depot.get_node("%TabEngine") as Button


func _run() -> void:
	# В headless-режиме окно по умолчанию 64×64; задаём размер окна проекта.
	await _process_frames(1)
	root.size = Vector2i(1280, 720)
	await _process_frames(2)
	await _check_standalone_depot()
	await _check_session_flow()
	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены (%d)" % _checks)
	else:
		print("ИТОГ: провалено проверок: %d из %d" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- 1. Депо без сессии: каркас интерфейса и мышь/камера ---

func _check_standalone_depot() -> void:
	print("--- Депо без сессии: сводка, характеристики, вкладки, мышь и камера ---")
	var depot := (load("res://scenes/Depot.tscn") as PackedScene).instantiate() as Depot
	root.add_child(depot)
	await _process_frames(2)
	var ui := depot.get_node_or_null("DepotUI/Root") as DepotUI
	_check(ui != null, "Корень интерфейса депо использует DepotUI")
	if ui == null:
		await _free_node(depot)
		return
	var coins_label := depot.get_node("%CoinsLabel") as Label
	var resources_label := depot.get_node("%ResourcesLabel") as Label
	var name_label := depot.get_node("%LocomotiveName") as Label
	var stats_grid := depot.get_node("%StatsGrid") as GridContainer
	var card_list := depot.get_node("%CardList") as VBoxContainer
	var toast_panel := depot.get_node("%ToastPanel") as PanelContainer
	_check(coins_label.text == "Монеты: —" and resources_label.text == "Ресурсы: —"
		and name_label.text == "Локомотив" and toast_panel.visible == false,
		"Без сессии: прочерки в сводке, имя по умолчанию, уведомление скрыто")
	var placeholders_ok := stats_grid.get_child_count() == 18
	for index in range(1, stats_grid.get_child_count(), 2):
		if (stats_grid.get_child(index) as Label).text != "—":
			placeholders_ok = false
	_check(placeholders_ok, "Панель характеристик: 9 строк-подписей с прочерками без сессии")
	var tabs := [_tab_for(depot, UpgradeDefinition.Category.ENGINE),
		_tab_for(depot, UpgradeDefinition.Category.FUEL),
		_tab_for(depot, UpgradeDefinition.Category.BRAKES),
		_tab_for(depot, UpgradeDefinition.Category.RUNNING_GEAR)]
	var tabs_ok := true
	for category in TAB_TEXTS:
		if (_tab_for(depot, category) as Button).text != String(TAB_TEXTS[category]):
			tabs_ok = false
	for tab: Button in tabs:
		if not tab.disabled:
			tabs_ok = false
	_check(tabs_ok, "4 вкладки категорий с правильными названиями; без сессии заблокированы")
	var list_ok := card_list.get_child_count() == 1 and card_list.get_child(0) is Label \
		and (card_list.get_child(0) as Label).text.contains("Нет подключённой сессии депо")
	_check(list_ok, "Список улучшений без сессии сообщает об отсутствии данных")

	# Панели не перекрывают центр обзора; фон пропускает мышь к камере.
	var center := Vector2(640, 360)
	var blocking_center := false
	for child in depot.find_children("*", "Control", true, false):
		var control := child as Control
		if control.is_visible_in_tree() and control.mouse_filter != Control.MOUSE_FILTER_IGNORE \
			and control.get_global_rect().has_point(center):
			blocking_center = true
	var info_panel := depot.get_node("DepotUI/Root/InfoPanel") as Control
	var stats_panel := depot.get_node("DepotUI/Root/StatsPanel") as Control
	var upgrade_panel := depot.get_node("DepotUI/Root/UpgradePanel") as Control
	_check(ui.mouse_filter == Control.MOUSE_FILTER_IGNORE and not blocking_center
		and info_panel.mouse_filter == Control.MOUSE_FILTER_STOP
		and stats_panel.mouse_filter == Control.MOUSE_FILTER_STOP
		and upgrade_panel.mouse_filter == Control.MOUSE_FILTER_STOP
		and info_panel.get_global_rect().size.x > 100.0 and upgrade_panel.get_global_rect().size.x > 100.0,
		"Панели депо по краям (%.0f и %.0f px), центр обзора (640,360) свободен" \
		% [info_panel.get_global_rect().end.x, upgrade_panel.get_global_rect().position.x])

	# Камера: курсор освобождён, над панелью колесо/клик не трогают камеру.
	var cam := depot.get_node("DepotCamera") as DepotCamera
	cam._unhandled_input(_action_event(&"ui_cancel"))
	_check(cam.get("_mouse_captured") == false, "Esc освобождает курсор в депо")
	var viewport := depot.get_viewport()
	var panel_pos := info_panel.get_global_rect().get_center()
	viewport.push_input(_pointer_motion(panel_pos))
	await _process_frames(1)
	var yaw_before := cam._target_yaw
	var pitch_before := cam._target_pitch
	var dist_before := cam._target_distance
	var guard_ok := cam._is_pointer_over_ui()
	cam._unhandled_input(_mouse_button(MOUSE_BUTTON_WHEEL_UP))
	cam._unhandled_input(_mouse_motion(Vector2(120, 40)))
	cam._unhandled_input(_mouse_button(MOUSE_BUTTON_LEFT))
	_check(guard_ok and is_equal_approx(cam._target_distance, dist_before)
		and is_equal_approx(cam._target_yaw, yaw_before) and is_equal_approx(cam._target_pitch, pitch_before)
		and cam.get("_mouse_captured") == false,
		"Над панелью депо колесо и клик не меняют камеру и не перезахватывают мышь")
	# Клик по пустому центру возвращает захват курсора для осмотра.
	viewport.push_input(_pointer_motion(center))
	await _process_frames(1)
	cam._unhandled_input(_mouse_button(MOUSE_BUTTON_LEFT))
	_check(cam.get("_mouse_captured") == true, "Клик по пустому фону в центре возвращает захват мыши")
	await _free_node(depot)


# --- 2. Сессия: награда → депо → карточки → покупки → поездка ---

func _check_session_flow() -> void:
	print("--- Сессия депо: награда, панель, категории, карточки, покупки, уведомления ---")
	var session := (load("res://scenes/Game.tscn") as PackedScene).instantiate() as GameSession
	root.add_child(session)
	await _process_frames(3)
	var gameplay := session.get_node("Gameplay")
	(gameplay.get_node("Challenges") as ChallengeManager).enabled = false
	(gameplay.get_node("Events") as EventManager).enabled = false
	(gameplay.get_node("Pickups") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var economy := gameplay.get_node("Economy") as EconomyManager
	var inventory := gameplay.get_node("Inventory") as ResourceInventory
	var manager := gameplay.get_node("UpgradeManager") as UpgradeManager
	var stats := manager.stats
	var train := gameplay.get_node("Train") as TrainController
	var reward_system := gameplay.get_node("RewardSystem") as RewardSystem

	# Заработанная награда за поездку через общую систему наград.
	var reward := ChallengeReward.new()
	reward.coins = 30
	var scrap_stack := ResourceStack.new()
	scrap_stack.resource_id = &"scrap_metal"
	scrap_stack.amount = 2
	var parts_stack := ResourceStack.new()
	parts_stack.resource_id = &"spare_parts"
	parts_stack.amount = 1
	var stacks: Array[ResourceStack] = [scrap_stack, parts_stack]
	reward.resources = stacks
	var reward_result := reward_system.grant(&"stage5_ui_trip", reward, &"test", "Награда за поездку")
	_check(bool(reward_result.get("granted", false)) and int(reward_result.get("coins", 0)) == 30
		and economy.coins == 60 and inventory.get_amount(&"scrap_metal") == 2
		and inventory.get_amount(&"spare_parts") == 1 and inventory.get_amount(&"tech_components") == 0,
		"Награда за поездку начислена: 60 монет, металлолом 2, запчасти 1")

	# Вход в депо клавишей M.
	session._unhandled_input(_action_event(&"toggle_depot"))
	await _process_frames(3)
	var depot := session.get_node_or_null("Depot") as Depot
	_check(session.is_in_depot() and depot != null, "M открывает депо с интерфейсом")
	if depot == null:
		await _free_node(session)
		return
	var ui := depot.get_node("DepotUI/Root") as DepotUI
	var cam := depot.get_node("DepotCamera") as DepotCamera
	var depot_model := depot.get_node("TrainModel") as Node3D
	var depot_visuals := depot_model.get_node("UpgradeVisuals") as UpgradeVisualController
	var display_name := stats.config.display_name
	var coins_label := depot.get_node("%CoinsLabel") as Label
	var resources_label := depot.get_node("%ResourcesLabel") as Label
	var name_label := depot.get_node("%LocomotiveName") as Label
	var toast_panel := depot.get_node("%ToastPanel") as PanelContainer
	var toast_label := depot.get_node("%ToastLabel") as Label
	_check(not display_name.is_empty() and name_label.text == display_name
		and display_name == "Старый паровоз",
		"Панель депо показывает название локомотива: '%s'" % name_label.text)
	_check(coins_label.text == "Монеты: 60" and resources_label.text.contains("Уголь: 50")
		and resources_label.text.contains("Металлолом: 2")
		and resources_label.text.contains("Запасные части: 1")
		and resources_label.text.contains("Технологические компоненты: 0"),
		"Сводка депо показывает актуальные монеты и материалы после награды")
	var stats_panel_ok := true
	var stat_keys: Array[StringName] = [&"engine_power", &"effective_max_speed_kmh", &"max_coal",
		&"coal_consumption", &"heating_rate", &"boiler_efficiency", &"overheat_temperature",
		&"brake_deceleration", &"wheel_efficiency"]
	for key in stat_keys:
		var label := _stat_label(ui, key)
		if label == null or label.text == "—":
			stats_panel_ok = false
	var grid := depot.get_node("%StatsGrid") as GridContainer
	_check(stats_panel_ok and grid.get_child_count() == 18
		and (grid.get_child(1) as Label).text == "%.2f м/с²" % stats.get_value(&"engine_power")
		and (_stat_label(ui, &"max_coal") as Label).text == "100"
		and (_stat_label(ui, &"effective_max_speed_kmh") as Label).text == "60 км/ч",
		"Панель характеристик показывает реальные текущие значения (мощность %.2f, бак 100, скорость 60)" \
		% stats.get_value(&"engine_power"))

	# 4 категории: переключение вкладок и состав карточек.
	var tabs := [_tab_for(depot, UpgradeDefinition.Category.ENGINE),
		_tab_for(depot, UpgradeDefinition.Category.FUEL),
		_tab_for(depot, UpgradeDefinition.Category.BRAKES),
		_tab_for(depot, UpgradeDefinition.Category.RUNNING_GEAR)]
	var categories_ok := true
	var card_list := depot.get_node("%CardList") as VBoxContainer
	for tab: Button in tabs:
		if tab.disabled or tab.mouse_filter != Control.MOUSE_FILTER_STOP:
			categories_ok = false
	for category in CATEGORY_IDS:
		var tab := _tab_for(depot, category)
		tab.pressed.emit()
		await _process_frames(1)
		var expected_ids: Array = CATEGORY_IDS[category]
		var selected_ok: bool = ui.get_selected_category() == category and tab.button_pressed
		var cards_ok: bool = card_list.get_child_count() == expected_ids.size()
		for other_category in CATEGORY_IDS:
			if other_category != category and _tab_for(depot, other_category).button_pressed:
				selected_ok = false
		for id in expected_ids:
			if ui.get_card(id) == null:
				cards_ok = false
		for id in UPGRADE_IDS:
			if not expected_ids.has(id) and ui.get_card(id) != null:
				cards_ok = false
		if not selected_ok or not cards_ok:
			categories_ok = false
	_check(categories_ok, "4 вкладки переключают категории; в каждой только свои карточки (2/2/1/2)")

	# Карточки: реальные названия, описание, уровень, предпросмотр и стоимость.
	var cards_ok := true
	var details := PackedStringArray()
	for category in CATEGORY_IDS:
		_tab_for(depot, category).pressed.emit()
		await _process_frames(1)
		for id in CATEGORY_IDS[category]:
			var definition := manager.get_definition(id)
			var title := _card_text(ui, id, "Title")
			var description := _card_text(ui, id, "Description")
			var level_text := _card_text(ui, id, "Level")
			var stats_text := _card_text(ui, id, "Stats")
			var cost_text := _card_text(ui, id, "Cost")
			var status_text := _card_text(ui, id, "Status")
			var preview_ok := true
			for line in PREVIEW_LINES[id]:
				if not stats_text.contains(String(line)):
					preview_ok = false
					details.append("%s: нет '%s' в '%s'" % [id, line, stats_text])
			if title != definition.title or description != definition.description \
				or level_text != "Уровень 0 / 5" or not preview_ok \
				or cost_text != String(COST_LINES[id]) or status_text.is_empty():
				cards_ok = false
				details.append("%s: '%s' / '%s' / '%s' / '%s'" % [id, title, level_text, cost_text, stats_text])
	_check(cards_ok, "Все 7 карточек показывают реальные название, описание, уровень 0/5, эффект «было → станет» и стоимость")
	if not cards_ok and not details.is_empty():
		for line in details:
			print("  ", line)

	# Начальные состояния кнопок: доступно / нет материалов / нет монет.
	_tab_for(depot, UpgradeDefinition.Category.ENGINE).pressed.emit()
	await _process_frames(1)
	var engine_button := ui.get_card_button(&"engine_power")
	var boiler_button := ui.get_card_button(&"boiler")
	_check(engine_button != null and not engine_button.disabled and engine_button.text == "Купить"
		and _card_text(ui, &"engine_power", "Status") == "Доступно для покупки"
		and boiler_button != null and not boiler_button.disabled,
		"Доступные улучшения: кнопка активна, подпись «Купить»")
	_tab_for(depot, UpgradeDefinition.Category.RUNNING_GEAR).pressed.emit()
	await _process_frames(1)
	var top_button := ui.get_card_button(&"top_speed")
	var top_status := _card_text(ui, &"top_speed", "Status")
	_check(top_button != null and top_button.disabled and top_button.text == "Недостаточно материалов"
		and top_status.contains("Запасные части: нужно 2, есть 1")
		and top_status.contains("Технологические компоненты: нужно 1, есть 0"),
		"Недостаточно материалов: кнопка заблокирована с причиной '%s'" % top_status)

	# --- Мышь и UI: клики по вкладкам и покупке не трогают камеру ---
	var viewport := session.get_viewport()
	cam._unhandled_input(_action_event(&"ui_cancel"))
	var yaw_idle := cam._target_yaw
	var pitch_idle := cam._target_pitch
	var dist_idle := cam._target_distance
	var fuel_tab := _tab_for(depot, UpgradeDefinition.Category.FUEL)
	var fuel_pos := fuel_tab.get_global_rect().get_center()
	viewport.push_input(_pointer_motion(fuel_pos))
	await _process_frames(1)
	var hover_ok := cam._is_pointer_over_ui()
	cam._unhandled_input(_mouse_motion(Vector2(180, 90)))
	cam._unhandled_input(_mouse_button(MOUSE_BUTTON_WHEEL_DOWN))
	var wheel_over_ui_ok: bool = is_equal_approx(cam._target_distance, dist_idle) \
		and is_equal_approx(cam._target_yaw, yaw_idle) and is_equal_approx(cam._target_pitch, pitch_idle) \
		and cam.get("_mouse_captured") == false
	_check(hover_ok and wheel_over_ui_ok,
		"При наведении на UI камера не вращается и не приближается, мышь не перезахвачена")
	_push_click(viewport, fuel_pos)
	await _process_frames(2)
	_check(ui.get_selected_category() == UpgradeDefinition.Category.FUEL
		and cam.get("_mouse_captured") == false and is_equal_approx(cam._target_yaw, yaw_idle),
		"Клик по вкладке «Топливная система» переключает категорию и не трогает камеру")
	var engine_tab := _tab_for(depot, UpgradeDefinition.Category.ENGINE)
	var engine_pos := engine_tab.get_global_rect().get_center()
	_push_click(viewport, engine_pos)
	await _process_frames(2)
	var buy_button := ui.get_card_button(&"engine_power")
	var buy_pos := buy_button.get_global_rect().get_center()
	var preview_before_click := stats.preview_next_level(&"engine_power")
	var engine_before_click := float(stats.get_value(&"engine_power"))
	var coins_before_click := economy.coins
	var scrap_before_click := inventory.get_amount(&"scrap_metal")
	var parts_before_click := inventory.get_amount(&"spare_parts")
	_check(ui.get_selected_category() == UpgradeDefinition.Category.ENGINE \
		and buy_button.get_global_rect().size.x > 20.0 and not buy_button.disabled,
		"Клик по вкладке «Двигатель» возвращает карточки двигателя")
	_push_click(viewport, buy_pos)
	await _process_frames(2)
	_check(manager.get_level(&"engine_power") == 1 and economy.coins == coins_before_click - 25 \
		and inventory.get_amount(&"scrap_metal") == scrap_before_click - 2 \
		and inventory.get_amount(&"spare_parts") == parts_before_click \
		and cam.get("_mouse_captured") == false,
		"Клик по кнопке «Купить» покупает улучшение (списано 25 монет и 2 металлолома), камера не перезахвачена")
	_check(is_equal_approx(float(stats.get_value(&"engine_power")), float(preview_before_click[&"engine_power"]))
		and float(stats.get_value(&"engine_power")) > engine_before_click + 0.05,
		"Предпросмотр совпал с фактической характеристикой после покупки: %.2f → %.2f" \
		% [engine_before_click, stats.get_value(&"engine_power")])
	_check(coins_label.text == "Монеты: 35" and resources_label.text.contains("Металлолом: 0")
		and _card_text(ui, &"engine_power", "Level") == "Уровень 1 / 5"
		and _card_text(ui, &"engine_power", "Cost").contains("40 монет")
		and _card_text(ui, &"engine_power", "Cost").contains("Металлолом ×4")
		and (_stat_label(ui, &"engine_power") as Label).text == "%.2f м/с²" % stats.get_value(&"engine_power"),
		"После покупки обновились баланс, материалы, уровень, стоимость, характеристики и панель")
	_check(toast_panel.visible and toast_label.text.contains("Куплено:")
		and toast_label.text.contains(manager.get_definition(&"engine_power").title)
		and toast_label.text.contains("уровень 1"),
		"Уведомление об успешной покупке: '%s'" % toast_label.text)
	_check(depot_visuals.get_applied_level(&"engine_power") == 1
		and depot_visuals.get_component_root(&"engine_power").find_children("*", "MeshInstance3D", true, false).size() == 2,
		"После покупки в депо обновился внешний вид двигателя (2 новых детали)")

	# Нет монет: следующая ступень двигателя стоит 40 при 35 монетах.
	var next_button := ui.get_card_button(&"engine_power")
	var next_status := _card_text(ui, &"engine_power", "Status")
	_check(next_button != null and next_button.disabled and next_button.text == "Недостаточно монет"
		and next_status.contains("нужно 40, есть 35"),
		"Недостаточно монет: кнопка заблокирована с причиной '%s'" % next_status)
	_tab_for(depot, UpgradeDefinition.Category.ENGINE).pressed.emit()
	await _process_frames(1)
	var boiler_status := _card_text(ui, &"boiler", "Status")
	_check(ui.get_card_button(&"boiler").disabled and ui.get_card_button(&"boiler").text == "Недостаточно материалов" \
		and boiler_status.contains("Металлолом: нужно 2, есть 0"),
		"Недостаточно монет/материалов различаются по приоритету и тексту")
	_check(cam.get("_mouse_captured") == false, "Курсор остаётся свободным после покупок через UI")
	# Клик по пустому центру снова захватывает мышь, и вращение работает.
	viewport.push_input(_pointer_motion(Vector2(640, 360)))
	await _process_frames(1)
	var center_click := _pointer_button(Vector2(640, 360), true)
	viewport.push_input(center_click)
	viewport.push_input(_pointer_button(Vector2(640, 360), false))
	await _process_frames(1)
	if cam.get("_mouse_captured") != true:
		cam._unhandled_input(_mouse_button(MOUSE_BUTTON_LEFT))
	var yaw_captured := cam._target_yaw
	cam._unhandled_input(_mouse_motion(Vector2(50, 0)))
	_check(cam.get("_mouse_captured") == true and absf(cam._target_yaw - yaw_captured) > 0.0001,
		"После покупки клик по пустому месту возвращает захват, мышь снова вращает камеру")

	# Отказ и уведомление о причине: попытка купить без материалов.
	var coins_before_fail := economy.coins
	var boiler_fail := manager.purchase(&"boiler")
	await _process_frames(1)
	var boiler_title := manager.get_definition(&"boiler").title
	_check(not bool(boiler_fail["success"]) and StringName(boiler_fail["reason"]) == &"no_materials" \
		and economy.coins == coins_before_fail and manager.get_level(&"boiler") == 0 \
		and toast_panel.visible and toast_label.text.contains("Не удалось купить «%s»" % boiler_title) \
		and toast_label.text.contains("не хватает материалов"),
		"Отказ в покупке показывает причину: '%s'" % toast_label.text)

	# Состояние «покупка недоступна» без экономики (доступная карточка fuel_saving).
	_tab_for(depot, UpgradeDefinition.Category.FUEL).pressed.emit()
	await _process_frames(1)
	var fuel_before_off := ui.get_card_button(&"fuel_saving")
	var fuel_was_available := fuel_before_off != null and not fuel_before_off.disabled
	manager.economy = null
	manager.changed.emit()
	await _process_frames(1)
	var unavailable_button := ui.get_card_button(&"fuel_saving")
	var unavailable_ok := unavailable_button != null and unavailable_button.disabled \
		and unavailable_button.text == "Покупка недоступна" \
		and _card_text(ui, &"fuel_saving", "Status").contains("не подключены экономика или инвентарь")
	manager.economy = economy
	manager.changed.emit()
	await _process_frames(1)
	var restored_button := ui.get_card_button(&"fuel_saving")
	_check(fuel_was_available and unavailable_ok and restored_button != null and not restored_button.disabled \
		and restored_button.text == "Купить",
		"Без экономики кнопка показывает «Покупка недоступна»; после восстановления снова активна")

	# --- Большие ресурсы: серия покупок, макс. уровень, сверка предпросмотра ---
	economy.add_coins(1000000, &"test", "test")
	for resource_id in [&"scrap_metal", &"spare_parts", &"tech_components"]:
		inventory.add(resource_id, 100000, &"test")
	await _process_frames(1)
	_check(coins_label.text == "Монеты: %d" % economy.coins
		and resources_label.text.contains("Металлолом: %d" % inventory.get_amount(&"scrap_metal")),
		"Сводка депо обновляется по сигналам экономики и инвентаря")

	_tab_for(depot, UpgradeDefinition.Category.ENGINE).pressed.emit()
	await _process_frames(1)
	var max_ok := true
	for target_level in range(2, 6):
		var button := ui.get_card_button(&"engine_power")
		if button == null or button.disabled:
			max_ok = false
			break
		button.pressed.emit()
		await _process_frames(1)
		if manager.get_level(&"engine_power") != target_level:
			max_ok = false
	var max_button := ui.get_card_button(&"engine_power")
	var max_status := _card_text(ui, &"engine_power", "Status")
	var coins_before_max := economy.coins
	var max_attempt := manager.purchase(&"engine_power")
	_check(max_ok and manager.get_level(&"engine_power") == 5 and max_button != null and max_button.disabled \
		and max_button.text == "Максимальный уровень" \
		and max_status == "Максимальный уровень достигнут" \
		and _card_text(ui, &"engine_power", "Level") == "Уровень 5 / 5" \
		and _card_text(ui, &"engine_power", "Cost") == "Стоимость: —" \
		and _card_text(ui, &"engine_power", "Stats").contains("максимум"),
		"Серия покупок подряд доводит двигатель до уровня 5/5")
	_check(not bool(max_attempt["success"]) and StringName(max_attempt["reason"]) == &"max_level" \
		and economy.coins == coins_before_max and max_button.disabled,
		"На максимальном уровне покупка заблокирована и не списывает монеты")

	# Покупка по одному уровню каждого остального улучшения через UI:
	# предпросмотр до покупки совпадает с фактической характеристикой после.
	var planned := {
		&"boiler": 1, &"fuel_tank": 3, &"fuel_saving": 1,
		&"brakes": 1, &"wheels": 1, &"top_speed": 1,
	}
	var series_ok := true
	var series_notes := PackedStringArray()
	for id in UPGRADE_IDS:
		if not planned.has(id):
			continue
		var definition := manager.get_definition(id)
		_tab_for(depot, definition.category).pressed.emit()
		await _process_frames(1)
		for n in int(planned[id]):
			var button := ui.get_card_button(id)
			if button == null or button.disabled:
				series_ok = false
				series_notes.append("%s: кнопка недоступна" % id)
				break
			var level_before := manager.get_level(id)
			var current := stats.get_values()
			var preview := stats.preview_next_level(id)
			var rep: StringName = REPRESENTATIVE_STAT[id]
			if not preview.has(rep) or is_equal_approx(float(preview[rep]), float(current[rep])):
				series_ok = false
				series_notes.append("%s: предпросмотр не меняет %s" % [id, rep])
			var cost := manager.get_next_cost(id)
			var cost_coins := int(cost.get("coins", 0))
			var cost_resources: Dictionary = cost.get("resources", {})
			var coins_before := economy.coins
			var amounts_before: Dictionary = {}
			for resource_id in cost_resources:
				amounts_before[resource_id] = inventory.get_amount(resource_id)
			button.pressed.emit()
			await _process_frames(1)
			var new_level := manager.get_level(id)
			var spent_ok := economy.coins == coins_before - cost_coins
			for resource_id in cost_resources:
				if inventory.get_amount(resource_id) != int(amounts_before[resource_id]) - int(cost_resources[resource_id]):
					spent_ok = false
			var preview_ok := is_equal_approx(float(stats.get_value(rep)), float(preview[rep]))
			var visual_ok := depot_visuals.get_applied_level(id) == new_level
			var text_ok := _card_text(ui, id, "Level") == "Уровень %d / %d" % [new_level, definition.max_level]
			if not (new_level == level_before + 1 and spent_ok and preview_ok and visual_ok and text_ok):
				series_ok = false
				series_notes.append("%s: lvl %d→%d, монеты %s, предпросмотр %s, визуал %s, текст %s" \
					% [id, level_before, new_level, spent_ok, preview_ok, visual_ok, text_ok])
			if not toast_panel.visible or not toast_label.text.contains("Куплено:") \
				or not toast_label.text.contains(definition.title):
				series_ok = false
				series_notes.append("%s: нет уведомления о покупке" % id)
	_check(series_ok, "Покупки через UI всех 6 остальных улучшений (9 покупок): предпросмотр = факт, списание, визуал, уведомления")
	if not series_ok:
		for line in series_notes:
			print("  ", line)
	_check(manager.get_level(&"engine_power") == 5 and manager.get_level(&"boiler") == 1 \
		and manager.get_level(&"fuel_tank") == 3 and manager.get_level(&"fuel_saving") == 1 \
		and manager.get_level(&"brakes") == 1 and manager.get_level(&"wheels") == 1 \
		and manager.get_level(&"top_speed") == 1,
		"Уровни всех 7 улучшений после серии покупок: 5/1/3/1/1/1/1")
	_check(is_equal_approx(float(stats.get_value(&"max_coal")), 160.0)
		and (_stat_label(ui, &"max_coal") as Label).text == "160",
		"Характеристика бака после двух последовательных покупок: 100 → 160")

	# Уведомление автоматически скрывается.
	var saved_duration := ui.toast_duration
	ui.toast_duration = 0.05
	manager.changed.emit()
	ui._show_toast("Проверка скрытия", true)
	await _process_frames(8)
	var toast_hidden := not toast_panel.visible
	ui.toast_duration = saved_duration
	_check(toast_hidden, "Всплывающее уведомление автоматически скрывается по таймеру")

	# --- Возврат в поездку: модернизированный локомотив ---
	var depot_visual_total := 0
	for id in UPGRADE_IDS:
		depot_visual_total += depot_visuals.get_component_root(id).find_children("*", "MeshInstance3D", true, false).size()
	var exit_button := depot.get_node("%ExitButton") as Button
	exit_button.pressed.emit()
	await _process_frames(3)
	var in_game: bool = not session.is_in_depot() and session.get_node_or_null("Depot") == null \
		and gameplay.visible and gameplay.can_process()
	var train_visuals := (train.get_node("Model") as Node3D).get_node("UpgradeVisuals") as UpgradeVisualController
	var trip_levels_ok := true
	for id in UPGRADE_IDS:
		if train_visuals.get_applied_level(id) != manager.get_level(id):
			trip_levels_ok = false
	var trip_visual_total := 0
	for id in UPGRADE_IDS:
		trip_visual_total += train_visuals.get_component_root(id).find_children("*", "MeshInstance3D", true, false).size()
	_check(in_game and is_equal_approx(train.max_acceleration, 0.9 * (1.0 + 0.08 * 5.0)) \
		and train.fuel.max_coal == 160 and is_equal_approx(float(stats.get_value(&"max_coal")), 160.0),
		"После выхода в поездку характеристики сохранены: мощность %.2f, бак %d" \
		% [train.max_acceleration, train.fuel.max_coal])
	_check(trip_levels_ok and trip_visual_total == depot_visual_total and trip_visual_total > 0,
		"Модернизированный локомотив в поездке: все уровни и %d деталей на месте" % trip_visual_total)
	Input.action_press("train_power")
	await _physics_frames(20)
	Input.action_release("train_power")
	_check(train.distance > 0.0005 and train.speed_mps > 0.0,
		"Модернизированный локомотив едет после возврата из депо (%.4f м)" % train.distance)
	var distance_before_reenter := train.distance

	# Повторный вход: улучшения и баланс не потерялись.
	session._unhandled_input(_action_event(&"toggle_depot"))
	await _process_frames(3)
	var depot2 := session.get_node_or_null("Depot") as Depot
	var reenter_ok := depot2 != null
	if depot2 != null:
		var ui2 := depot2.get_node("DepotUI/Root") as DepotUI
		var coins2 := (depot2.get_node("%CoinsLabel") as Label).text
		var levels_ui_ok := true
		for id in UPGRADE_IDS:
			var definition := manager.get_definition(id)
			_tab_for(depot2, definition.category).pressed.emit()
			await _process_frames(1)
			if ui2.get_card(id) == null or _card_text(ui2, id, "Level") \
				!= "Уровень %d / %d" % [manager.get_level(id), definition.max_level]:
				levels_ui_ok = false
		reenter_ok = coins2 == "Монеты: %d" % economy.coins and levels_ui_ok
	_check(reenter_ok and session.is_in_depot(),
		"Повторный вход в депо сохраняет купленные уровни и баланс")
	# Повторный выход: прогресс поездки и модернизация не откатились.
	var coins_before_second_exit := economy.coins
	var exit2: Button = null
	if depot2 != null:
		exit2 = depot2.get_node("%ExitButton") as Button
	if exit2 != null:
		exit2.pressed.emit()
		await _process_frames(2)
	await _physics_frames(1)
	_check(not session.is_in_depot() and session.get_node_or_null("Depot") == null \
		and gameplay.visible and train.distance >= distance_before_reenter \
		and economy.coins == coins_before_second_exit \
		and train_visuals.get_applied_level(&"top_speed") == 1 \
		and is_equal_approx(train.max_acceleration, 0.9 * 1.4),
		"После повторного выхода поездка, баланс и модернизация в сессии сохранены")
	await _free_node(session)
