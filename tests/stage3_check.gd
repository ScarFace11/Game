extends SceneTree
## Автопроверка этапа 3 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage3_check.gd
## Проверяет топливо и его расход, нулевое топливо, нагрев/перегрев и эффективность,
## сбор ресурсов (однократный), монеты (дистанция, вехи, завершение; без дублей),
## заправку (цена, лимит, нехватка монет, вне радиуса), HUD и совместимость.

const FPS := 60.0
const DT := 1.0 / FPS
const EPS := 0.0005
const ROUTE_A_PICKUPS: Array[String] = [
	"scrap_metal:1", "spare_parts:1", "coal:3", "scrap_metal:2", "coal:4",
	"spare_parts:1", "tech_components:1", "coal:3", "scrap_metal:2",
]

var _failures := 0
var _checks := 0
var _burned_coal := 0
var _last_coal := 0


func _initialize() -> void:
	_run()


## Учитывает суммарный расход угля по уменьшениям количества (пополнения
## предметами и заправкой не мешают измерению).
func _on_coal_changed(resource_id: StringName, amount: int) -> void:
	if resource_id != &"coal":
		return
	if amount < _last_coal:
		_burned_coal += _last_coal - amount
	_last_coal = amount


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


func _action_has_key(action: StringName, keycode: Key) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and (event as InputEventKey).physical_keycode == keycode:
			return true
	return false


