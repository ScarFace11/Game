extends SceneTree
## Автопроверка этапа 5, части 2 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage5_upgrades_check.gd
## Проверяет определения улучшений (.tres), единый источник характеристик,
## атомарную покупку (монеты/материалы/макс. уровень/повторное нажатие),
## рост стоимости, пересчёт характеристик, влияние на реальный игровой процесс
## и сохранение улучшений при переходе «игра ↔ депо».

const FPS := 60.0
const DT := 1.0 / FPS
const EPS := 0.0005
const UPGRADE_IDS: Array[StringName] = [
	&"engine_power", &"boiler", &"fuel_tank", &"fuel_saving", &"brakes", &"wheels", &"top_speed",
]
const RESOURCE_IDS: Array[StringName] = [&"coal", &"scrap_metal", &"spare_parts", &"tech_components"]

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


func _new_main() -> Node:
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	(main.get_node("Challenges") as ChallengeManager).enabled = false
	(main.get_node("Events") as EventManager).enabled = false
	# Сбор ресурсов на маршруте отключён, чтобы не искажать замеры расхода угля.
	(main.get_node("Pickups") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return main


func _free_main(main: Node) -> void:
	Input.action_release("train_power")
	Input.action_release("train_brake")
	main.queue_free()
	await _process_frames(2)


func _grant(main: Node, coins: int, materials: int = 100) -> void:
	var economy := main.get_node("Economy") as EconomyManager
	var inventory := main.get_node("Inventory") as ResourceInventory
	if coins > 0:
		economy.add_coins(coins, &"test", "test")
	for resource_id in [&"scrap_metal", &"spare_parts", &"tech_components"]:
		if materials > 0:
			inventory.add(resource_id, materials, &"test")


func _accelerated_speed(main: Node, frames: int) -> float:
	var train := main.get_node("Train") as TrainController
	Input.action_press("train_power")
	train._throttle = 1.0
	await _physics_frames(frames)
	var result := train.speed_mps
	Input.action_release("train_power")
	return result


func _temperature_after(main: Node, frames: int) -> float:
	var train := main.get_node("Train") as TrainController
	Input.action_press("train_power")
	train._throttle = 1.0
	await _physics_frames(frames)
	var result := train.engine.temperature
	Input.action_release("train_power")
	return result


func _coal_spent_full_power(main: Node, frames: int) -> int:
	var train := main.get_node("Train") as TrainController
	var fuel := train.fuel
	var before := fuel.fuel()
	fuel._burn_accumulator = 0.0
	Input.action_press("train_power")
	train._throttle = 1.0
	await _physics_frames(frames)
	var spent := before - fuel.fuel()
	Input.action_release("train_power")
	return spent


func _brake_stop_frames(main: Node, start_speed: float) -> int:
	var train := main.get_node("Train") as TrainController
	train._throttle = 0.0
	train._speed = start_speed
	Input.action_press("train_brake")
	var frames := 0
	while train.speed_mps > 0.01 and frames < 1500:
		await physics_frame
		frames += 1
	Input.action_release("train_brake")
	return frames


func _coast_speed(main: Node, frames: int) -> float:
	var train := main.get_node("Train") as TrainController
	train._throttle = 0.0
	train._speed = 16.0
	await _physics_frames(frames)
	return train.speed_mps


func _run() -> void:
	await _check_definitions_and_wiring()
	await _check_purchase_rules_and_atomicity()
	await _check_stats_apply_and_hud()
	await _check_gameplay_effects()
	await _check_session_persistence()
	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены (%d)" % _checks)
	else:
		print("ИТОГ: провалено проверок: %d из %d" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- 1. Определения, стоимость, базовые характеристики ---

func _check_definitions_and_wiring() -> void:
	print("--- Определения улучшений, стоимость, единый источник характеристик ---")
	var main := _new_main()
	await _physics_frames(2)
	var manager := main.get_node("UpgradeManager") as UpgradeManager
	var train := main.get_node("Train") as TrainController
	var stats := train.get_node("Stats") as LocomotiveStats
	var fuel := train.fuel
	var engine := train.engine
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var hud := main.get_node("HUD") as Hud

	_check(manager.stats == stats and train.stats == stats and stats.fuel == fuel and stats.config != null,
		"Связи: UpgradeManager → Train/Stats → TrainController/FuelSystem")
	_check(manager.economy == economy and manager.inventory == inventory and manager.progress != null
		and stats.get_parent() == train,
		"Связи: менеджер улучшений получает экономику, инвентарь и прогресс")

	var definitions := manager.get_definitions()
	_check(definitions.size() == 7, "Загружено 7 улучшений из resources/upgrades: %d" % definitions.size())
	var seen: Dictionary = {}
	var data_ok := true
	var effects_ok := true
	var resources_ok := true
	for definition in definitions:
		if definition == null or definition.id == &"" or seen.has(definition.id):
			data_ok = false
			continue
		seen[definition.id] = true
		if definition.title.is_empty() or definition.description.is_empty() or definition.max_level < 2 \
				or definition.base_coins <= 0 or definition.cost_growth < 1.0 or definition.base_resources.is_empty() \
				or definition.effects.is_empty():
			data_ok = false
		if manager.get_definition(definition.id) != definition or manager.get_max_level(definition.id) != definition.max_level:
			data_ok = false
		for effect in definition.effects:
			if effect == null or effect.per_level == 0.0 or not stats.has_base_stat(effect.stat):
				effects_ok = false
		for resource_id in definition.resources_cost(0):
			if inventory.get_definition(resource_id) == null:
				resources_ok = false
	_check(data_ok, "У каждого улучшения есть уникальный id, название, описание, категория, стоимость и эффекты")
	var all_ids_present := true
	for id in UPGRADE_IDS:
		if not seen.has(id):
			all_ids_present = false
	_check(all_ids_present, "Присутствуют все 7 категорий улучшений: %s" % [UPGRADE_IDS])
	_check(effects_ok, "Все эффекты ссылаются на существующие характеристики локомотива")
	_check(resources_ok, "Все требуемые материалы есть в инвентаре (ресурсы не выдуманы)")

	# Стоимость растёт с каждым уровнем (монеты и материалы), после максимума — 0.
	var cost_ok := true
	for definition in definitions:
		for level in range(1, definition.max_level):
			if definition.coins_cost(level) <= definition.coins_cost(level - 1):
				cost_ok = false
			var prev := definition.resources_cost(level - 1)
			var next := definition.resources_cost(level)
			for resource_id in next:
				if int(next[resource_id]) <= int(prev.get(resource_id, 0)):
					cost_ok = false
		if definition.coins_cost(definition.max_level) != 0 or not definition.resources_cost(definition.max_level).is_empty():
			cost_ok = false
	_check(cost_ok, "Стоимость каждого следующего уровня строго выше, после максимума не покупается")
	var power_def := manager.get_definition(&"engine_power")
	var effect_totals := power_def.total_effects(2) if power_def != null else []
	_check(effect_totals.size() == 1 and is_equal_approx(float(effect_totals[0]["per_level"]), 0.08)
		and is_equal_approx(float(effect_totals[0]["total"]), 0.16),
		"Итоговый эффект улучшения за уровень и на уровне 2 (+16%% к базе)")

	# Базовые характеристики: статистика, компоненты и HUD согласованы.
	var base_ok := is_equal_approx(stats.get_value(&"engine_power"), 0.9) \
		and is_equal_approx(stats.get_value(&"effective_max_speed_kmh"), 60.0) \
		and is_equal_approx(stats.get_value(&"max_coal"), 100.0) \
		and is_equal_approx(stats.get_value(&"current_coal"), 50.0) \
		and is_equal_approx(stats.get_value(&"heating_rate"), 1.6) \
		and is_equal_approx(stats.get_value(&"braking_efficiency"), 1.0) \
		and is_equal_approx(stats.get_value(&"wheel_efficiency"), 1.0) \
		and is_equal_approx(stats.get_value(&"coal_consumption"), 0.36) \
		and is_equal_approx(stats.get_base_value(&"engine_power"), 0.9) \
		and not stats.has_base_stat(&"max_acceleration")
	_check(base_ok, "Базовые характеристики в LocomotiveConfig и LocomotiveStats (мощность 0.9, скорость 60, бак 100, уголь 50)")
	var wiring_ok := is_equal_approx(train.max_acceleration, 0.9) and is_equal_approx(train.max_speed_kmh, 60.0) \
		and is_equal_approx(train.max_brake_deceleration, 1.8) and is_equal_approx(train.brake_build_rate, 1.5) \
		and is_equal_approx(train.drag_linear, 0.02) and is_equal_approx(train.drag_quadratic, 0.0008) \
		and fuel.max_coal == 100 and is_equal_approx(fuel.idle_burn_rate, 0.04) \
		and is_equal_approx(fuel.full_power_burn_rate, 0.32) and fuel.fuel() == 50 \
		and is_equal_approx(engine.heating_rate, 1.6) and is_equal_approx(engine.cooling_rate, 1.2) \
		and is_equal_approx(engine.overheat_temperature, 90.0) and is_equal_approx(engine.max_temperature, 120.0) \
		and is_equal_approx(engine.min_efficiency, 0.5) and is_equal_approx(engine.boiler_efficiency, 1.0)
	_check(wiring_ok, "TrainController, FuelSystem и EngineSystem получили базовые значения из LocomotiveStats")
	await _process_frames(2)
	_check((hud.get_node("%FuelValue") as Label).text == "50 / 100" and (hud.get_node("%SpeedLabel") as Label).text == "Скорость: 0 км/ч",
		"HUD читает те же значения: '%s', '%s'" % [(hud.get_node("%FuelValue") as Label).text, (hud.get_node("%SpeedLabel") as Label).text])

	var progress := UpgradeProgress.new()
	progress.set_level(&"x", -5)
	var negative_clamped := progress.get_level(&"x") == 0
	progress.set_level(&"x", 3)
	var copy := progress.get_all_levels()
	copy[&"x"] = 99
	_check(negative_clamped and progress.get_level(&"x") == 3 and progress.get_level(&"nope") == 0,
		"UpgradeProgress: уровни не отрицательные, копия не меняет прогресс")
	await _free_main(main)


# --- 2. Покупка: проверки, атомарность, стоимость, повторное нажатие ---

func _check_purchase_rules_and_atomicity() -> void:
	print("--- Покупка улучшений: проверки, атомарность, рост цены, максимум, повторное нажатие ---")
	var main := _new_main()
	await _physics_frames(2)
	var manager := main.get_node("UpgradeManager") as UpgradeManager
	var economy := main.get_node("Economy") as EconomyManager
	var inventory := main.get_node("Inventory") as ResourceInventory
	var train := main.get_node("Train") as TrainController
	var stats := train.stats
	var purchased: Array = []
	var failed: Array = []
	var changed_count := [0]
	manager.upgrade_purchased.connect(func(id: StringName, new_level: int) -> void: purchased.append([id, new_level]))
	manager.purchase_failed.connect(func(id: StringName, reason: StringName) -> void: failed.append([id, reason]))
	manager.changed.connect(func() -> void: changed_count[0] += 1)

	# Неизвестный ID.
	var unknown := manager.purchase(&"does_not_exist")
	_check(not bool(unknown["success"]) and unknown["reason"] == &"unknown" and manager.get_level(&"does_not_exist") == 0
		and manager.get_next_cost(&"does_not_exist").is_empty() and economy.coins == 30
		and not manager.can_purchase(&"does_not_exist"),
		"Несуществующий ID отклонён ('%s'), ресурсы не тронуты" % unknown["reason"])
	var unknown_ok := manager.get_definition(&"does_not_exist") == null and failed.size() == 1

	# Нет материалов (25 монет есть, металлолома 0).
	var no_mat := manager.purchase(&"engine_power")
	_check(not bool(no_mat["success"]) and no_mat["reason"] == &"no_materials" and economy.coins == 30
		and inventory.get_amount(&"scrap_metal") == 0 and manager.get_level(&"engine_power") == 0
		and is_equal_approx(stats.get_value(&"engine_power"), 0.9),
		"Недостаток материалов блокирует покупку, монеты и характеристики не изменились")
	var first_cost := manager.get_next_cost(&"engine_power")
	_check(int(first_cost.get("coins", -1)) == 25 and int((first_cost.get("resources", {}) as Dictionary).get(&"scrap_metal", -1)) == 2,
		"Стоимость 1-го уровня двигателя: 25 монет + 2 металлолома (%s)" % [first_cost])

	# Нет монет (материалы есть).
	inventory.add(&"scrap_metal", 5, &"test")
	economy.spend(economy.coins)
	var no_coins := manager.purchase(&"engine_power")
	_check(not bool(no_coins["success"]) and no_coins["reason"] == &"no_coins" and economy.coins == 0
		and inventory.get_amount(&"scrap_metal") == 5 and manager.get_level(&"engine_power") == 0,
		"Недостаток монет блокирует покупку, материалы не списаны")

	# Успешная покупка: ровно одна цена, сигналы, пересчёт характеристик.
	economy.add_coins(25, &"test", "test")
	var ok := manager.purchase(&"engine_power")
	_check(bool(ok["success"]) and ok["reason"] == &"" and ok["level"] == 1 and int(ok["coins_spent"]) == 25
		and int((ok["resources_spent"] as Dictionary).get(&"scrap_metal", 0)) == 2 and economy.coins == 0
		and inventory.get_amount(&"scrap_metal") == 3 and manager.get_level(&"engine_power") == 1,
		"Успешная покупка: списано 25 монет и 2 металлолома, уровень 1")
	_check(purchased.size() == 1 and purchased[0][0] == &"engine_power" and purchased[0][1] == 1
		and changed_count[0] == 1 and failed.size() == 3 and unknown_ok,
		"Сигналы: upgrade_purchased/changed один раз, purchase_failed на каждую неудачу")
	_check(is_equal_approx(stats.get_value(&"engine_power"), 0.9 * 1.08) and is_equal_approx(train.max_acceleration, 0.9 * 1.08),
		"После покупки характеристики пересчитаны: мощность 0.9 → %.3f м/с²" % train.max_acceleration)

	# Второй уровень: цена выросла (40 монет + 4 металлолома).
	var second_cost := manager.get_next_cost(&"engine_power")
	var second_coins := int(second_cost["coins"])
	var second_scrap := int((second_cost["resources"] as Dictionary)[&"scrap_metal"])
	_check(second_coins > 25 and second_scrap > 2 and second_coins == 40 and second_scrap == 4,
		"Цена 2-го уровня выросла: %d монет + %d металлолома (было 25 + 2)" % [second_coins, second_scrap])

	economy.add_coins(second_coins - 1, &"test", "test")
	var short_coins := manager.purchase(&"engine_power")
	_check(not bool(short_coins["success"]) and short_coins["reason"] == &"no_coins" and economy.coins == second_coins - 1
		and inventory.get_amount(&"scrap_metal") == 3 and manager.get_level(&"engine_power") == 1,
		"Не хватает 1 монеты: покупка отклонена, ресурсы не списаны")
	economy.add_coins(1, &"test", "test")
	var short_mat := manager.purchase(&"engine_power")
	_check(not bool(short_mat["success"]) and short_mat["reason"] == &"no_materials" and economy.coins == second_coins
		and inventory.get_amount(&"scrap_metal") == 3 and manager.get_level(&"engine_power") == 1,
		"Не хватает 1 металлолома: покупка отклонена, монеты не списаны")
	inventory.add(&"scrap_metal", 1, &"test")
	var ok2 := manager.purchase(&"engine_power")
	_check(bool(ok2["success"]) and ok2["level"] == 2 and economy.coins == 0 and inventory.get_amount(&"scrap_metal") == 0
		and is_equal_approx(stats.get_value(&"engine_power"), 0.9 * 1.16) and is_equal_approx(train.max_acceleration, 0.9 * 1.16),
		"Второй уровень куплен по выросшей цене: мощность %.3f м/с²" % train.max_acceleration)

	# Прокачка до максимума: цена каждого уровня растёт, ресурсы списываются точно.
	_grant(main, 100000, 100000)
	var definition := manager.get_definition(&"engine_power")
	var exact_spend := true
	while not manager.is_maxed(&"engine_power"):
		var level := manager.get_level(&"engine_power")
		var cost := manager.get_next_cost(&"engine_power")
		var coins_before := economy.coins
		var scrap_before := inventory.get_amount(&"scrap_metal")
		var expected_coins := int(cost["coins"])
		var expected_scrap := int((cost["resources"] as Dictionary)[&"scrap_metal"])
		var bought := manager.purchase(&"engine_power")
		if not bool(bought["success"]) or economy.coins != coins_before - expected_coins \
				or inventory.get_amount(&"scrap_metal") != scrap_before - expected_scrap \
				or manager.get_level(&"engine_power") != level + 1:
			exact_spend = false
	_check(exact_spend and manager.get_level(&"engine_power") == definition.max_level
		and definition.coins_cost(4) > definition.coins_cost(3),
		"Прокачка до максимума (%d ур.): каждый уровень списывает точную цену" % manager.get_level(&"engine_power"))
	_check(is_equal_approx(stats.get_value(&"engine_power"), 0.9 * (1.0 + 0.08 * definition.max_level)),
		"Максимальный уровень: мощность %.3f м/с²" % stats.get_value(&"engine_power"))

	var coins_at_max := economy.coins
	var scrap_at_max := inventory.get_amount(&"scrap_metal")
	var max_try := manager.purchase(&"engine_power")
	_check(not bool(max_try["success"]) and max_try["reason"] == &"max_level" and manager.is_maxed(&"engine_power")
		and manager.get_next_cost(&"engine_power").is_empty() and not manager.can_purchase(&"engine_power")
		and manager.get_purchase_error(&"engine_power") == &"max_level"
		and economy.coins == coins_at_max and inventory.get_amount(&"scrap_metal") == scrap_at_max
		and manager.get_level(&"engine_power") == definition.max_level,
		"Сверх максимального уровня купить нельзя, ресурсы не списаны")

	# Повторное нажатие: вызов purchase из обработчика сигнала не списывает цену второй раз.
	var reentrant: Array = []
	var reenter_handler := func(_id: StringName, _level: int) -> void:
		reentrant.append(manager.purchase(&"boiler"))
	manager.upgrade_purchased.connect(reenter_handler)
	var boiler_cost := manager.get_next_cost(&"boiler")
	var coins_before_re := economy.coins
	var scrap_before_re := inventory.get_amount(&"scrap_metal")
	var boiler_ok := manager.purchase(&"boiler")
	manager.upgrade_purchased.disconnect(reenter_handler)
	_check(bool(boiler_ok["success"]) and manager.get_level(&"boiler") == 1 and reentrant.size() == 1 \
		and not bool(reentrant[0]["success"]) and reentrant[0]["reason"] == &"busy" \
		and economy.coins == coins_before_re - int(boiler_cost["coins"]) \
		and inventory.get_amount(&"scrap_metal") == scrap_before_re - int((boiler_cost["resources"] as Dictionary)[&"scrap_metal"]),
		"Повторный вызов покупки из обработчика сигнала заблокирован (busy), цена списана один раз")

	# Ресурсы не уходят в минус.
	var non_negative := economy.coins >= 0
	for resource_id in RESOURCE_IDS:
		if inventory.get_amount(resource_id) < 0:
			non_negative = false
	_check(non_negative, "Монеты и материалы не уходят в минус (монеты %d)" % economy.coins)
	await _free_main(main)


# --- 3. Применение характеристик и согласованность с HUD ---

func _check_stats_apply_and_hud() -> void:
	print("--- Применение улучшений к компонентам и HUD ---")
	var main := _new_main()
	await _physics_frames(2)
	_grant(main, 100000, 1000)
	var manager := main.get_node("UpgradeManager") as UpgradeManager
	var train := main.get_node("Train") as TrainController
	var stats := train.stats
	var fuel := train.fuel
	var engine := train.engine
	var inventory := main.get_node("Inventory") as ResourceInventory
	var hud := main.get_node("HUD") as Hud

	var bought_all := true
	for id in UPGRADE_IDS:
		var result := manager.purchase(id)
		if not bool(result["success"]) or manager.get_level(id) != 1:
			bought_all = false
	_check(bought_all, "Все 7 улучшений куплены по первому уровню")

	_check(is_equal_approx(train.max_acceleration, 0.9 * 1.08),
		"Двигатель: мощность 0.9 → %.3f м/с² (TrainController.max_acceleration)" % train.max_acceleration)
	_check(is_equal_approx(engine.heating_rate, 1.6 * 0.92) and is_equal_approx(engine.boiler_efficiency, 1.1) \
		and is_equal_approx(engine.overheat_temperature, 94.0) and is_equal_approx(engine.max_temperature, 124.0) \
		and is_equal_approx(stats.get_value(&"overheat_resistance"), 4.0),
		"Котёл: нагрев %.3f °C/с, эффективность %.2f, порог %.0f °C, максимум %.0f °C" % [engine.heating_rate, engine.boiler_efficiency, engine.overheat_temperature, engine.max_temperature])
	_check(fuel.max_coal == 120 and inventory.get_cap(&"coal") == 120 and fuel.fuel() == 50 \
		and inventory.get_amount(&"coal") == 50 and is_equal_approx(stats.get_value(&"current_coal"), 50.0),
		"Бак: вместимость 100 → 120, текущий запас остался 50 (топливо не залито бесплатно)")
	_check(is_equal_approx(stats.get_value(&"fuel_efficiency"), 1.1) and is_equal_approx(fuel.idle_burn_rate, 0.04 / 1.1) \
		and is_equal_approx(fuel.full_power_burn_rate, 0.32 / 1.1) and is_equal_approx(stats.get_value(&"coal_consumption"), 0.36 / 1.1),
		"Экономия топлива: расход %.4f + %.4f = %.4f ед./с (было 0.36)" % [fuel.idle_burn_rate, fuel.full_power_burn_rate, stats.get_value(&"coal_consumption")])
	_check(is_equal_approx(train.max_brake_deceleration, 1.8 * 1.12) and is_equal_approx(train.brake_build_rate, 1.5 * 1.12) \
		and is_equal_approx(stats.get_value(&"braking_efficiency"), 1.12),
		"Тормоза: замедление %.3f м/с², нарастание %.2f 1/с" % [train.max_brake_deceleration, train.brake_build_rate])
	_check(is_equal_approx(train.drag_linear, 0.02 / 1.12) and is_equal_approx(train.drag_quadratic, 0.0008 / 1.12) \
		and is_equal_approx(stats.get_value(&"wheel_efficiency"), 1.12),
		"Ходовая: сопротивление %.5f/с + %.6f/м снижено на 12%%" % [train.drag_linear, train.drag_quadratic])
	_check(is_equal_approx(train.max_speed_kmh, 65.0) and is_equal_approx(stats.get_value(&"max_speed_kmh"), 65.0) \
		and is_equal_approx(stats.get_value(&"allowed_max_speed_kmh"), 65.0) \
		and is_equal_approx(stats.get_value(&"effective_max_speed_kmh"), 65.0),
		"Скорость: максимум 60 → %.0f км/ч (двигатель и ходовая)" % train.max_speed_kmh)

	await _process_frames(2)
	_check((hud.get_node("%FuelValue") as Label).text == "50 / 120" and (hud.get_node("%FuelBar") as ProgressBar).max_value == 120.0 \
		and (hud.get_node("%TempBar") as ProgressBar).max_value == 124.0,
		"HUD показывает новые значения: '%s', шкала топлива %.0f, шкала температуры %.0f" % [(hud.get_node("%FuelValue") as Label).text, (hud.get_node("%FuelBar") as ProgressBar).max_value, (hud.get_node("%TempBar") as ProgressBar).max_value])

	# Второй уровень бака: 140, уголь всё ещё 50; заправка теперь до 140.
	var second_tank := manager.purchase(&"fuel_tank")
	_check(bool(second_tank["success"]) and fuel.max_coal == 140 and inventory.get_cap(&"coal") == 140 and fuel.fuel() == 50,
		"Второй уровень бака: 120 → 140, текущий уголь по-прежнему 50")
	var added := fuel.refuel(1000, &"test")
	_check(added == 90 and fuel.fuel() == 140 and fuel.is_full(),
		"Заправка после расширения: +%d до полного бака 140" % added)
	await _process_frames(2)
	_check((hud.get_node("%FuelValue") as Label).text == "140 / 140",
		"HUD после заправки: '%s'" % (hud.get_node("%FuelValue") as Label).text)

	# Котёл реально смягчает падение эффективности при перегреве.
	engine._temperature = 110.0
	var expected_eff := lerpf(1.0, 0.5, (110.0 - 94.0) / (124.0 - 94.0)) * 1.1
	_check(absf(engine.efficiency - expected_eff) < 1e-4 and engine.is_overheated(),
		"При 110 °C эффективность двигателя %.3f вместо %.3f без улучшения" % [engine.efficiency, lerpf(1.0, 0.5, (110.0 - 94.0) / 30.0)])
	await _free_main(main)


# --- 4. Влияние на реальный игровой процесс ---

func _check_gameplay_effects() -> void:
	print("--- Влияние улучшений на реальный игровой процесс ---")

	# Мощность → разгон.
	var base_main := _new_main()
	await _physics_frames(2)
	var base_accel := await _accelerated_speed(base_main, 120)
	await _free_main(base_main)
	var up_main := _new_main()
	await _physics_frames(2)
	_grant(up_main, 100000, 1000)
	var manager := up_main.get_node("UpgradeManager") as UpgradeManager
	for i in 2:
		manager.purchase(&"engine_power")
	var up_accel := await _accelerated_speed(up_main, 120)
	_check(up_accel > base_accel + 0.08,
		"Мощность: за 2 с разгон %.3f м/с против %.3f м/с без улучшения" % [up_accel, base_accel])
	await _free_main(up_main)

	# Котёл → медленнее нагрев.
	base_main = _new_main()
	await _physics_frames(2)
	var base_temp := await _temperature_after(base_main, 600)
	await _free_main(base_main)
	up_main = _new_main()
	await _physics_frames(2)
	_grant(up_main, 100000, 1000)
	manager = up_main.get_node("UpgradeManager") as UpgradeManager
	for i in 2:
		manager.purchase(&"boiler")
	var up_temp := await _temperature_after(up_main, 600)
	_check(up_temp < base_temp - 1.5,
		"Котёл: за 10 с работы нагрев %.2f °C против %.2f °C без улучшения" % [up_temp, base_temp])
	await _free_main(up_main)

	# Экономия топлива → меньше расход угля за то же время.
	base_main = _new_main()
	await _physics_frames(2)
	var base_spent := await _coal_spent_full_power(base_main, 1200)
	await _free_main(base_main)
	up_main = _new_main()
	await _physics_frames(2)
	_grant(up_main, 100000, 1000)
	manager = up_main.get_node("UpgradeManager") as UpgradeManager
	for i in 5:
		manager.purchase(&"fuel_saving")
	var up_spent := await _coal_spent_full_power(up_main, 1200)
	_check(base_spent >= 6 and up_spent <= 5 and up_spent < base_spent,
		"Экономия топлива: за 20 с израсходовано %d угля против %d без улучшения" % [up_spent, base_spent])
	await _free_main(up_main)

	# Тормоза → быстрее остановка с той же скорости.
	base_main = _new_main()
	await _physics_frames(2)
	var base_stop := await _brake_stop_frames(base_main, 15.0)
	await _free_main(base_main)
	up_main = _new_main()
	await _physics_frames(2)
	_grant(up_main, 100000, 1000)
	manager = up_main.get_node("UpgradeManager") as UpgradeManager
	for i in 5:
		manager.purchase(&"brakes")
	var up_stop := await _brake_stop_frames(up_main, 15.0)
	_check(base_stop > 0 and up_stop > 0 and up_stop < int(float(base_stop) * 0.8),
		"Тормоза: остановка с 54 км/ч за %d кадров (%.2f с) против %d кадров (%.2f с)" % [up_stop, float(up_stop) / FPS, base_stop, float(base_stop) / FPS])
	await _free_main(up_main)

	# Колёса → меньше сопротивление при выбеге.
	base_main = _new_main()
	await _physics_frames(2)
	var base_coast := await _coast_speed(base_main, 300)
	await _free_main(base_main)
	up_main = _new_main()
	await _physics_frames(2)
	_grant(up_main, 100000, 1000)
	manager = up_main.get_node("UpgradeManager") as UpgradeManager
	for i in 5:
		manager.purchase(&"wheels")
	var up_coast := await _coast_speed(up_main, 300)
	_check(up_coast > base_coast + 0.4,
		"Колёса: через 5 с выбега скорость %.2f м/с против %.2f м/с без улучшения" % [up_coast, base_coast])
	await _free_main(up_main)

	# Максимальная скорость → преодолевает прежний предел 60 км/ч.
	base_main = _new_main()
	await _physics_frames(2)
	var base_train := base_main.get_node("Train") as TrainController
	Input.action_press("train_power")
	base_train._throttle = 1.0
	base_train._speed = 23.0
	await _physics_frames(10)
	var base_speed_kmh := base_train.speed_kmh
	Input.action_release("train_power")
	await _free_main(base_main)
	up_main = _new_main()
	await _physics_frames(2)
	_grant(up_main, 100000, 1000)
	manager = up_main.get_node("UpgradeManager") as UpgradeManager
	for i in 5:
		manager.purchase(&"top_speed")
	var up_train := up_main.get_node("Train") as TrainController
	Input.action_press("train_power")
	up_train._throttle = 1.0
	up_train._speed = 23.0
	await _physics_frames(30)
	var up_speed_kmh := up_train.speed_kmh
	Input.action_release("train_power")
	_check(base_speed_kmh > 59.0 and base_speed_kmh <= 60.0 + EPS,
		"Без улучшения скорость ограничена 60 км/ч (%.2f км/ч)" % base_speed_kmh)
	_check(up_speed_kmh > 60.5 and up_speed_kmh <= up_train.max_speed_kmh + EPS,
		"Скоростной ход: %.1f км/ч выше базового предела 60 км/ч и не превышает %.0f км/ч" % [up_speed_kmh, up_train.max_speed_kmh])
	await _free_main(up_main)


# --- 5. Сохранение улучшений в сессии «игра ↔ депо» ---

func _check_session_persistence() -> void:
	print("--- Сохранение улучшений при переходе «игра ↔ депо» ---")
	var session := (load("res://scenes/Game.tscn") as PackedScene).instantiate() as GameSession
	root.add_child(session)
	await _process_frames(3)
	var gameplay := session.get_node("Gameplay")
	(gameplay.get_node("Challenges") as ChallengeManager).enabled = false
	(gameplay.get_node("Events") as EventManager).enabled = false
	var manager := gameplay.get_node("UpgradeManager") as UpgradeManager
	var train := gameplay.get_node("Train") as TrainController
	var inventory := gameplay.get_node("Inventory") as ResourceInventory
	var economy := gameplay.get_node("Economy") as EconomyManager
	economy.add_coins(200, &"test", "test")
	inventory.add(&"scrap_metal", 20, &"test")
	inventory.add(&"spare_parts", 20, &"test")
	var p1 := manager.purchase(&"engine_power")
	var p2 := manager.purchase(&"fuel_tank")
	_check(bool(p1["success"]) and bool(p2["success"]) and manager.get_level(&"engine_power") == 1
		and manager.get_level(&"fuel_tank") == 1 and train.fuel.max_coal == 120 and train.fuel.fuel() == 50,
		"В сессии куплены двигатель и бак: мощность %.3f м/с², бак 120, уголь 50" % train.max_acceleration)
	var coins_before := economy.coins
	var event := InputEventAction.new()
	event.action = &"toggle_depot"
	event.pressed = true
	session._unhandled_input(event)
	await _process_frames(2)
	_check(session.is_in_depot(), "Переход в депо выполнен")
	session._unhandled_input(event)
	await _process_frames(2)
	_check(not session.is_in_depot() and gameplay.get_node("UpgradeManager") == manager and manager.get_level(&"engine_power") == 1 \
		and manager.get_level(&"fuel_tank") == 1 and is_equal_approx(train.max_acceleration, 0.9 * 1.08) \
		and train.fuel.max_coal == 120 and train.fuel.fuel() == 50 and economy.coins == coins_before \
		and inventory.get_amount(&"coal") == 50,
		"После возврата из депо уровни, характеристики, бак и баланс сохранились")
	session.queue_free()
	await _process_frames(2)