func _action_event(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _new_main() -> Node:
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	# Этап 3 проверяет свои системы в изоляции: награды/события этапа 4 не должны
	# менять эталонный баланс монет и набор собранных предметов.
	(main.get_node("Challenges") as ChallengeManager).enabled = false
	(main.get_node("Events") as EventManager).enabled = false
	return main


func _free_main(main: Node) -> void:
	Input.action_release("train_power")
	Input.action_release("train_brake")
	main.queue_free()
	await _process_frames(2)


func _run() -> void:
	await _check_start_and_wiring()
	await _check_fuel_and_power()
	await _check_empty_fuel()
	await _check_temperature_and_overheat()
	await _check_route_a_resources_and_economy()
	await _check_refuel()
	await _check_hud_warnings()
	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены (%d)" % _checks)
	else:
		print("ИТОГ: провалено проверок: %d из %d" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- Старт, связи, инвентарь, HUD ---

func _check_start_and_wiring() -> void:
	print("--- Старт: связи, инвентарь, HUD, точки сбора ---")
	_check(_action_has_key("interact", KEY_F), "Input Map: interact = F")
	var main := _new_main()
	await _physics_frames(3)
	await _process_frames(3)
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var train := main.get_node("Train") as TrainController
	var station := main.get_node("RefuelStation") as RefuelStation
	var rewards := main.get_node("Rewards") as RouteRewardTracker
	var hud := main.get_node("HUD") as Hud
	var pickups := main.get_node("Pickups")
	_check(train.inventory == inventory and train.fuel.inventory == inventory and train.fuel == train.get_node("FuelSystem"),
		"Связи: инвентарь → топливная система → локомотив")
	_check(train.engine == train.get_node("EngineSystem") and station.fuel == train.fuel and station.economy == economy,
		"Связи: двигатель, заправка ↔ топливо ↔ экономика")
	_check(rewards.train == train and rewards.network == train.network and rewards.economy == economy
		and hud.train == train and hud.inventory == inventory and hud.economy == economy and hud.station == station,
		"Связи: награды и HUD получают нужные компоненты")

	var ids: Array[StringName] = []
	for definition in inventory.get_definitions():
		ids.append(definition.id)
	_check(ids.size() == 4 and ids.has(&"coal") and ids.has(&"scrap_metal") and ids.has(&"spare_parts") and ids.has(&"tech_components"),
		"Инвентарь: 4 ресурса заданы через ResourceDefinition (.tres): %s" % [ids])
	var defs_ok := true
	for definition in inventory.get_definitions():
		if definition.display_name.is_empty() or definition.description.is_empty():
			defs_ok = false
	_check(defs_ok, "У каждого ресурса есть уникальный id, название и описание")

	_check(train.fuel.fuel() == 50 and train.fuel.max_coal == 100, "Старт: уголь 50 / 100")
	_check(is_equal_approx(train.engine.temperature, train.engine.ambient_temperature) and train.engine.efficiency == 1.0,
		"Старт: температура %.0f °C, эффективность 1.0" % train.engine.temperature)
	_check(economy.coins == 30, "Старт: 30 монет")
	_check(pickups.get_child_count() == 11, "На карте %d точек сбора" % pickups.get_child_count())
	var pickup_ids: Array[StringName] = []
	for child in pickups.get_children():
		pickup_ids.append((child as ResourcePickup).get_resource_id())
	var all_types := pickup_ids.has(&"coal") and pickup_ids.has(&"scrap_metal") and pickup_ids.has(&"spare_parts") and pickup_ids.has(&"tech_components")
	_check(all_types, "Точки сбора покрывают все 4 типа ресурсов")

	_check((hud.get_node("%FuelValue") as Label).text == "50 / 100" and (hud.get_node("%TempValue") as Label).text == "20 °C"
		and (hud.get_node("%CoinsLabel") as Label).text == "Монеты: 30",
		"HUD при старте: уголь 50 / 100, температура 20 °C, монеты 30")
	var rows := hud.get_node("%ResourceList").get_children()
	var rows_text := PackedStringArray()
	for row in rows:
		rows_text.append((row as Label).text)
	_check(rows.size() == 4 and rows_text.has("Уголь: 50") and rows_text.has("Металлолом: 0")
		and rows_text.has("Запасные части: 0") and rows_text.has("Технологические компоненты: 0"),
		"HUD показывает количество каждого ресурса: %s" % [rows_text])
	_check(not (hud.get_node("%WarningLabel") as Label).visible, "Предупреждений при старте нет")
	_check((hud.get_node("%RefuelPanel") as PanelContainer).visible
		and (hud.get_node("%RefuelText") as Label).text.begins_with("F — заправить 25 ед. угля за 15 монет"),
		"HUD показывает доступность заправки: '%s'" % (hud.get_node("%RefuelText") as Label).text)
	await _free_main(main)


# --- Расход топлива, зависимость от мощности ---

func _check_fuel_and_power() -> void:
	print("--- Топливо: расход при работе и зависимость от мощности ---")
	var main := _new_main()
	await _physics_frames(2)
	var inventory := main.get_node("Inventory") as ResourceInventory
	var train := main.get_node("Train") as TrainController
	var fuel := train.fuel
	_last_coal = inventory.get_amount(&"coal")
	inventory.resource_changed.connect(_on_coal_changed)
	Input.action_press("train_power")
	await _physics_frames(300)
	var coal_after_5s := fuel.fuel()
	_check(train.power == 1.0 and train.speed_mps > 3.0, "W 5 с: мощность 100 %%, скорость %.1f м/с" % train.speed_mps)
	_check(coal_after_5s < 50 and 50 - coal_after_5s <= 2,
		"Уголь расходуется при работе двигателя: 50 → %d за 5 с (ожидаемо ~1,5)" % coal_after_5s)

	Input.action_release("train_power")
	await _physics_frames(90)
	_check(train.power == 0.0 and train._throttle == 0.0, "После отпускания W мощность и регулятор равны 0")
	var coal_at_rest := fuel.fuel()
	await _physics_frames(180)
	_check(fuel.fuel() == coal_at_rest, "На выбеге (двигатель не работает) топливо не расходуется: %d" % coal_at_rest)

	# Расход при половинной и полной мощности: W удерживается, регулятор
	# фиксируется через power_build_rate = 0 (иначе клавиша даёт только 0 или 1).
	Input.action_press("train_power")
	train.power_build_rate = 0.0
	train._throttle = 0.5
	fuel._burn_accumulator = 0.0
	_burned_coal = 0
	await _physics_frames(600)
	var burn_half := _burned_coal
	_check(is_equal_approx(train.power, 0.5), "Мощность 50 %% при регуляторе 0.5 (сейчас %.2f)" % train.power)
	_check(burn_half >= 1 and burn_half <= 3, "За 10 с при 50 %% мощности израсходовано %d угля (ожидаемо ~2)" % burn_half)

	train._throttle = 1.0
	fuel._burn_accumulator = 0.0
	_burned_coal = 0
	await _physics_frames(600)
	var burn_full := _burned_coal
	_check(train.power == 1.0, "Мощность 100 %% при регуляторе 1.0")
	_check(burn_full > burn_half and burn_full >= 3 and burn_full <= 4,
		"Расход зависит от мощности: 50 %% → %d, 100 %% → %d за 10 с (ожидаемо ~2 и ~3,6)" % [burn_half, burn_full])
	_check(fuel.fuel() >= 0, "Запас угля не уходит в минус (%d)" % fuel.fuel())
	Input.action_release("train_power")
	Input.action_release("train_brake")
	await _free_main(main)


# --- Нулевое топливо ---

func _check_empty_fuel() -> void:
	print("--- Нулевое топливо: нет тяги, плавное замедление, тормоз работает ---")
	var main := _new_main()
	await _physics_frames(2)
	var inventory := main.get_node("Inventory") as ResourceInventory
	var train := main.get_node("Train") as TrainController
	Input.action_press("train_power")
	await _physics_frames(660)
	var speed_before := train.speed_mps
	_check(train.power == 1.0 and speed_before > 6.0, "Разгон перед обнулением топлива: %.1f м/с" % speed_before)

	inventory.remove(&"coal", inventory.get_amount(&"coal"))
	_check(train.fuel.is_empty() and train.power == 0.0, "При нуле угля мощность двигателя сразу 0 (регулятор %.2f)" % train._throttle)
	_check(train._throttle > 0.5, "Регулятор (W) при этом всё ещё нажат")
	await physics_frame
	await physics_frame
	var coasting_speed := train.speed_mps
	var max_step := 0.0
	var prev := coasting_speed
	for i in 118:
		await physics_frame
		var now := train.speed_mps
		max_step = maxf(max_step, absf(now - prev))
		prev = now
	var v_max := train.max_speed_kmh / 3.6
	var drag_limit := (train.drag_linear * v_max + train.drag_quadratic * v_max * v_max) * DT + EPS
	_check(train.speed_mps < coasting_speed and train.speed_mps > coasting_speed * 0.7,
		"Поезд плавно замедляется сопротивлением: %.2f → %.2f м/с за 2 с (не мгновенно)" % [coasting_speed, train.speed_mps])
	_check(max_step <= drag_limit, "Замедление без топлива плавное: макс. шаг %.4f м/с ≤ %.4f" % [max_step, drag_limit])
	_check(train.fuel.fuel() == 0, "Уголь остаётся нулевым (без отрицательных значений)")

	var coast_drop := coasting_speed - train.speed_mps
	var before_brake := train.speed_mps
	Input.action_press("train_brake")
	await _physics_frames(60)
	_check(train.brake == 1.0 and before_brake - train.speed_mps > coast_drop * 1.5,
		"Тормоз работает без топлива: за 1 с %.2f → %.2f м/с (на выбеге было %.2f)" % [before_brake, train.speed_mps, coast_drop])
	var frames := 0
	while train.speed_mps > 0.0 and frames < 900:
		await physics_frame
		frames += 1
	_check(train.speed_mps == 0.0 and frames < 900, "Без топлива поезд останавливается тормозом за %.1f с" % (frames * DT))
	Input.action_release("train_power")
	Input.action_release("train_brake")
	await _free_main(main)


# --- Температура и перегрев ---

func _check_temperature_and_overheat() -> void:
	print("--- Температура двигателя и перегрев ---")
	var main := _new_main()
	await _physics_frames(2)
	var train := main.get_node("Train") as TrainController
	var engine := train.engine
	var hud := main.get_node("HUD") as Hud
	_check(is_equal_approx(engine.temperature, 20.0) and not engine.is_overheated(), "Старт: температура 20 °C, перегрева нет")
	Input.action_press("train_power")
	await _physics_frames(600)
	var heated := engine.temperature
	_check(heated > 28.0 and heated < 40.0 and engine.efficiency == 1.0,
		"Нагрев при полной мощности за 10 с: 20 → %.1f °C, эффективность 1.0" % heated)
	Input.action_release("train_power")
	await _physics_frames(300)
	_check(engine.temperature < heated - 2.0 and engine.temperature >= engine.ambient_temperature,
		"Охлаждение при снижении нагрузки: %.1f → %.1f °C за 5 с" % [heated, engine.temperature])

	# Искусственный перегрев: максимальная температура.
	engine._temperature = engine.max_temperature
	_check(engine.is_overheated() and is_equal_approx(engine.efficiency, engine.min_efficiency),
		"При максимальной температуре эффективность минимальна (%.2f)" % engine.efficiency)
	Input.action_press("train_power")
	await _physics_frames(132)
	_check(train._throttle == 1.0 and is_equal_approx(train.power, 0.5),
		"Перегрев снижает мощность: регулятор 100 %%, мощность двигателя %.0f %%" % (train.power * 100.0))
	_check(engine.temperature <= engine.max_temperature + EPS, "Температура не превышает максимум (%.1f °C)" % engine.temperature)
	await _process_frames(3)
	var warning := hud.get_node("%WarningLabel") as Label
	_check(warning.visible and warning.text.contains("Перегрев") and warning.text.contains("50 %"),
		"HUD предупреждает о перегреве: '%s'" % warning.text)
	_check((hud.get_node("%TempValue") as Label).text == "120 °C" and (hud.get_node("%PowerValue") as Label).text == "50 %",
		"HUD: температура 120 °C, мощность 50 %% (сейчас '%s', '%s')" % [(hud.get_node("%TempValue") as Label).text, (hud.get_node("%PowerValue") as Label).text])
	# Шаг ускорения при перегреве вдвое меньше обычного.
	var prev_speed := train.speed_mps
	await _physics_frames(2)
	var step := (train.speed_mps - prev_speed) / 2.0
	_check(step > 0.0 and step <= train.max_acceleration * 0.5 * DT + EPS,
		"Тяга при перегреве ограничена эффективностью: шаг %.4f м/с ≤ %.4f" % [step, train.max_acceleration * 0.5 * DT])

	engine._temperature = 95.0
	var expected_eff := lerpf(1.0, engine.min_efficiency, 5.0 / 30.0)
	_check(engine.efficiency > 0.5 and engine.efficiency < 1.0 and absf(engine.efficiency - expected_eff) < 0.001,
		"Эффективность между порогом и максимумом: %.3f (ожидаемо %.3f)" % [engine.efficiency, expected_eff])
	Input.action_release("train_power")
	await _free_main(main)


# --- Маршрут A: сбор ресурсов, экономика, HUD ---

func _check_route_a_resources_and_economy() -> void:
	print("--- Маршрут A: сбор ресурсов, монеты, HUD, отсутствие дублей ---")
	var main := _new_main()
	await _physics_frames(2)
	await _process_frames(2)
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var network := main.get_node("TestNetwork") as TrackNetwork
	var train := main.get_node("Train") as TrainController
	var rewards := main.get_node("Rewards") as RouteRewardTracker
	var hud := main.get_node("HUD") as Hud
	var pickups := main.get_node("Pickups")

	var pickup_events: Array[String] = []
	inventory.resource_added.connect(func(id: StringName, amount: int, source: StringName) -> void:
		if source == &"pickup":
			pickup_events.append("%s:%d" % [id, amount]))
	var coin_events: Array[Dictionary] = []
	economy.coins_added.connect(func(amount: int, source: StringName, detail: String) -> void:
		coin_events.append({"amount": amount, "source": source, "detail": detail}))
	var collected_counts: Dictionary = {}
	for child in pickups.get_children():
		var pickup := child as ResourcePickup
		var pickup_name := String(pickup.name)
		pickup.collected.connect(func(_def: ResourceDefinition, _amount: int) -> void:
			collected_counts[pickup_name] = int(collected_counts.get(pickup_name, 0)) + 1)

	var deadline := network.get_segment(&"end_left")
	Input.action_press("train_power")
	var frames := 0
	while frames < 90 * 60:
		await physics_frame
		frames += 1
		if train.current_segment == deadline and train.speed_mps == 0.0 and train.segment_distance >= deadline.get_length() - 0.0001:
			break
	_check(frames < 90 * 60, "Поезд доехал до тупика левой ветки (%.1f с)" % (frames * DT))
	_check(pickup_events == ROUTE_A_PICKUPS,
		"Собраны предметы по маршруту A (по одному разу): %s" % [pickup_events])
	var singles_ok := true
	for child in pickups.get_children():
		var count := int(collected_counts.get(child.name, 0))
		var pickup := child as ResourcePickup
		if count > 1 or (pickup.is_collected() and (count != 1 or pickup.visible)):
			singles_ok = false
	_check(singles_ok and collected_counts.size() == 9, "Каждый собранный предмет собран ровно один раз и исчез (%d)" % collected_counts.size())
	_check(inventory.get_amount(&"scrap_metal") == 5 and inventory.get_amount(&"spare_parts") == 2
		and inventory.get_amount(&"tech_components") == 1,
		"Инвентарь пополнен: металлолом %d, запчасти %d, компоненты %d" % [inventory.get_amount(&"scrap_metal"), inventory.get_amount(&"spare_parts"), inventory.get_amount(&"tech_components")])
	var coal_now := inventory.get_amount(&"coal")
	var burned := 50 + 10 - coal_now
	_check(burned >= 10 and burned <= 25 and coal_now > 0,
		"Уголь: 50 + 10 собранных − %d израсходовано = %d" % [burned, coal_now])
	var branch_b_ok := not (pickups.get_node("PickupRightBranchTech") as ResourcePickup).is_collected() \
		and not (pickups.get_node("PickupRightBranchParts") as ResourcePickup).is_collected() \
		and (pickups.get_node("PickupRightBranchTech") as ResourcePickup).visible
	_check(branch_b_ok, "Предметы правой ветки не собраны при проезде по левой")

	var distance_coins := int(floor(train.distance * 0.1 + 0.0001))
	var milestone_events: Array[Dictionary] = []
	var completion_events: Array[Dictionary] = []
	var distance_sum := 0
	for event in coin_events:
		match event["source"]:
			&"milestone":
				milestone_events.append(event)
			&"completion":
				completion_events.append(event)
			&"distance":
				distance_sum += int(event["amount"])
	_check(milestone_events.size() == 6 and milestone_events.all(func(e: Dictionary) -> bool: return int(e["amount"]) == 5),
		"Вехи: 6 участков по 5 монет, каждый один раз (%d)" % milestone_events.size())
	_check(completion_events.size() == 1 and int(completion_events[0]["amount"]) == 25
		and String(completion_events[0]["detail"]).contains("Тупик левой ветки"),
		"Завершение маршрута: +25 монет один раз ('%s')" % (completion_events[0]["detail"] if completion_events.size() == 1 else ""))
	_check(distance_sum == distance_coins and distance_sum > 60,
		"Монеты за путь: %d за %.1f м (0,1 за метр)" % [distance_sum, train.distance])
	var expected_coins := 30 + distance_coins + 30 + 25
	_check(economy.coins == expected_coins, "Баланс монет: 30 + %d + 30 + 25 = %d (сейчас %d)" % [distance_coins, expected_coins, economy.coins])
	_check(rewards.is_segment_rewarded(&"left_turn") and rewards.is_segment_rewarded(&"descent_left")
		and rewards.is_route_completed(&"end_left") and not rewards.is_route_completed(&"end_right"),
		"Учёт наград: левая ветка отмечена, правая — нет")

	await _process_frames(3)
	_check((hud.get_node("%CoinsLabel") as Label).text == "Монеты: %d" % economy.coins, "HUD показывает монеты: '%s'" % (hud.get_node("%CoinsLabel") as Label).text)
	var rows := {}
	for row in hud.get_node("%ResourceList").get_children():
		var text := (row as Label).text
		rows[text.get_slice(":", 0)] = text
	_check(rows.get("Металлолом", "") == "Металлолом: 5" and rows.get("Запасные части", "") == "Запасные части: 2"
		and rows.get("Технологические компоненты", "") == "Технологические компоненты: 1"
		and rows.get("Уголь", "") == "Уголь: %d" % coal_now,
		"HUD показывает собранные ресурсы: %s" % [rows.values()])
	_check((hud.get_node("%FuelValue") as Label).text == "%d / 100" % coal_now, "HUD показывает запас угля: '%s'" % (hud.get_node("%FuelValue") as Label).text)
	var warning := hud.get_node("%WarningLabel") as Label
	_check(train.engine.is_overheated() and warning.visible and warning.text.contains("Перегрев"),
		"К концу маршрута двигатель перегрелся, HUD предупреждает: '%s'" % warning.text)
	_check((hud.get_node("%ToastPanel") as PanelContainer).visible
		and (hud.get_node("%ToastLabel") as Label).text.contains("Маршрут пройден"),
		"Всплывающее уведомление о завершении маршрута: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	_check(not (hud.get_node("%RefuelPanel") as PanelContainer).visible, "Панель заправки скрыта вдали от станции")

	# Повторное стояние в тупике не начисляет монеты.
	var coins_at_end := economy.coins
	var distance_at_end := train.distance
	await _physics_frames(180)
	_check(economy.coins == coins_at_end and train.distance == distance_at_end,
		"На стоянке в тупике монеты за путь и награды не начисляются повторно")

	# Повторный проезд уже посещённых участков: только монеты за новый путь, без вех.
	coin_events.clear()
	train._segment = network.get_segment(&"left_turn")
	train._segment_distance = 0.0
	train._speed = 16.0
	train._throttle = 1.0
	frames = 0
	while train.current_segment == network.get_segment(&"left_turn") and frames < 20 * 60:
		await physics_frame
		frames += 1
	var repeat_sources: Array[StringName] = []
	var repeat_sum := 0
	for event in coin_events:
		repeat_sources.append(event["source"])
		repeat_sum += int(event["amount"])
	_check(train.current_segment == network.get_segment(&"straight_after_left") and repeat_sources.all(func(s: StringName) -> bool: return s == &"distance")
		and repeat_sum >= 6 and repeat_sum <= 8,
		"Повторный проезд left_turn → straight: только монеты за путь (+%d), вех нет" % repeat_sum)
	# Повторное прибытие в уже пройденный тупик: без награды за завершение.
	coin_events.clear()
	train._segment = deadline
	train._segment_distance = 0.0
	train._speed = 15.0
	frames = 0
	while train.speed_mps > 0.0 and frames < 20 * 60:
		await physics_frame
		frames += 1
	repeat_sources.clear()
	repeat_sum = 0
	for event in coin_events:
		repeat_sources.append(event["source"])
		repeat_sum += int(event["amount"])
	_check(repeat_sources.all(func(s: StringName) -> bool: return s == &"distance") and repeat_sum >= 5 and repeat_sum <= 7,
		"Повторное прибытие в end_left: только монеты за путь (+%d), без +25 за маршрут" % repeat_sum)
	Input.action_release("train_power")
	await _free_main(main)


# --- Заправка ---

func _check_refuel() -> void:
	print("--- Заправка углём ---")
	var main := _new_main()
	await _physics_frames(3)
	await _process_frames(3)
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var train := main.get_node("Train") as TrainController
	var station := main.get_node("RefuelStation") as RefuelStation
	var hud := main.get_node("HUD") as Hud
	var fuel := train.fuel
	var failed_messages: Array[String] = []
	var refueled_events: Array[Dictionary] = []
	station.refuel_failed.connect(func(message: String) -> void: failed_messages.append(message))
	station.refueled.connect(func(amount: int, cost: int) -> void: refueled_events.append({"amount": amount, "cost": cost}))

	_check(station.is_train_in_range() and fuel.fuel() == 50 and economy.coins == 30, "Заправка рядом с поездом; уголь 50, монеты 30")
	station._unhandled_input(_action_event("interact"))
	_check(fuel.fuel() == 75 and economy.coins == 15 and refueled_events.size() == 1
		and int(refueled_events[0]["amount"]) == 25 and int(refueled_events[0]["cost"]) == 15,
		"F у заправки: +25 угля за 15 монет (уголь %d, монеты %d)" % [fuel.fuel(), economy.coins])
	await _process_frames(3)
	var toast := hud.get_node("%ToastLabel") as Label
	_check((hud.get_node("%FuelValue") as Label).text == "75 / 100" and (hud.get_node("%CoinsLabel") as Label).text == "Монеты: 15",
		"HUD после заправки: '%s', '%s'" % [(hud.get_node("%FuelValue") as Label).text, (hud.get_node("%CoinsLabel") as Label).text])
	_check((hud.get_node("%ToastPanel") as PanelContainer).visible and toast.text == "Заправлено: +25 угля за 15 монет",
		"Уведомление об успешной заправке: '%s'" % toast.text)

	station._unhandled_input(_action_event("interact"))
	_check(fuel.fuel() == 100 and economy.coins == 0, "Вторая заправка: уголь 100 / 100, монеты 0")
	await _process_frames(3)
	_check((hud.get_node("%RefuelText") as Label).text == "Бак полон", "HUD: '%s'" % (hud.get_node("%RefuelText") as Label).text)
	_check(station.try_refuel() == &"full" and fuel.fuel() == 100 and failed_messages.size() == 1,
		"При полном баке заправка отклоняется, запас не выше максимума (100)")

	inventory.remove(&"coal", 30)
	_check(station.get_offer()["status"] == &"no_coins" and station.try_refuel() == &"no_coins"
		and fuel.fuel() == 70 and economy.coins == 0 and failed_messages.size() == 2,
		"Без монет заправка недоступна (уголь остаётся 70, списаний нет)")
	await _process_frames(3)
	_check((hud.get_node("%RefuelText") as Label).text == "Недостаточно монет (нужно 15)",
		"HUD объясняет нехватку монет: '%s'" % (hud.get_node("%RefuelText") as Label).text)

	economy.add_coins(5, &"test")
	_check(station.try_refuel() == &"ok" and fuel.fuel() == 78 and economy.coins == 0,
		"Частичная покупка по средствам: 70 → %d угля, монеты %d" % [fuel.fuel(), economy.coins])

	economy.add_coins(1000, &"test")
	inventory.remove(&"coal", 10)
	_check(station.try_refuel() == &"ok" and fuel.fuel() == 93, "Заправка не выше максимума: 68 + 25 = %d" % fuel.fuel())
	var coins_before := economy.coins
	_check(station.try_refuel() == &"ok" and fuel.fuel() == 100 and coins_before - economy.coins == 5,
		"Остаток бункера 7 ед. куплен за 5 монет (ceil(7 × 0,6)); запас ровно 100")
	_check(station.try_refuel() == &"full" and fuel.fuel() == 100, "Выше максимума запас не поднимается (100)")

	# Угольный предмет не собирается при полном баке и собирается после расхода.
	var pickup := main.get_node("Pickups/PickupTurnCoal") as ResourcePickup
	train._segment = train.network.get_segment(&"left_turn")
	train._segment_distance = 30.0
	train._apply_transform()
	await _physics_frames(3)
	_check(not pickup.is_collected() and fuel.fuel() == 100, "Угольный предмет при полном баке остаётся на карте")
	inventory.remove(&"coal", 10)
	await _physics_frames(3)
	_check(pickup.is_collected() and fuel.fuel() == 93, "После освобождения места предмет собран: уголь %d" % fuel.fuel())

	# Предмет не собирается частично и не теряет единицы ресурса.
	inventory.add(&"coal", 5, &"test")
	var climb_pickup := main.get_node("Pickups/PickupClimbCoal") as ResourcePickup
	train._segment = train.network.get_segment(&"climb")
	train._segment_distance = 45.0
	train._apply_transform()
	await _physics_frames(3)
	_check(not climb_pickup.is_collected() and fuel.fuel() == 98,
		"Предмет не собирается частично (место 2 из 4): уголь %d" % fuel.fuel())
	inventory.remove(&"coal", 5)
	await _physics_frames(3)
	_check(climb_pickup.is_collected() and fuel.fuel() == 97,
		"После освобождения места предмет собран целиком: уголь %d" % fuel.fuel())
	Input.action_release("train_power")
	await _free_main(main)

	# Нулевая и очень малая цена: нет бесплатной выдачи при нехватке монет.
	var edge_main := _new_main()
	await _physics_frames(3)
	var edge_station := edge_main.get_node("RefuelStation") as RefuelStation
	var edge_economy := edge_main.get_node("Economy") as EconomyManager
	var edge_fuel := (edge_main.get_node("Train") as TrainController).fuel
	edge_economy.spend(edge_economy.coins)
	edge_station.price_per_unit = 0.0000001
	var edge_coal := edge_fuel.fuel()
	_check(edge_station.try_refuel() == &"no_coins" and edge_fuel.fuel() == edge_coal
		and edge_economy.coins == 0,
		"Малая цена не даёт бесплатный уголь при нуле монет")
	edge_station.price_per_unit = 0.0
	_check(edge_station.get_offer()["cost"] == 0 and edge_station.try_refuel() == &"ok"
		and edge_fuel.fuel() == edge_coal + 25 and edge_economy.coins == 0,
		"Нулевая цена — бесплатная заправка без списаний (уголь %d)" % edge_fuel.fuel())
	await _free_main(edge_main)

	# Вне радиуса действия заправка недоступна.
	var far_main := _new_main()
	await _physics_frames(3)
	var far_train := far_main.get_node("Train") as TrainController
	var far_station := far_main.get_node("RefuelStation") as RefuelStation
	var far_inventory := far_main.get_node("Inventory") as ResourceInventory
	var far_hud := far_main.get_node("HUD") as Hud
	far_train._segment_distance = 90.0
	far_train._apply_transform()
	await _process_frames(3)
	var coal_far := far_inventory.get_amount(&"coal")
	_check(not far_station.is_train_in_range() and far_station.try_refuel() == &"out_of_range"
		and far_inventory.get_amount(&"coal") == coal_far and not (far_hud.get_node("%RefuelPanel") as PanelContainer).visible,
		"Вдали от заправки панель скрыта, F ничего не меняет (уголь %d)" % far_inventory.get_amount(&"coal"))
	await _free_main(far_main)


# --- HUD: предупреждения о топливе и перегреве ---

func _check_hud_warnings() -> void:
	print("--- HUD: критические предупреждения ---")
	var main := _new_main()
	await _physics_frames(3)
	var inventory := main.get_node("Inventory") as ResourceInventory
	var train := main.get_node("Train") as TrainController
	var hud := main.get_node("HUD") as Hud
	var warning := hud.get_node("%WarningLabel") as Label
	inventory.remove(&"coal", 35)
	await _process_frames(3)
	_check(warning.visible and warning.text.contains("Мало угля") and not warning.text.contains("Нет угля"),
		"Мало угля (15 / 100): предупреждение '%s'" % warning.text)
	_check((hud.get_node("%FuelValue") as Label).text == "15 / 100" and (hud.get_node("%FuelBar") as ProgressBar).value == 15.0,
		"HUD: уголь 15 / 100 и полоса топлива 15")
	inventory.remove(&"coal", 15)
	train.engine._temperature = 100.0
	await _process_frames(3)
	_check(warning.visible and warning.text.contains("Нет угля") and warning.text.contains("Перегрев"),
		"Нет угля + перегрев: предупреждение '%s'" % warning.text)
	_check((hud.get_node("%TempValue") as Label).text == "100 °C" and (hud.get_node("%FuelBar") as ProgressBar).value == 0.0,
		"HUD: температура 100 °C, полоса топлива 0")
	Input.action_press("train_power")
	await _physics_frames(60)
	await _process_frames(3)
	_check(train.power == 0.0 and (hud.get_node("%PowerValue") as Label).text == "0 %", "Без угля HUD показывает мощность 0 %")
	Input.action_release("train_power")
	await _free_main(main)
