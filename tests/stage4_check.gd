extends SceneTree
## Автопроверка этапа 4 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage4_check.gd
## Проверяет 6 типов испытаний (прогресс/завершение/провал/таймер), 5 типов
## случайных событий и правила генерации, награды и защиту от дублей, HUD.

const FPS := 60.0
const DT := 1.0 / FPS
const EPS := 0.0005
const CHALLENGE_IDS: Array[StringName] = [
	&"speed_control", &"fuel_economy", &"timed_checkpoint",
	&"collect_resources", &"climb", &"careful_driving",
]
const EVENT_IDS: Array[StringName] = [
	&"resource_discovery", &"abandoned_cargo", &"temporary_challenge",
	&"speed_limit", &"alternative_route",
]

var _failures := 0
var _checks := 0
var _burn_total := 0
var _burn_last_coal := 0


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


## Создаёт Main с управляемыми настройками: без авто-испытаний/событий,
## если не указано иное (настройки ставятся до _ready сцены).
func _new_main(auto_challenges := false, events_enabled := false, auto_events := false) -> Node:
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	var challenges := main.get_node("Challenges") as ChallengeManager
	if not auto_challenges:
		challenges.auto_start_ids.clear()
	var events := main.get_node("Events") as EventManager
	events.enabled = events_enabled
	events.auto_generate = auto_events and events_enabled
	root.add_child(main)
	return main


func _free_main(main: Node) -> void:
	Input.action_release("train_power")
	Input.action_release("train_brake")
	main.queue_free()
	await _process_frames(2)


func _definition(challenges: ChallengeManager, id: StringName) -> ChallengeDefinition:
	return challenges.find_definition(id)


func _on_coal_for_burn(resource_id: StringName, amount: int) -> void:
	if resource_id != &"coal":
		return
	if amount < _burn_last_coal:
		_burn_total += _burn_last_coal - amount
	_burn_last_coal = amount


func _run() -> void:
	await _check_start_and_auto()
	await _check_rewards_and_duplicates()
	await _check_speed_control()
	await _check_fuel_economy()
	await _check_collect_resources()
	await _check_climb()
	await _check_careful_driving()
	await _check_timed_checkpoint()
	await _check_events_pickups()
	await _check_events_temporary_and_limit()
	await _check_events_route()
	await _check_event_generation()
	await _check_full_run()
	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены (%d)" % _checks)
	else:
		print("ИТОГ: провалено проверок: %d из %d" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- Старт, данные, автозапуск, лимит активных, HUD ---

func _check_start_and_auto() -> void:
	print("--- Старт этапа 4: данные, связи, автозапуск, лимит, HUD ---")
	_check(_action_has_key("debug_force_event", KEY_F4), "Input Map: debug_force_event = F4")
	_check(_action_has_key("debug_start_challenge", KEY_F6), "Input Map: debug_start_challenge = F6")
	var main := _new_main(true, false, false)
	await _physics_frames(3)
	await _process_frames(3)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var events := main.get_node("Events") as EventManager
	var rewards := main.get_node("RewardSystem") as RewardSystem
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var train := main.get_node("Train") as TrainController
	var network := main.get_node("TestNetwork") as TrackNetwork
	var hud := main.get_node("HUD") as Hud
	_check(challenges.train == train and challenges.network == network and challenges.inventory == inventory and challenges.rewards == rewards,
		"Связи испытаний: поезд, сеть, инвентарь, награды")
	_check(events.train == train and events.network == network and events.inventory == inventory
		and events.challenges == challenges and events.rewards == rewards and events.pickups_root == main.get_node("Pickups"),
		"Связи событий: поезд, сеть, инвентарь, испытания, награды, Pickups")
	_check(rewards.economy == economy and rewards.inventory == inventory, "Связи наград: экономика и инвентарь")
	_check(hud.challenges == challenges and hud.events == events and hud.rewards == rewards,
		"HUD получает менеджеры испытаний, событий и наград")

	_check(challenges.get_definitions().size() == 6, "Определений испытаний: 6")
	var defs_ok := true
	for id in CHALLENGE_IDS:
		var definition := _definition(challenges, id)
		if definition == null or definition.title.is_empty() or definition.description.is_empty() or definition.reward == null:
			defs_ok = false
		# У всех 6 типов должен быть свой тип.
		if definition != null and int(definition.type) != CHALLENGE_IDS.find(id):
			defs_ok = false
	_check(defs_ok, "Все 6 типов испытаний заданы через .tres с названием, описанием и наградой")
	_check(events.definitions.size() == 5, "Определений событий: 5")
	var event_types_ok := true
	for i in EVENT_IDS.size():
		var event_def := events.definitions[i] as EventDefinition
		if event_def == null or event_def.id != EVENT_IDS[i] or int(event_def.type) != i or event_def.title.is_empty() or event_def.description.is_empty():
			event_types_ok = false
	var alt := events.definitions[4] as EventDefinition
	_check(event_types_ok, "Все 5 типов событий заданы через .tres по порядку типов")
	_check(alt != null and alt.reward != null and network.get_segment(alt.junction_segment_id) != null
		and network.get_outgoing(network.get_segment(alt.junction_segment_id)).has(network.get_segment(alt.alternative_branch_id)),
		"Альтернативный маршрут привязан к реальной ветке TrackNetwork")

	_check(challenges.max_active == 4 and challenges.get_active().size() == 3,
		"Автозапуск: 3 активных испытания при настраиваемом лимите 4")
	var active_ids: Array[StringName] = []
	for active in challenges.get_active():
		active_ids.append(active.definition.id)
	_check(active_ids.has(&"speed_control") and active_ids.has(&"fuel_economy") and active_ids.has(&"climb"),
		"Автозапуск: контроль скорости, экономия топлива, подъём (%s)" % [active_ids])
	_check(challenges.get_state(&"speed_control") == ChallengeProgress.State.ACTIVE
		and challenges.get_state(&"timed_checkpoint") == ChallengeProgress.State.AVAILABLE,
		"Состояния: активные и доступные различаются")
	var panel := hud.get_node("%ChallengesPanel") as PanelContainer
	var list := hud.get_node("%ChallengesList") as VBoxContainer
	_check(panel.visible and list.get_child_count() == 3, "HUD: панель активных испытаний видна, 3 строки автозапуска")
	var found_speed := false
	for row in list.get_children():
		var title := (row.get_child(0) as Label).text
		if title.begins_with("Контроль скорости"):
			found_speed = true
			var description := (row.get_child(1) as Label).text
			var goal := (row.get_child(2) as Label).text
			var bar := row.get_child(3) as ProgressBar
			var detail := (row.get_child(4) as Label).text
			_check(title.contains("активно") and not description.is_empty() and goal.begins_with("Цель:")
				and goal.contains("20–50 км/ч") and bar is ProgressBar and detail.contains("%"),
				"HUD-строка испытания: название/состояние, описание, цель, прогресс ('%s' | '%s' | '%s')" % [title, goal, detail])
	_check(found_speed, "HUD показывает контроль скорости среди активных")

	_check(challenges.get_available().size() == 3 and challenges.start_challenge(&"timed_checkpoint")
		and challenges.get_active().size() == 4,
		"Свободный слот лимита: 4-е испытание (скоростной заезд) запускается")
	_check(hud.get_node("%ToastPanel") is PanelContainer and (hud.get_node("%ToastLabel") as Label).text.begins_with("Испытание начато: Скоростной заезд"),
		"HUD-уведомление о старте испытания: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	await _process_frames(2)
	_check(list.get_child_count() == 4, "HUD добавил строку 4-го испытания")
	_check(not challenges.start_challenge(&"collect_resources") and challenges.get_active().size() == 4,
		"При заполненном лимите (4) пятое испытание не запускается")
	_check(not challenges.start_challenge(&"speed_control"), "Повторный запуск уже активного испытания отклоняется")

	challenges.max_active = 5
	_check(challenges.start_challenge(&"collect_resources") and challenges.get_active().size() == 5,
		"Лимит активных настраивается: max_active = 5 → запуск 5-го")
	await _process_frames(3)
	_check(list.get_child_count() == 5 and (hud.get_node("%ToastLabel") as Label).text.begins_with("Испытание начато: Сбор металлолома"),
		"HUD обновил панель и уведомление после запуска 5-го испытания")
	var ckpt_row := challenges.get_progress(&"timed_checkpoint")
	_check(ckpt_row != null and ckpt_row.time_left() > 54.0 and ckpt_row.time_left() <= 55.0,
		"Таймер испытания идёт: осталось %.2f с из 55" % (ckpt_row.time_left() if ckpt_row != null else -1.0))
	await _free_main(main)

	# F6 — отладочный запуск следующего доступного испытания.
	var fresh := _new_main(false, false, false)
	await _physics_frames(2)
	var fresh_challenges := fresh.get_node("Challenges") as ChallengeManager
	fresh_challenges._unhandled_input(_action_event("debug_start_challenge"))
	_check(fresh_challenges.get_active().size() == 1 and fresh_challenges.get_active()[0].definition.id == &"speed_control",
		"F6 (debug_start_challenge) запускает следующее доступное испытание")
	await _free_main(fresh)

	# Без активных испытаний и событий панель скрыта.
	var idle := _new_main(false, false, false)
	await _physics_frames(2)
	await _process_frames(2)
	var idle_hud := idle.get_node("HUD") as Hud
	_check(not (idle_hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"Без активных испытаний и событий панель скрыта")
	await _free_main(idle)


# --- Награды: качество, доп. условие, единый механизм, защита от дублей ---

func _check_rewards_and_duplicates() -> void:
	print("--- Награды: базовая, без нарушений, доп. условие, защита от дублей ---")
	var main := _new_main(false, false, false)
	await _physics_frames(2)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var rewards := main.get_node("RewardSystem") as RewardSystem
	var economy := main.get_node("Economy") as EconomyManager
	var inventory := main.get_node("Inventory") as ResourceInventory
	var coin_events: Array[Dictionary] = []
	var resource_events: Array[Dictionary] = []
	economy.coins_added.connect(func(amount: int, source: StringName, detail: String) -> void:
		coin_events.append({"amount": amount, "source": source, "detail": detail}))
	inventory.resource_added.connect(func(id: StringName, amount: int, source: StringName) -> void:
		resource_events.append({"id": id, "amount": amount, "source": source}))

	var speed_reward := _definition(challenges, &"speed_control").reward
	var base := rewards.grant(&"test_base", speed_reward, &"challenge", "Тест", false, false)
	_check(bool(base["granted"]) and int(base["coins"]) == 15 and int(base["resources"].size()) == 0
		and String(base["summary"]) == "+15 монет" and economy.coins == 45,
		"Базовая награда: +15 монет (баланс %d)" % economy.coins)
	var again := rewards.grant(&"test_base", speed_reward, &"challenge", "Тест", true, true)
	_check(not bool(again["granted"]) and int(again["coins"]) == 0 and economy.coins == 45 and rewards.is_granted(&"test_base"),
		"Повторная выдача по тому же ключу заблокирована (баланс %d)" % economy.coins)
	var flawless := rewards.grant(&"test_flawless", speed_reward, &"challenge", "Тест", true, false)
	_check(bool(flawless["granted"]) and int(flawless["coins"]) == 20 and economy.coins == 65,
		"Бонус за прохождение без нарушений: 15 + 5 = 20 монет (баланс %d)" % economy.coins)

	coin_events.clear()
	resource_events.clear()
	var climb_reward := _definition(challenges, &"climb").reward
	var extra := rewards.grant(&"test_extra", climb_reward, &"challenge", "Тест", false, true)
	_check(bool(extra["granted"]) and int(extra["coins"]) == 30 and int(extra["resources"].get(&"tech_components", 0)) == 1
		and economy.coins == 95 and inventory.get_amount(&"tech_components") == 1,
		"Бонус за доп. условие: 20 + 10 монет и техно-компонент ×1 (баланс %d, компоненты %d)" % [economy.coins, inventory.get_amount(&"tech_components")])
	_check(coin_events.size() == 1 and coin_events[0]["source"] == &"challenge" and int(coin_events[0]["amount"]) == 30
		and String(coin_events[0]["detail"]) == "Тест"
		and resource_events.size() == 1 and resource_events[0]["id"] == &"tech_components"
		and resource_events[0]["source"] == &"challenge" and int(resource_events[0]["amount"]) == 1,
		"Награда проходит через EconomyManager и ResourceInventory с единым источником")
	_check(String(extra["summary"]).contains("+30 монет") and String(extra["summary"]).contains("Технологические компоненты ×1"),
		"Сводка награды для HUD: '%s'" % String(extra["summary"]))
	await _free_main(main)


# --- Испытание 1: контроль скорости (диапазон, прогресс, сброс/уменьшение) ---

func _check_speed_control() -> void:
	print("--- Испытание: контроль скорости, уведомления, HUD ---")
	var main := _new_main(false, false, false)
	await _physics_frames(2)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var train := main.get_node("Train") as TrainController
	var economy := main.get_node("Economy") as EconomyManager
	var hud := main.get_node("HUD") as Hud
	var progress_events: Array[float] = []
	var completed_events: Array[Dictionary] = []
	var challenge_coins: Array[int] = []
	challenges.challenge_progressed.connect(func(p: ChallengeProgress) -> void: progress_events.append(p.progress))
	challenges.challenge_completed.connect(func(_p: ChallengeProgress, result: Dictionary) -> void: completed_events.append(result))
	economy.coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			challenge_coins.append(amount))

	_check(challenges.start_challenge(&"speed_control"), "Контроль скорости запущен")
	var p := challenges.get_progress(&"speed_control")
	_check(p != null and p.state == ChallengeProgress.State.ACTIVE and p.progress == 0.0, "Старт: прогресс 0, состояние «активно»")
	var frames := 0
	while p.state == ChallengeProgress.State.ACTIVE and frames < 1500:
		if train.speed_kmh < 27.0:
			Input.action_press("train_power")
		else:
			Input.action_release("train_power")
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(p.state == ChallengeProgress.State.COMPLETED and p.elapsed >= 8.0 and p.elapsed < 16.0,
		"Прогресс 8 с в диапазоне 20–50 км/ч засчитан: завершено за %.2f с" % p.elapsed)
	_check(progress_events.size() >= 2 and progress_events.all(func(v: float) -> bool: return v > 0.0 and v < 1.0),
		"Промежуточные уведомления о прогрессе: %d (%s)" % [progress_events.size(), progress_events])
	_check(completed_events.size() == 1 and challenge_coins == [20] and p.flawless and p.rewarded
		and p.reward_summary == "+20 монет",
		"Награда за контроль скорости: +20 монет (15 + 5 без нарушений), выдана один раз")
	var toast := hud.get_node("%ToastLabel") as Label
	await _process_frames(2)
	_check((hud.get_node("%ToastPanel") as PanelContainer).visible and toast.text.begins_with("Испытание выполнено: Контроль скорости")
		and toast.text.contains("Награда: +20 монет"),
		"HUD-уведомление о выполнении и награде: '%s'" % toast.text)
	_check(not (hud.get_node("%ChallengesPanel") as PanelContainer).visible, "Панель скрылась после завершения единственного испытания")

	# Уменьшение прогресса вне диапазона и сброс (на копиях определения).
	challenges.max_active = 5
	var base := _definition(challenges, &"speed_control")
	var decay_def := base.duplicate() as ChallengeDefinition
	decay_def.id = &"speed_decay_test"
	decay_def.required_time = 8.0
	decay_def.decay_per_second = 1.0
	decay_def.reset_on_exit = false
	challenges.definitions.append(decay_def)
	var reset_def := base.duplicate() as ChallengeDefinition
	reset_def.id = &"speed_reset_test"
	reset_def.required_time = 8.0
	reset_def.reset_on_exit = true
	challenges.definitions.append(reset_def)

	_check(challenges.start_challenge(&"speed_decay_test"), "Запущено испытание с уменьшением прогресса")
	var decay := challenges.get_progress(&"speed_decay_test")
	train._speed = 8.0
	Input.action_release("train_power")
	await _physics_frames(60)
	var before_exit := decay.progress
	_check(before_exit > 0.1 and before_exit < 0.2, "В диапазоне прогресс растёт: %.3f за 1 с" % before_exit)
	train._speed = 3.0
	await _physics_frames(30)
	_check(decay.progress < before_exit and decay.progress > 0.0,
		"Вне диапазона прогресс уменьшается, а не обнуляется: %.3f → %.3f" % [before_exit, decay.progress])
	_check(decay.violations == 1 and not decay.flawless, "Выход из диапазона учтён как нарушение (1)")
	_check(challenges.start_challenge(&"speed_reset_test"), "Запущено испытание со сбросом прогресса")
	var reset := challenges.get_progress(&"speed_reset_test")
	train._speed = 8.0
	await _physics_frames(60)
	_check(reset.progress > 0.1, "Перед сбросом прогресс накоплен: %.3f" % reset.progress)
	train._speed = 3.0
	await _physics_frames(2)
	_check(reset.progress == 0.0 and reset.violations == 1, "Вне диапазона прогресс сброшен в 0")
	await _free_main(main)


# --- Испытание 2: экономия топлива (фактический расход, без учёта пополнений) ---

func _check_fuel_economy() -> void:
	print("--- Испытание: экономия топлива (фактический расход угля) ---")
	var main := _new_main(false, false, false)
	await _physics_frames(2)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var train := main.get_node("Train") as TrainController
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var hud := main.get_node("HUD") as Hud
	_burn_total = 0
	_burn_last_coal = inventory.get_amount(&"coal")
	inventory.resource_changed.connect(_on_coal_for_burn)
	var pickup_coal_events: Array[int] = []
	inventory.resource_added.connect(func(id: StringName, amount: int, source: StringName) -> void:
		if source == &"pickup" and id == &"coal":
			pickup_coal_events.append(amount))
	var challenge_coins: Array[int] = []
	economy.coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			challenge_coins.append(amount))

	_check(challenges.start_challenge(&"fuel_economy"), "Экономия топлива запущена")
	var p := challenges.get_progress(&"fuel_economy")
	Input.action_press("train_power")
	await _physics_frames(300)
	var burned_before_refill := int(p.runtime.get("burned", 0))
	_check(burned_before_refill >= 1 and p.progress > 0.02 and p.progress < 0.2,
		"Прогресс по дистанции идёт: %.1f%%, израсходовано %d угля" % [p.progress * 100.0, burned_before_refill])
	# Пополнение угля не считается расходом.
	inventory.add(&"coal", 5, &"test")
	await _physics_frames(5)
	_check(int(p.runtime.get("burned", 0)) == burned_before_refill and _burn_total == burned_before_refill,
		"Пополнение угля не увеличивает фактический расход (%d)" % burned_before_refill)
	var frames := 0
	while p.state == ChallengeProgress.State.ACTIVE and frames < 2400:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(p.state == ChallengeProgress.State.COMPLETED and p.elapsed < 40.0,
		"Экономия топлива завершена на 250 м за %.1f с" % p.elapsed)
	var burned := int(p.runtime.get("burned", 0))
	_check(burned > 0 and burned <= 10 and _burn_total == burned,
		"Фактический расход совпадает с расходом топливной системы: %d угля (лимит 10)" % burned)
	_check(pickup_coal_events == [3], "По пути учтено только реальное пополнение из предмета (+3 угля), не расход")
	_check(challenge_coins == [15] and p.rewarded and p.reward_summary.contains("Уголь ×2"),
		"Награда за экономию: +15 монет и 2 угля ('%s')" % p.reward_summary)
	await _process_frames(2)
	_check((hud.get_node("%ToastLabel") as Label).text.contains("Награда: +15 монет, Уголь ×2"),
		"HUD-уведомление о награде за экономию: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	# Уголь: 50 старт + 3 предмет + 5 тест + 2 награда - фактический расход.
	_check(inventory.get_amount(&"coal") == 60 - burned,
		"Баланс угля сходится: 50 + 3 + 5 + 2 − %d = %d" % [burned, inventory.get_amount(&"coal")])
	await _free_main(main)

	# Провал при перерасходе угля (копия определения с лимитом 1 ед.).
	var fail_main := _new_main(false, false, false)
	await _physics_frames(2)
	var fail_challenges := fail_main.get_node("Challenges") as ChallengeManager
	var fail_train := fail_main.get_node("Train") as TrainController
	var fail_hud := fail_main.get_node("HUD") as Hud
	var fail_def := _definition(fail_challenges, &"fuel_economy").duplicate() as ChallengeDefinition
	fail_def.id = &"fuel_overburn_test"
	fail_def.required_distance = 10000.0
	fail_def.max_fuel_burn = 1
	fail_challenges.definitions.append(fail_def)
	var fail_coins: Array[int] = []
	(fail_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			fail_coins.append(amount))
	var failed_reasons: Array[String] = []
	fail_challenges.challenge_failed.connect(func(_p: ChallengeProgress, reason: String) -> void: failed_reasons.append(reason))
	_check(fail_challenges.start_challenge(&"fuel_overburn_test"), "Запущено испытание с жёстким лимитом топлива")
	var fail_p := fail_challenges.get_progress(&"fuel_overburn_test")
	Input.action_press("train_power")
	frames = 0
	while fail_p.state == ChallengeProgress.State.ACTIVE and frames < 1200:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(fail_p.state == ChallengeProgress.State.FAILED and fail_p.fail_reason.begins_with("Перерасход угля")
		and failed_reasons.size() == 1 and fail_coins.is_empty() and fail_p.progress < 1.0,
		"Перерасход топлива проваливает испытание без награды: '%s'" % fail_p.fail_reason)
	await _process_frames(2)
	_check((fail_hud.get_node("%ToastLabel") as Label).text.begins_with("Испытание провалено: Экономия топлива")
		and not (fail_hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"HUD-уведомление о провале: '%s'" % (fail_hud.get_node("%ToastLabel") as Label).text)
	await _free_main(fail_main)


# --- Испытание 3: сбор ресурсов (только реальные события сбора, без дублей) ---

func _check_collect_resources() -> void:
	print("--- Испытание: сбор ресурсов (реальные pickup-события, без дублей) ---")
	var main := _new_main(false, false, false)
	await _physics_frames(2)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var train := main.get_node("Train") as TrainController
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var hud := main.get_node("HUD") as Hud
	var pickups := main.get_node("Pickups")
	var collected_counts: Dictionary = {}
	for child in pickups.get_children():
		if child is ResourcePickup:
			var pickup_name := String(child.name)
			(child as ResourcePickup).collected.connect(func(_definition: ResourceDefinition, _amount: int) -> void:
				collected_counts[pickup_name] = int(collected_counts.get(pickup_name, 0)) + 1)
	var challenge_coins: Array[int] = []
	var completions: Array[ChallengeProgress] = []
	economy.coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			challenge_coins.append(amount))
	challenges.challenge_completed.connect(func(p: ChallengeProgress, _result: Dictionary) -> void:
		completions.append(p))

	_check(challenges.start_challenge(&"collect_resources"), "Сбор ресурсов запущен")
	var p := challenges.get_progress(&"collect_resources")
	inventory.add(&"coal", 1, &"pickup")
	await _physics_frames(3)
	_check(int(p.runtime.get("collected", 0)) == 0 and p.progress == 0.0,
		"Сбор другого ресурса (уголь) не засчитан в сбор металлолома")
	inventory.add(&"scrap_metal", 2, &"test")
	await _physics_frames(3)
	_check(int(p.runtime.get("collected", 0)) == 0 and p.progress == 0.0,
		"Добавление ресурса не из сбора (source=test) не засчитано")
	Input.action_press("train_power")
	var frames := 0
	while p.state == ChallengeProgress.State.ACTIVE and frames < 2400:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(p.state == ChallengeProgress.State.COMPLETED and int(p.runtime.get("collected", 0)) == 3 and p.progress == 1.0,
		"Собрано ровно 3 металлолома из реальных предметов, прогресс 100%% (за %.1f с)" % p.elapsed)
	_check(completions.size() == 1 and challenge_coins == [15] and p.rewarded
		and p.reward_summary == "+15 монет, Запасные части ×1",
		"Награда за сбор: +15 монет и 1 запчасть, один раз ('%s')" % p.reward_summary)
	_check(int(collected_counts.get("PickupStartScrap", 0)) == 1 and int(collected_counts.get("PickupStraightScrap", 0)) == 1,
		"Каждый предмет (1 + 2 металлолома) собран по одному разу")
	_check(inventory.get_amount(&"scrap_metal") == 5 and inventory.get_amount(&"spare_parts") == 2,
		"Инвентарь: металлолом 5 (3 сбора + 2 тест), запчасти 2 (1 сбор + 1 награда)")
	await _process_frames(2)
	_check((hud.get_node("%ToastLabel") as Label).text == "Испытание выполнено: Сбор металлолома · Награда: +15 монет, Запасные части ×1",
		"HUD-уведомление о сборе: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	# После выполнения новые сборы не дают повторной награды.
	inventory.add(&"scrap_metal", 1, &"pickup")
	await _physics_frames(5)
	_check(completions.size() == 1 and challenge_coins == [15] and int(p.runtime.get("collected", 0)) == 3
		and challenges.get_state(&"collect_resources") == ChallengeProgress.State.COMPLETED,
		"После выполнения повторный учёт и выдача награды не происходят")
	await _free_main(main)


# --- Испытание 4: преодоление подъёма (фактическое прохождение + бонус) ---

func _check_climb() -> void:
	print("--- Испытание: преодоление подъёма (фактическое прохождение, бонусы) ---")
	var main := _new_main(false, false, false)
	await _physics_frames(2)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var train := main.get_node("Train") as TrainController
	var network := main.get_node("TestNetwork") as TrackNetwork
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var hud := main.get_node("HUD") as Hud
	var challenge_coins: Array[int] = []
	var tech_events: Array[int] = []
	economy.coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			challenge_coins.append(amount))
	inventory.resource_added.connect(func(id: StringName, amount: int, source: StringName) -> void:
		if source == &"challenge" and id == &"tech_components":
			tech_events.append(amount))

	_check(challenges.start_challenge(&"climb"), "Преодоление подъёма запущено")
	var p := challenges.get_progress(&"climb")
	# Близость/нахождение после подъёма без прохождения не засчитывается.
	train._segment = network.get_segment(&"right_turn")
	train._segment_distance = 0.0
	train._speed = 0.0
	train._apply_transform()
	await _physics_frames(8)
	_check(p.state == ChallengeProgress.State.ACTIVE and p.progress == 0.0 and not bool(p.runtime.get("entered", false)),
		"Нахождение после подъёма (без прохождения) не завершает испытание")

	var climb_seg := network.get_segment(&"climb")
	var before_seg := network.get_segment(&"straight_after_left")
	train._segment = before_seg
	train._segment_distance = before_seg.get_length() - 2.0
	train._speed = 8.0
	train._apply_transform()
	Input.action_press("train_power")
	var max_progress := 0.0
	var saw_mid := false
	var frames := 0
	while p.state == ChallengeProgress.State.ACTIVE and frames < 1500:
		await physics_frame
		frames += 1
		max_progress = maxf(max_progress, p.progress)
		if p.progress > 0.2 and p.progress < 0.95:
			saw_mid = true
	Input.action_release("train_power")
	_check(saw_mid and max_progress <= 1.0, "Прогресс подъёма растёт по мере движения: до %.2f" % max_progress)
	_check(p.state == ChallengeProgress.State.COMPLETED and p.elapsed < 20.0 and p.extra_achieved and p.flawless
		and challenge_coins == [30] and tech_events == [1],
		"Подъём пройден от начала до конца: +30 монет и техно-компонент за отсутствие перегрева")
	await _process_frames(2)
	_check((hud.get_node("%ToastLabel") as Label).text.contains("Испытание выполнено: Преодоление подъёма")
		and (hud.get_node("%ToastLabel") as Label).text.contains("Технологические компоненты ×1"),
		"HUD-уведомление о подъёме: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	await _free_main(main)

	# Вход в середину подъёма не считается началом прохождения.
	var mid_main := _new_main(false, false, false)
	await _physics_frames(2)
	var mid_challenges := mid_main.get_node("Challenges") as ChallengeManager
	var mid_train := mid_main.get_node("Train") as TrainController
	var mid_net := mid_main.get_node("TestNetwork") as TrackNetwork
	mid_challenges.start_challenge(&"climb")
	var mid_p := mid_challenges.get_progress(&"climb")
	var mid_climb := mid_net.get_segment(&"climb")
	mid_train._segment = mid_climb
	mid_train._segment_distance = 50.0
	mid_train._speed = 8.0
	mid_train._apply_transform()
	Input.action_press("train_power")
	frames = 0
	while mid_train.current_segment == mid_climb and frames < 900:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(mid_train.current_segment.segment_id == &"right_turn" and mid_p.state == ChallengeProgress.State.ACTIVE
		and mid_p.progress == 0.0,
		"Проезд только второй половины подъёма (вход в середину) не засчитан")
	await _free_main(mid_main)

	# Большой шаг кадра не должен пропускать вход на подъём (порог растёт со скоростью).
	var lag_main := _new_main(false, false, false)
	await _physics_frames(2)
	var lag_challenges := lag_main.get_node("Challenges") as ChallengeManager
	var lag_train := lag_main.get_node("Train") as TrainController
	var lag_net := lag_main.get_node("TestNetwork") as TrackNetwork
	lag_challenges.start_challenge(&"climb")
	var lag_p := lag_challenges.get_progress(&"climb")
	var lag_before := lag_net.get_segment(&"straight_after_left")
	lag_train._segment = lag_before
	lag_train._segment_distance = lag_before.get_length() - 1.0
	lag_train._speed = 0.5
	lag_train._apply_transform()
	await physics_frame
	lag_challenges.set_physics_process(false)
	lag_train._segment = lag_net.get_segment(&"climb")
	lag_train._segment_distance = 2.5
	lag_train._speed = 16.0
	lag_train._apply_transform()
	lag_challenges._physics_process(0.25)
	_check(lag_p.state == ChallengeProgress.State.ACTIVE and bool(lag_p.runtime.get("entered", false))
		and lag_p.progress > 0.0,
		"Вход на подъём засчитан при большом шаге кадра (2,5 м за кадр)")
	await _free_main(lag_main)

	# Перегрев лишает бонуса за дополнительное условие (остаётся базовая награда).
	var hot_main := _new_main(false, false, false)
	await _physics_frames(2)
	var hot_challenges := hot_main.get_node("Challenges") as ChallengeManager
	var hot_train := hot_main.get_node("Train") as TrainController
	var hot_net := hot_main.get_node("TestNetwork") as TrackNetwork
	var hot_coins: Array[int] = []
	(hot_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			hot_coins.append(amount))
	var hot_def := _definition(hot_challenges, &"climb").duplicate() as ChallengeDefinition
	hot_def.id = &"climb_hot_test"
	hot_challenges.definitions.append(hot_def)
	hot_train.engine._temperature = hot_train.engine.max_temperature
	_check(hot_challenges.start_challenge(&"climb_hot_test"), "Запущен подъём с перегретым двигателем")
	var hot_p := hot_challenges.get_progress(&"climb_hot_test")
	var hot_before := hot_net.get_segment(&"straight_after_left")
	hot_train._segment = hot_before
	hot_train._segment_distance = hot_before.get_length() - 2.0
	hot_train._speed = 8.0
	hot_train._apply_transform()
	Input.action_press("train_power")
	frames = 0
	while hot_p.state == ChallengeProgress.State.ACTIVE and frames < 1500:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(hot_p.state == ChallengeProgress.State.COMPLETED and not hot_p.extra_achieved and hot_coins == [20]
		and hot_p.reward_summary == "+20 монет",
		"Перегрев отменяет бонус доп. условия: только +20 монет ('%s')" % hot_p.reward_summary)
	await _free_main(hot_main)


# --- Испытание 5: аккуратное вождение (провал при превышении / штраф) ---

func _check_careful_driving() -> void:
	print("--- Испытание: аккуратное вождение (провал при превышении, штраф качеству) ---")
	# Вариант по умолчанию: превышение — провал.
	var fail_main := _new_main(false, false, false)
	await _physics_frames(2)
	var fail_challenges := fail_main.get_node("Challenges") as ChallengeManager
	var fail_train := fail_main.get_node("Train") as TrainController
	var fail_net := fail_main.get_node("TestNetwork") as TrackNetwork
	var fail_hud := fail_main.get_node("HUD") as Hud
	var fail_coins: Array[int] = []
	(fail_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			fail_coins.append(amount))
	var fail_reasons: Array[String] = []
	fail_challenges.challenge_failed.connect(func(_p: ChallengeProgress, reason: String) -> void: fail_reasons.append(reason))
	fail_challenges.start_challenge(&"careful_driving")
	var fail_p := fail_challenges.get_progress(&"careful_driving")
	var before := fail_net.get_segment(&"straight_after_left")
	fail_train._segment = before
	fail_train._segment_distance = before.get_length() - 1.0
	fail_train._speed = 14.0
	fail_train._apply_transform()
	Input.action_press("train_power")
	var frames := 0
	while fail_p.state == ChallengeProgress.State.ACTIVE and frames < 180:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(fail_p.state == ChallengeProgress.State.FAILED and fail_p.fail_reason.begins_with("Превышение скорости")
		and fail_reasons.size() == 1 and fail_coins.is_empty(),
		"Превышение 45 км/ч на участке проваливает испытание без награды: '%s'" % fail_p.fail_reason)
	await _process_frames(2)
	_check((fail_hud.get_node("%ToastLabel") as Label).text.begins_with("Испытание провалено: Аккуратное вождение")
		and not (fail_hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"HUD-уведомление о провале аккуратного вождения: '%s'" % (fail_hud.get_node("%ToastLabel") as Label).text)
	await _free_main(fail_main)

	# Вариант fail_on_violation = false: нарушение — штраф (без бонуса), но не провал.
	var penalty_main := _new_main(false, false, false)
	await _physics_frames(2)
	var pen_challenges := penalty_main.get_node("Challenges") as ChallengeManager
	var pen_train := penalty_main.get_node("Train") as TrainController
	var pen_net := penalty_main.get_node("TestNetwork") as TrackNetwork
	var pen_hud := penalty_main.get_node("HUD") as Hud
	var pen_coins: Array[int] = []
	(penalty_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			pen_coins.append(amount))
	var pen_def := _definition(pen_challenges, &"careful_driving").duplicate() as ChallengeDefinition
	pen_def.id = &"careful_penalty_test"
	pen_def.fail_on_violation = false
	pen_challenges.definitions.append(pen_def)
	_check(pen_challenges.start_challenge(&"careful_penalty_test"), "Запущено испытание со штрафом вместо провала")
	var pen_p := pen_challenges.get_progress(&"careful_penalty_test")
	var pen_before := pen_net.get_segment(&"straight_after_left")
	pen_train._segment = pen_before
	pen_train._segment_distance = pen_before.get_length() - 1.0
	pen_train._speed = 14.0
	pen_train._apply_transform()
	Input.action_press("train_power")
	frames = 0
	while pen_p.violations == 0 and frames < 180:
		await physics_frame
		frames += 1
	_check(pen_p.state == ChallengeProgress.State.ACTIVE and pen_p.violations == 1 and not pen_p.flawless,
		"При fail_on_violation = false превышение засчитано как нарушение, испытание продолжается")
	await _process_frames(2)
	var pen_title_ok := false
	for row in (pen_hud.get_node("%ChallengesList") as VBoxContainer).get_children():
		var title := (row.get_child(0) as Label).text
		if title.begins_with("Аккуратное вождение") and title.contains("нарушений: 1"):
			pen_title_ok = true
	_check(pen_title_ok, "HUD показывает состояние «нарушений: 1»")
	frames = 0
	while pen_p.state == ChallengeProgress.State.ACTIVE and frames < 1200:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(pen_p.state == ChallengeProgress.State.COMPLETED and pen_p.violations == 1 and not pen_p.flawless
		and pen_coins == [20] and pen_p.reward_summary == "+20 монет",
		"С нарушением участок завершён, но без бонуса «без нарушений»: +20 монет")
	await _free_main(penalty_main)

	# Чистое прохождение: без нарушений, с бонусом.
	var clean_main := _new_main(false, false, false)
	await _physics_frames(2)
	var clean_challenges := clean_main.get_node("Challenges") as ChallengeManager
	var clean_train := clean_main.get_node("Train") as TrainController
	var clean_net := clean_main.get_node("TestNetwork") as TrackNetwork
	var clean_hud := clean_main.get_node("HUD") as Hud
	var clean_coins: Array[int] = []
	(clean_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			clean_coins.append(amount))
	clean_challenges.start_challenge(&"careful_driving")
	var clean_p := clean_challenges.get_progress(&"careful_driving")
	var clean_before := clean_net.get_segment(&"straight_after_left")
	clean_train._segment = clean_before
	clean_train._segment_distance = clean_before.get_length() - 2.0
	clean_train._speed = 8.0
	clean_train._apply_transform()
	frames = 0
	var saw_progress := false
	while clean_p.state == ChallengeProgress.State.ACTIVE and frames < 1800:
		if clean_train.speed_kmh < 36.0:
			Input.action_press("train_power")
		else:
			Input.action_release("train_power")
		await physics_frame
		frames += 1
		if clean_p.progress > 0.1 and clean_p.progress < 0.95:
			saw_progress = true
	Input.action_release("train_power")
	_check(saw_progress, "Прогресс участка аккуратного вождения отслеживается по зоне")
	_check(clean_p.state == ChallengeProgress.State.COMPLETED and clean_p.violations == 0 and clean_p.flawless
		and clean_coins == [25] and clean_p.reward_summary == "+25 монет",
		"Чистое прохождение участка: +25 монет (20 + 5 без нарушений)")
	await _process_frames(2)
	_check((clean_hud.get_node("%ToastLabel") as Label).text == "Испытание выполнено: Аккуратное вождение · Награда: +25 монет",
		"HUD-уведомление об аккуратном вождении: '%s'" % (clean_hud.get_node("%ToastLabel") as Label).text)
	await _free_main(clean_main)


# --- Испытание 6: скоростной заезд (контрольная точка за время, бонус за запас) ---

func _check_timed_checkpoint() -> void:
	print("--- Испытание: скоростной заезд (контрольная точка, таймер, бонус) ---")
	var main := _new_main(false, false, false)
	await _physics_frames(2)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var train := main.get_node("Train") as TrainController
	var network := main.get_node("TestNetwork") as TrackNetwork
	var economy := main.get_node("Economy") as EconomyManager
	var hud := main.get_node("HUD") as Hud
	var coins: Array[int] = []
	economy.coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			coins.append(amount))
	var progressed_values: Array[float] = []
	challenges.challenge_progressed.connect(func(p: ChallengeProgress) -> void: progressed_values.append(p.progress))
	var before := network.get_segment(&"straight_after_left")
	train._segment = before
	train._segment_distance = before.get_length() - 2.0
	train._speed = 8.0
	train._apply_transform()

	_check(challenges.start_challenge(&"timed_checkpoint"), "Скоростной заезд запущен")
	var p := challenges.get_progress(&"timed_checkpoint")
	Input.action_press("train_power")
	var frames := 0
	while p.state == ChallengeProgress.State.ACTIVE and frames < 2400:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(p.state == ChallengeProgress.State.COMPLETED and train.current_segment.segment_id == &"climb"
		and train.segment_distance >= 70.0 and p.elapsed < 46.75,
		"Контрольная точка (climb, 70 м) достигнута за %.2f с (лимит 55 с)" % p.elapsed)
	_check(p.progress == 1.0 and progressed_values.size() >= 2
		and progressed_values.all(func(v: float) -> bool: return v >= 0.0 and v <= 1.0),
		"Прогресс заезда отслеживался промежуточно (%d уведомлений)" % progressed_values.size())
	_check(p.extra_achieved and p.flawless and p.rewarded and coins == [30] and p.reward_summary == "+30 монет",
		"Бонус «успеть за 85%% времени» выдан: 20 + 10 = 30 монет ('%s')" % p.reward_summary)
	await _process_frames(2)
	_check((hud.get_node("%ToastLabel") as Label).text == "Испытание выполнено: Скоростной заезд · Награда: +30 монет",
		"HUD-уведомление о заезде: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	await _free_main(main)

	# Провал по таймеру: поезд стоит, 55 с истекают.
	var slow_main := _new_main(false, false, false)
	await _physics_frames(2)
	var slow_challenges := slow_main.get_node("Challenges") as ChallengeManager
	var slow_economy := slow_main.get_node("Economy") as EconomyManager
	var slow_hud := slow_main.get_node("HUD") as Hud
	var slow_coins: Array[int] = []
	slow_economy.coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge":
			slow_coins.append(amount))
	var fail_reasons: Array[String] = []
	slow_challenges.challenge_failed.connect(func(_p: ChallengeProgress, reason: String) -> void: fail_reasons.append(reason))
	slow_challenges.start_challenge(&"timed_checkpoint")
	var slow_p := slow_challenges.get_progress(&"timed_checkpoint")
	frames = 0
	while slow_p.state == ChallengeProgress.State.ACTIVE and frames < 4000:
		await physics_frame
		frames += 1
	_check(slow_p.state == ChallengeProgress.State.FAILED and slow_p.elapsed >= 54.99 and slow_p.elapsed < 56.0
		and slow_p.fail_reason == "Время вышло" and fail_reasons == ["Время вышло"],
		"По истечении 55 с испытание провалено по таймеру (%.2f с)" % slow_p.elapsed)
	_check(slow_p.progress < 1.0 and slow_coins.is_empty() and not slow_p.rewarded
		and slow_challenges.get_state(&"timed_checkpoint") == ChallengeProgress.State.FAILED,
		"Провал по таймеру не даёт награды, состояние «провалено»")
	_check(slow_challenges.get_available().has(slow_challenges.find_definition(&"speed_control"))
		and not slow_challenges.get_available().has(slow_challenges.find_definition(&"timed_checkpoint")),
		"Проваленное испытание недоступно для повторного запуска")
	await _process_frames(2)
	_check((slow_hud.get_node("%ToastLabel") as Label).text == "Испытание провалено: Скоростной заезд — Время вышло"
		and not (slow_hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"HUD-уведомление о провале по таймеру: '%s'" % (slow_hud.get_node("%ToastLabel") as Label).text)
	await _free_main(slow_main)


# --- События: обнаружение ресурсов и заброшенный груз ---

func _check_events_pickups() -> void:
	print("--- События: обнаружение ресурсов, заброшенный груз, HUD, награды ---")
	var main := _new_main(false, true, false)
	await _physics_frames(2)
	var events := main.get_node("Events") as EventManager
	var train := main.get_node("Train") as TrainController
	var network := main.get_node("TestNetwork") as TrackNetwork
	var inventory := main.get_node("Inventory") as ResourceInventory
	var economy := main.get_node("Economy") as EconomyManager
	var pickups := main.get_node("Pickups")
	var hud := main.get_node("HUD") as Hud
	var started: Array[EventDefinition] = []
	var finished: Array[Dictionary] = []
	var coin_events: Array[Dictionary] = []
	var resource_events: Array[Dictionary] = []
	events.event_started.connect(func(def: EventDefinition, _detail: String) -> void: started.append(def))
	events.event_finished.connect(func(def: EventDefinition, success: bool, message: String) -> void:
		finished.append({"id": def.id, "success": success, "message": message}))
	economy.coins_added.connect(func(amount: int, source: StringName, detail: String) -> void:
		coin_events.append({"amount": amount, "source": source, "detail": detail}))
	inventory.resource_added.connect(func(id: StringName, amount: int, source: StringName) -> void:
		resource_events.append({"id": id, "amount": amount, "source": source}))
	_check(not events.is_active() and not (main.get_node("HUD").get_node("%ChallengesPanel") as PanelContainer).visible,
		"До генерации события нет активного события")

	# 1. Обнаружение ресурсов: тайник появляется впереди, не двигает и не разгоняет поезд.
	var pos_before := train.global_position
	var speed_before := train.speed_kmh
	_check(events.trigger_event(&"resource_discovery"), "Событие «Обнаружение ресурсов» запущено принудительно")
	var coin_base := economy.coins
	await _physics_frames(4)
	_check(train.global_position.is_equal_approx(pos_before) and is_equal_approx(train.speed_kmh, speed_before),
		"Запуск события не телепортирует поезд и не меняет скорость")
	_check(events.is_active() and events.get_active_definition().id == &"resource_discovery"
		and started.size() == 1 and started[0].id == &"resource_discovery",
		"Активное событие и сигнал старта: '%s'" % events.get_active_definition().title)
	_check(events.get_active_detail().contains("Тайник") and events.get_active_detail().contains("×2")
		and events.get_active_detail().contains("Металлолом"),
		"Описание активного события для HUD: '%s'" % events.get_active_detail())
	var event_pickups: Array[Node] = []
	for child in pickups.get_children():
		if child is ResourcePickup and String(child.name).begins_with("EventPickup_"):
			event_pickups.append(child)
	_check(event_pickups.size() == 1, "Создан один временный тайник в Pickups")
	var event_pickup := event_pickups[0] as ResourcePickup if event_pickups.size() == 1 else null
	var pickup_collected: Array[Dictionary] = []
	if event_pickup != null:
		event_pickup.collected.connect(func(def: ResourceDefinition, amount: int) -> void:
			pickup_collected.append({"id": def.id, "amount": amount}))
	_check(event_pickup != null and event_pickup.get_resource_id() == &"scrap_metal" and event_pickup.amount == 2
		and event_pickup.segment_id == &"start" and event_pickup.distance_along > train.segment_distance,
		"Тайник: 2 металлолома на текущем маршруте впереди (%.1f м против %.1f м)" % [event_pickup.distance_along if event_pickup != null else -1.0, train.segment_distance])
	await _process_frames(2)
	_check((hud.get_node("%ChallengesPanel") as PanelContainer).visible and (hud.get_node("%EventLabel") as Label).visible
		and (hud.get_node("%EventLabel") as Label).text.begins_with("Событие: Обнаружение ресурсов"),
		"HUD показывает строку активного события: '%s'" % (hud.get_node("%EventLabel") as Label).text)
	_check((hud.get_node("%ToastLabel") as Label).text.begins_with("Событие: Обнаружение ресурсов — Тайник"),
		"HUD-уведомление о старте события: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	_check(not events.trigger_event(&"abandoned_cargo") and events.get_active_definition().id == &"resource_discovery",
		"Второе событие не запускается, пока активно первое")

	Input.action_press("train_power")
	var frames := 0
	while finished.is_empty() and frames < 900:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(finished.size() == 1 and finished[0]["id"] == &"resource_discovery" and bool(finished[0]["success"])
		and String(finished[0]["message"]).begins_with("Тайник найден") and String(finished[0]["message"]).contains("+8 монет"),
		"Тайник собран по пути: событие завершено успешно ('%s')" % (String(finished[0]["message"]) if finished.size() == 1 else ""))
	var event_coins: Array = coin_events.filter(func(e: Dictionary) -> bool: return e["source"] == &"event")
	_check(not events.is_active() and event_coins.size() == 1 and int(event_coins[0]["amount"]) == 8
		and economy.coins >= coin_base + 8 and pickup_collected == [{"id": &"scrap_metal", "amount": 2}],
		"Награда события: +8 монет через EconomyManager; тайник собран один раз (+2 металлолома через pickup)")
	await _process_frames(3)
	var leftover := false
	for child in pickups.get_children():
		if child is ResourcePickup and String(child.name).begins_with("EventPickup_"):
			leftover = true
	_check(not leftover and not (hud.get_node("%EventLabel") as Label).visible
		and not (hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"После сбора тайник удалён, HUD скрыл событие")
	_check((hud.get_node("%ToastLabel") as Label).text.begins_with("Событие выполнено: Обнаружение ресурсов"),
		"HUD-уведомление о завершении события: '%s'" % (hud.get_node("%ToastLabel") as Label).text)

	# 2. Заброшенный груз: маркер впереди, успех при приближении на радиус.
	started.clear()
	finished.clear()
	coin_events.clear()
	resource_events.clear()
	train._segment = network.get_segment(&"start")
	train._segment_distance = 8.0
	train._speed = 0.0
	train._apply_transform()
	_check(events.trigger_event(&"abandoned_cargo"), "Событие «Заброшенный груз» запущено")
	var cargo: Node3D = null
	for child in pickups.get_children():
		if child is MeshInstance3D and String(child.name).begins_with("EventCargo_"):
			cargo = child
	_check(cargo != null and cargo.global_position.distance_to(train.global_position) > 20.0,
		"Маркер груза создан впереди по маршруту (%.1f м)" % (cargo.global_position.distance_to(train.global_position) if cargo != null else -1.0))
	await _process_frames(2)
	_check((hud.get_node("%EventLabel") as Label).text.contains("Заброшенный груз")
		and (hud.get_node("%EventLabel") as Label).text.contains("До груза:"),
		"HUD показывает расстояние до груза: '%s'" % (hud.get_node("%EventLabel") as Label).text)
	coin_base = economy.coins
	var parts_base := inventory.get_amount(&"spare_parts")
	Input.action_press("train_power")
	frames = 0
	while finished.is_empty() and frames < 900:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(finished.size() == 1 and finished[0]["id"] == &"abandoned_cargo" and bool(finished[0]["success"])
		and String(finished[0]["message"]).begins_with("Груз найден"),
		"Заброшенный груз найден по пути ('%s')" % (String(finished[0]["message"]) if finished.size() == 1 else ""))
	var cargo_coins: Array = coin_events.filter(func(e: Dictionary) -> bool: return e["source"] == &"event")
	var cargo_resources: Array = resource_events.filter(func(e: Dictionary) -> bool: return e["source"] == &"event")
	var cargo_scrap := 0
	var cargo_parts := 0
	for entry in cargo_resources:
		if entry["id"] == &"scrap_metal":
			cargo_scrap += int(entry["amount"])
		elif entry["id"] == &"spare_parts":
			cargo_parts += int(entry["amount"])
	_check(cargo_coins.size() == 1 and int(cargo_coins[0]["amount"]) == 5 and cargo_resources.size() == 2
		and cargo_scrap == 2 and cargo_parts == 1 and economy.coins >= coin_base + 5
		and inventory.get_amount(&"spare_parts") >= parts_base + 1,
		"Награда за груз выдана один раз через общий механизм: +5 монет, +2 металлолома, +1 запчасть")
	await _process_frames(3)
	_check(not is_instance_valid(cargo) or cargo.is_queued_for_deletion(), "Маркер груза удалён после завершения")

	# 3. Ошибочные конфигурации альтернативного маршрута отклоняются.
	var alt := events.definitions[4] as EventDefinition
	var fake := alt.duplicate() as EventDefinition
	fake.id = &"alt_fake_test"
	fake.alternative_branch_id = &"no_such_branch"
	events.definitions.append(fake)
	_check(not events.trigger_event(&"alt_fake_test") and not events.is_active(),
		"Событие с фиктивной веткой (нет в TrackNetwork) не запускается")
	train._segment = network.get_segment(&"end_left")
	train._segment_distance = 0.0
	train._speed = 0.0
	train._apply_transform()
	await _physics_frames(2)
	_check(not events.trigger_event(&"alternative_route") and not events.is_active(),
		"Альтернативный маршрут не запускается, когда развилка уже позади/недостижима")
	await _free_main(main)


# --- События: временное испытание и временное ограничение скорости ---

func _check_events_temporary_and_limit() -> void:
	print("--- События: временное испытание (успех/таймаут), ограничение скорости ---")
	# 1. Временное испытание выполнено: награда только от испытания, без дублей.
	var main := _new_main(false, true, false)
	await _physics_frames(2)
	var events := main.get_node("Events") as EventManager
	var challenges := main.get_node("Challenges") as ChallengeManager
	var train := main.get_node("Train") as TrainController
	var economy := main.get_node("Economy") as EconomyManager
	var hud := main.get_node("HUD") as Hud
	events.max_event_duration = 1.0
	var finished: Array[Dictionary] = []
	events.event_finished.connect(func(def: EventDefinition, success: bool, message: String) -> void:
		finished.append({"id": def.id, "success": success, "message": message}))
	var coin_events: Array[Dictionary] = []
	economy.coins_added.connect(func(amount: int, source: StringName, detail: String) -> void:
		coin_events.append({"amount": amount, "source": source, "detail": detail}))
	_check(events.trigger_event(&"temporary_challenge"), "Событие «Временное испытание» запущено")
	_check(challenges.get_active().size() == 1 and events.is_active()
		and events.get_active_detail().begins_with("Временное испытание: Тихий ход"),
		"Событие запустило временное испытание: '%s'" % events.get_active_detail())
	var temp := challenges.get_active()[0] if challenges.get_active().size() == 1 else null
	_check(temp != null and temp.is_temporary and temp.definition.id == &"temp_slow_down"
		and temp.state == ChallengeProgress.State.ACTIVE and temp.time_left() > 0.0 and temp.time_left() <= 30.0,
		"Временное испытание имеет таймер (%.1f с) и не попадает в постоянные статусы" % (temp.time_left() if temp != null else -1.0))
	_check(challenges.get_state(&"temp_slow_down") == ChallengeProgress.State.AVAILABLE,
		"Временное испытание не занимает статус постоянного испытания")
	await _process_frames(2)
	var list := hud.get_node("%ChallengesList") as VBoxContainer
	_check((hud.get_node("%ChallengesPanel") as PanelContainer).visible and list.get_child_count() == 1
		and ((list.get_child(0).get_child(0) as Label).text.begins_with("Тихий ход"))
		and (hud.get_node("%EventLabel") as Label).text.begins_with("Событие: Временное испытание"),
		"HUD показывает и событие, и временное испытание")
	_check((hud.get_node("%ToastLabel") as Label).text.begins_with("Событие: Временное испытание"),
		"HUD-уведомление о старте события: '%s'" % (hud.get_node("%ToastLabel") as Label).text)

	coin_events.clear()
	var frames := 0
	while temp != null and temp.state == ChallengeProgress.State.ACTIVE and frames < 2400:
		if train.speed_kmh < 22.0:
			Input.action_press("train_power")
		else:
			Input.action_release("train_power")
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(temp != null and temp.state == ChallengeProgress.State.COMPLETED and temp.rewarded
		and temp.reward_summary == "+12 монет" and temp.elapsed < 25.0,
		"Временное испытание выполнено за %.1f с в пределах 30 с (дольше max_event_duration = 1 с)" % (temp.elapsed if temp != null else -1.0))
	var challenge_coins: Array = coin_events.filter(func(e: Dictionary) -> bool: return e["source"] == &"challenge")
	var event_coins: Array = coin_events.filter(func(e: Dictionary) -> bool: return e["source"] == &"event")
	_check(challenge_coins.size() == 1 and int(challenge_coins[0]["amount"]) == 12 and event_coins.is_empty(),
		"Награда за временное испытание +12 монет выдана один раз (источник challenge, без повтора от события)")
	_check(finished.size() == 1 and finished[0]["id"] == &"temporary_challenge" and bool(finished[0]["success"])
		and String(finished[0]["message"]) == "Испытание выполнено · Награда: +12 монет" and not events.is_active(),
		"Событие завершено успешно вместе с временным испытанием ('%s')" % (String(finished[0]["message"]) if finished.size() == 1 else ""))
	_check(challenges.get_active().is_empty(), "После временного испытания активных испытаний не осталось")
	await _process_frames(2)
	_check(not (hud.get_node("%ChallengesPanel") as PanelContainer).visible
		and (hud.get_node("%ToastLabel") as Label).text == "Событие выполнено: Временное испытание — Испытание выполнено · Награда: +12 монет",
		"HUD после события: панель скрыта, уведомление '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	await _free_main(main)

	# 2. Временное испытание провалено по таймауту: награды нет, событие завершено с ошибкой.
	var fail_main := _new_main(false, true, false)
	await _physics_frames(2)
	var fail_events := fail_main.get_node("Events") as EventManager
	var fail_challenges := fail_main.get_node("Challenges") as ChallengeManager
	var fail_hud := fail_main.get_node("HUD") as Hud
	fail_events.max_event_duration = 2.0
	var fail_finished: Array[Dictionary] = []
	fail_events.event_finished.connect(func(def: EventDefinition, success: bool, message: String) -> void:
		fail_finished.append({"id": def.id, "success": success, "message": message}))
	var fail_coins: Array[int] = []
	(fail_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"challenge" or source == &"event":
			fail_coins.append(amount))
	_check(fail_events.trigger_event(&"temporary_challenge"), "Временное испытание запущено для проверки таймаута")
	var fail_progress := fail_challenges.get_active()[0]
	await _physics_frames(180)
	_check(fail_events.is_active() and fail_progress.state == ChallengeProgress.State.ACTIVE,
		"Временное испытание не обрывается по max_event_duration (2 с), идёт свой таймер 30 с")
	frames = 0
	while fail_progress.state == ChallengeProgress.State.ACTIVE and frames < 2400:
		await physics_frame
		frames += 1
	_check(fail_progress.state == ChallengeProgress.State.FAILED and fail_progress.fail_reason == "Время вышло"
		and fail_progress.elapsed >= 29.99 and fail_progress.elapsed < 31.0,
		"Временное испытание провалено через 30 с: '%s'" % fail_progress.fail_reason)
	_check(fail_finished.size() == 1 and not bool(fail_finished[0]["success"])
		and String(fail_finished[0]["message"]) == "Испытание провалено: Время вышло"
		and fail_coins.is_empty() and not fail_events.is_active(),
		"Провал временного испытания завершает событие без награды ('%s')" % (String(fail_finished[0]["message"]) if fail_finished.size() == 1 else ""))
	await _process_frames(2)
	_check((fail_hud.get_node("%ToastLabel") as Label).text.begins_with("Событие завершено: Временное испытание")
		and not (fail_hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"HUD-уведомление о провале временного испытания: '%s'" % (fail_hud.get_node("%ToastLabel") as Label).text)
	await _free_main(fail_main)

	# 3. Ограничение скорости: нарушение — провал события без награды.
	var over_main := _new_main(false, true, false)
	await _physics_frames(2)
	var over_events := over_main.get_node("Events") as EventManager
	var over_train := over_main.get_node("Train") as TrainController
	var over_net := over_main.get_node("TestNetwork") as TrackNetwork
	var over_hud := over_main.get_node("HUD") as Hud
	var over_finished: Array[Dictionary] = []
	over_events.event_finished.connect(func(def: EventDefinition, success: bool, message: String) -> void:
		over_finished.append({"id": def.id, "success": success, "message": message}))
	var over_coins: Array[int] = []
	(over_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"event":
			over_coins.append(amount))
	over_train._segment = over_net.get_segment(&"start")
	over_train._segment_distance = 8.0
	over_train._speed = 12.0
	over_train._apply_transform()
	_check(over_events.trigger_event(&"speed_limit"), "Событие «Ограничение скорости» запущено")
	_check(over_events.get_active_detail() == "Ограничение 30 км/ч впереди" and is_equal_approx(over_train.speed_mps, 12.0)
		and is_equal_approx(over_train.max_speed_kmh, 60.0),
		"Ограничение не меняет скорость и max_speed_kmh поезда: '%s'" % over_events.get_active_detail())
	await _physics_frames(2)
	_check((over_hud.get_node("%EventLabel") as Label).text == "Событие: Временное ограничение скорости — Ограничение 30 км/ч через 15 м",
		"HUD показывает зону ограничения впереди: '%s'" % (over_hud.get_node("%EventLabel") as Label).text)
	Input.action_press("train_power")
	frames = 0
	while over_finished.is_empty() and frames < 600:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(over_finished.size() == 1 and over_finished[0]["id"] == &"speed_limit" and not bool(over_finished[0]["success"])
		and String(over_finished[0]["message"]).begins_with("Ограничение 30 км/ч нарушено")
		and over_coins.is_empty() and not over_events.is_active() and is_equal_approx(over_train.max_speed_kmh, 60.0),
		"Превышение в зоне ограничения завершает событие без награды ('%s')" % (String(over_finished[0]["message"]) if over_finished.size() == 1 else ""))
	await _free_main(over_main)

	# 4. Ограничение скорости соблюдено: успех и награда один раз.
	var ok_main := _new_main(false, true, false)
	await _physics_frames(2)
	var ok_events := ok_main.get_node("Events") as EventManager
	var ok_train := ok_main.get_node("Train") as TrainController
	var ok_net := ok_main.get_node("TestNetwork") as TrackNetwork
	var ok_hud := ok_main.get_node("HUD") as Hud
	var ok_finished: Array[Dictionary] = []
	ok_events.event_finished.connect(func(def: EventDefinition, success: bool, message: String) -> void:
		ok_finished.append({"id": def.id, "success": success, "message": message}))
	var ok_coins: Array[Dictionary] = []
	(ok_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, detail: String) -> void:
		if source == &"event":
			ok_coins.append({"amount": amount, "detail": detail}))
	ok_train._segment = ok_net.get_segment(&"start")
	ok_train._segment_distance = 8.0
	ok_train._speed = 0.0
	ok_train._apply_transform()
	_check(ok_events.trigger_event(&"speed_limit"), "Событие «Ограничение скорости» запущено для успешного прохождения")
	var saw_zone := false
	frames = 0
	while ok_finished.is_empty() and frames < 1800:
		if ok_train.speed_kmh < 20.0:
			Input.action_press("train_power")
		else:
			Input.action_release("train_power")
		await physics_frame
		frames += 1
		if ok_events.is_active() and ok_events.get_active_detail().begins_with("Ограничение 30 км/ч · до конца участка"):
			saw_zone = true
	Input.action_release("train_power")
	_check(saw_zone, "Внутри зоны HUD показывает оставшуюся длину участка")
	_check(ok_finished.size() == 1 and bool(ok_finished[0]["success"])
		and String(ok_finished[0]["message"]) == "Ограничение 30 км/ч соблюдено · Награда: +12 монет",
		"Зона ограничения пройдена без превышения: '%s'" % (String(ok_finished[0]["message"]) if ok_finished.size() == 1 else ""))
	_check(ok_coins.size() == 1 and int(ok_coins[0]["amount"]) == 12 and not ok_events.is_active()
		and ok_train.current_segment.segment_id in [&"start", &"left_turn"] and ok_train.speed_kmh > 0.0,
		"Награда за соблюдение ограничения: +12 монет один раз, поезд продолжил маршрут")
	await _process_frames(2)
	_check((ok_hud.get_node("%ToastLabel") as Label).text == "Событие выполнено: Временное ограничение скорости — Ограничение 30 км/ч соблюдено · Награда: +12 монет"
		and not (ok_hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"HUD-уведомление об успешном событии: '%s'" % (ok_hud.get_node("%ToastLabel") as Label).text)
	await _free_main(ok_main)


# --- Событие: альтернативный маршрут на реальной развилке ---

func _check_events_route() -> void:
	print("--- Событие: альтернативный маршрут (верная ветка, другая ветка) ---")
	var main := _new_main(false, true, false)
	await _physics_frames(2)
	var events := main.get_node("Events") as EventManager
	var train := main.get_node("Train") as TrainController
	var network := main.get_node("TestNetwork") as TrackNetwork
	var economy := main.get_node("Economy") as EconomyManager
	var inventory := main.get_node("Inventory") as ResourceInventory
	var hud := main.get_node("HUD") as Hud
	var junction := network.get_segment(&"to_junction")
	var branch := network.get_segment(&"combined_right")
	var finished: Array[Dictionary] = []
	events.event_finished.connect(func(def: EventDefinition, success: bool, message: String) -> void:
		finished.append({"id": def.id, "success": success, "message": message}))
	var coin_events: Array[Dictionary] = []
	var resource_events: Array[Dictionary] = []
	economy.coins_added.connect(func(amount: int, source: StringName, detail: String) -> void:
		if source == &"event":
			coin_events.append({"amount": amount, "detail": detail}))
	inventory.resource_added.connect(func(id: StringName, amount: int, source: StringName) -> void:
		if source == &"event":
			resource_events.append({"id": id, "amount": amount}))
	train._segment = junction
	train._segment_distance = 10.0
	train._speed = 8.0
	train._apply_transform()
	_check(events.trigger_event(&"alternative_route"), "Событие «Альтернативный маршрут» запущено на развилке")
	_check(is_equal_approx(train.speed_mps, 8.0) and events.get_active_detail().contains(branch.get_display_name())
		and events.get_active_detail().contains(junction.get_display_name()),
		"Событие не меняет скорость; подсказка называет реальную ветку: '%s'" % events.get_active_detail())
	await _process_frames(2)
	_check((hud.get_node("%EventLabel") as Label).text == "Событие: Альтернативный маршрут — " + events.get_active_detail(),
		"HUD показывает активный альтернативный маршрут: '%s'" % (hud.get_node("%EventLabel") as Label).text)
	# Выбор ветки штатными командами развилки (D — следующая, E — подтвердить).
	train._unhandled_input(_action_event("train_switch_next"))
	train._unhandled_input(_action_event("train_confirm"))
	_check(network.get_confirmed_index(junction) == 1 and network.get_outgoing(junction)[1] == branch,
		"Штатными командами D/E выбрана реальная ветка «%s»" % branch.get_display_name())
	Input.action_press("train_power")
	var frames := 0
	while finished.is_empty() and frames < 1200:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(finished.size() == 1 and finished[0]["id"] == &"alternative_route" and bool(finished[0]["success"])
		and String(finished[0]["message"]) == "Выбрана альтернативная ветка «Направо — поворот и спуск» · Награда: +10 монет, Уголь ×2"
		and train.current_segment == branch and not events.is_active(),
		"Выезд на альтернативную ветку завершает событие успешно ('%s')" % (String(finished[0]["message"]) if finished.size() == 1 else ""))
	_check(coin_events.size() == 1 and int(coin_events[0]["amount"]) == 10
		and resource_events.size() == 1 and resource_events[0]["id"] == &"coal" and int(resource_events[0]["amount"]) == 2,
		"Награда за альтернативный маршрут: +10 монет и +2 угля один раз")
	await _process_frames(2)
	_check((hud.get_node("%ToastLabel") as Label).text.begins_with("Событие выполнено: Альтернативный маршрут")
		and not (hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"HUD-уведомление о выборе ветки: '%s'" % (hud.get_node("%ToastLabel") as Label).text)
	await _free_main(main)

	# Другая ветка (ветка по умолчанию) — событие не выполнено и без награды.
	var wrong_main := _new_main(false, true, false)
	await _physics_frames(2)
	var wrong_events := wrong_main.get_node("Events") as EventManager
	var wrong_train := wrong_main.get_node("Train") as TrainController
	var wrong_net := wrong_main.get_node("TestNetwork") as TrackNetwork
	var wrong_hud := wrong_main.get_node("HUD") as Hud
	var wrong_finished: Array[Dictionary] = []
	wrong_events.event_finished.connect(func(def: EventDefinition, success: bool, message: String) -> void:
		wrong_finished.append({"id": def.id, "success": success, "message": message}))
	var wrong_coins: Array[int] = []
	(wrong_main.get_node("Economy") as EconomyManager).coins_added.connect(func(amount: int, source: StringName, _detail: String) -> void:
		if source == &"event":
			wrong_coins.append(amount))
	var wrong_junction := wrong_net.get_segment(&"to_junction")
	wrong_net.reset_junction(wrong_junction)
	wrong_train._segment = wrong_junction
	wrong_train._segment_distance = 10.0
	wrong_train._speed = 8.0
	wrong_train._apply_transform()
	_check(wrong_events.trigger_event(&"alternative_route"), "Событие запущено перед развилкой с веткой по умолчанию")
	Input.action_press("train_power")
	frames = 0
	while wrong_finished.is_empty() and frames < 1200:
		await physics_frame
		frames += 1
	Input.action_release("train_power")
	_check(wrong_finished.size() == 1 and not bool(wrong_finished[0]["success"])
		and String(wrong_finished[0]["message"]) == "Выбрана другая ветка"
		and wrong_train.current_segment.segment_id == &"descent_left" and wrong_coins.is_empty(),
		"Выезд на другую ветку не засчитан и не даёт награды ('%s')" % (String(wrong_finished[0]["message"]) if wrong_finished.size() == 1 else ""))
	await _process_frames(2)
	_check((wrong_hud.get_node("%ToastLabel") as Label).text == "Событие завершено: Альтернативный маршрут — Выбрана другая ветка"
		and not (wrong_hud.get_node("%ChallengesPanel") as PanelContainer).visible,
		"HUD-уведомление о неверной ветке: '%s'" % (wrong_hud.get_node("%ToastLabel") as Label).text)
	await _free_main(wrong_main)


# --- Генерация событий: маска типов, вероятность, таймер, дистанция, запрет повтора, привязка к маршруту ---

func _auto_main(configure: Callable) -> Node:
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	(main.get_node("Challenges") as ChallengeManager).auto_start_ids.clear()
	var events := main.get_node("Events") as EventManager
	events.enabled = true
	events.auto_generate = true
	events.random_seed = 7
	configure.call(events)
	root.add_child(main)
	return main


func _wait_for_event(events: EventManager, max_frames: int) -> bool:
	for i in max_frames:
		if events.is_active():
			return true
		await physics_frame
	return events.is_active()


func _check_event_generation() -> void:
	print("--- Генерация событий: таймер/частота, вероятность, маска, дистанция, без повтора, маршрут ---")
	# 1. Автозапуск по таймеру + маска типов + один активный + минимальная дистанция.
	var main := _auto_main(func(e: EventManager) -> void:
		e.enabled_types = 1
		e.initial_delay = 0.2
		e.check_interval = 0.3
		e.chance = 1.0
		e.min_distance_between_events = 50.0)
	await _physics_frames(5)
	var events := main.get_node("Events") as EventManager
	_check(not events.is_active(), "До initial_delay событие не генерируется (через 5 кадров пусто)")
	await _physics_frames(20)
	_check(events.is_active() and events.get_active_definition().id == &"resource_discovery",
		"По таймеру сгенерировано событие разрешённого маской типа: '%s'" % (events.get_active_definition().id if events.is_active() else "нет"))
	var first_def := events.get_active_definition()
	await _physics_frames(60)
	_check(events.is_active() and events.get_active_definition() == first_def,
		"Пока событие активно, второе не генерируется (интервал 0.3 с прошёл)")
	events._finish_active(false, "Тест")
	await _process_frames(2)
	await _physics_frames(50)
	_check(not events.is_active(), "После события до набора min_distance_between_events новые не генерируются")
	events._last_event_distance = -1000.0
	await _physics_frames(40)
	_check(not events.is_active(),
		"Сразу после обнаружения ресурсов тот же тип повторно не генерируется (запрет повтора подряд)")
	events._last_type = -1
	await _physics_frames(40)
	_check(events.is_active() and events.get_active_definition().id == &"resource_discovery",
		"После дистанции и интервала генерация возобновляется (другой предыдущий тип)")
	events._finish_active(false, "Тест")
	events.enabled_types = 0
	events._last_event_distance = -1000.0
	events._last_type = -1
	await _physics_frames(50)
	_check(not events.is_active(), "enabled_types = 0 отключает генерацию всех типов")
	events._last_type = -1
	var forced := events.debug_trigger_random()
	_check(not forced and not events.is_active(), "Отладочный запуск тоже соблюдает маску типов")
	events.enabled_types = 16
	events._last_type = -1
	forced = events.debug_trigger_random()
	_check(forced and events.is_active() and events.get_active_definition().type == EventDefinition.Type.ALTERNATIVE_ROUTE,
		"Маска с одним битом (альтернативный маршрут) выбирает только этот тип")
	await _free_main(main)

	# 2. Вероятность 0 не запускает, chance = 1 запускает на следующей проверке; F4 работает при chance = 0.
	var prob_main := _auto_main(func(e: EventManager) -> void:
		e.enabled_types = 1
		e.initial_delay = 0.0
		e.check_interval = 0.25
		e.chance = 0.0
		e.min_distance_between_events = 0.0)
	await _physics_frames(45)
	var prob_events := prob_main.get_node("Events") as EventManager
	_check(not prob_events.is_active(), "При chance = 0 события не генерируются (0.75 с проверок)")
	prob_events.chance = 1.0
	await _physics_frames(20)
	_check(prob_events.is_active() and prob_events.get_active_definition().id == &"resource_discovery",
		"После повышения chance до 1 событие генерируется на очередной проверке")
	_check(not prob_events.trigger_event(&"abandoned_cargo") and not prob_events.debug_trigger_random(),
		"Принудительный запуск не создаёт второе событие поверх активного")
	await _free_main(prob_main)

	var f4_main := _new_main(false, true, false)
	await _physics_frames(2)
	var f4_events := f4_main.get_node("Events") as EventManager
	f4_events.auto_generate = true
	f4_events.enabled_types = 1
	f4_events.chance = 0.0
	f4_events.initial_delay = 999.0
	f4_events.min_distance_between_events = 100000.0
	f4_events._last_event_distance = 0.0
	f4_events._unhandled_input(_action_event("debug_force_event"))
	_check(f4_events.is_active() and f4_events.get_active_definition().id == &"resource_discovery",
		"F4 (debug_force_event) запускает событие в обход вероятности, задержки и дистанции, соблюдая маску")
	await _free_main(f4_main)

	# 3. Запрет повтора одного типа подряд при случайной генерации.
	var repeat_main := _auto_main(func(e: EventManager) -> void:
		e.initial_delay = 0.0
		e.check_interval = 0.2
		e.chance = 1.0
		e.min_distance_between_events = 0.0)
	await _physics_frames(2)
	var repeat_events := repeat_main.get_node("Events") as EventManager
	var repeat_challenges := repeat_main.get_node("Challenges") as ChallengeManager
	var types: Array[int] = []
	for i in 6:
		if not await _wait_for_event(repeat_events, 60):
			break
		types.append(int(repeat_events.get_active_definition().type))
		repeat_events._finish_active(false, "Тест")
		# Временное испытание после обрыва события не должно оставаться активным.
		for p in repeat_challenges.get_active():
			repeat_challenges._fail(p, "Тест")
	var repeats_ok := types.size() == 6
	for i in range(1, types.size()):
		if types[i] == types[i - 1]:
			repeats_ok = false
	_check(repeats_ok and types.any(func(t: int) -> bool: return t != types[0]),
		"За 6 случайных запусков подряд ни один тип не повторился дважды: %s" % [types])
	await _free_main(repeat_main)

	# 4. Привязка события к сегментам маршрута.
	var route_main := _new_main(false, true, false)
	await _physics_frames(2)
	var route_events := route_main.get_node("Events") as EventManager
	var route_train := route_main.get_node("Train") as TrainController
	var route_net := route_main.get_node("TestNetwork") as TrackNetwork
	var route_def := (route_events.definitions[0] as EventDefinition).duplicate() as EventDefinition
	route_def.id = &"route_bound_test"
	route_def.route_segments = [&"climb"]
	route_events.definitions.append(route_def)
	route_events.enabled_types = 1
	_check(not route_events.trigger_event(&"route_bound_test") and not route_events.is_active(),
		"Событие с route_segments = [climb] не запускается на стартовом сегменте")
	_check(route_events.debug_trigger_random() and route_events.get_active_definition().id == &"resource_discovery",
		"Случайный выбор пропускает событие, привязанное к другому сегменту")
	route_events._finish_active(false, "Тест")
	route_train._segment = route_net.get_segment(&"climb")
	route_train._segment_distance = 0.0
	route_train._speed = 0.0
	route_train._apply_transform()
	_check(route_events.trigger_event(&"route_bound_test") and route_events.is_active()
		and route_events.get_active_definition().id == &"route_bound_test",
		"На сегменте climb привязанное к нему событие запускается")
	route_events.enabled = false
	route_events._finish_active(false, "Тест")
	_check(not route_events.trigger_event(&"resource_discovery") and not route_events.debug_trigger_random(),
		"Выключенный менеджер событий не запускает события")
	await _free_main(route_main)


# --- Интеграционный заезд с настройками Main.tscn по умолчанию ---

func _check_full_run() -> void:
	print("--- Интеграционный заезд по маршруту A: автоиспытания + автособытия + награды ---")
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _physics_frames(2)
	var challenges := main.get_node("Challenges") as ChallengeManager
	var events := main.get_node("Events") as EventManager
	var rewards := main.get_node("RewardSystem") as RewardSystem
	var train := main.get_node("Train") as TrainController
	var network := main.get_node("TestNetwork") as TrackNetwork
	var economy := main.get_node("Economy") as EconomyManager
	var inventory := main.get_node("Inventory") as ResourceInventory
	var started: Array[StringName] = []
	var finished: Array[Dictionary] = []
	var granted: Array[StringName] = []
	var failed_challenges: Array[String] = []
	events.event_started.connect(func(d: EventDefinition, _detail: String) -> void: started.append(d.id))
	events.event_finished.connect(func(d: EventDefinition, success: bool, message: String) -> void:
		finished.append({"id": d.id, "success": success, "message": message}))
	rewards.reward_granted.connect(func(key: StringName, _source: StringName, _detail: String, _summary: String) -> void: granted.append(key))
	challenges.challenge_failed.connect(func(p: ChallengeProgress, reason: String) -> void:
		if not p.is_temporary:
			failed_challenges.append("%s: %s" % [p.definition.id, reason]))
	var end_seg := network.get_segment(&"end_left")
	Input.action_press("train_power")
	var frames := 0
	while frames < 80 * 60:
		await physics_frame
		frames += 1
		if train.current_segment == end_seg and train.speed_mps <= 0.001 and train.segment_distance >= end_seg.get_length() - 0.05:
			break
	Input.action_release("train_power")
	await _process_frames(2)
	_check(train.current_segment == end_seg and train.segment_distance >= end_seg.get_length() - 0.05 and frames < 80 * 60,
		"Поездка по маршруту A завершена без сбоев за %.1f с" % (frames / 60.0))
	for id in [&"speed_control", &"fuel_economy", &"climb"]:
		_check(challenges.get_state(id) == ChallengeProgress.State.COMPLETED and rewards.is_granted(StringName("challenge:%s" % id)),
			"Автоиспытание '%s' выполнено, награда выдана" % id)
	var key_counts: Dictionary = {}
	for key in granted:
		key_counts[key] = int(key_counts.get(key, 0)) + 1
	var duplicates: Array = key_counts.keys().filter(func(k: StringName) -> bool: return int(key_counts[k]) > 1)
	_check(duplicates.is_empty() and granted.size() >= 3 and failed_challenges.is_empty(),
		"Награды без дублей (ключей %d), автоиспытания не провалены%s" % [granted.size(), (": " + str(failed_challenges)) if not failed_challenges.is_empty() else ""])
	var active_count := 1 if events.is_active() else 0
	_check(started.size() >= 1 and finished.size() == started.size() - active_count,
		"Автособытия за заезд: запущено %d, завершено %d, активно %d" % [started.size(), finished.size(), active_count])
	_check(economy.coins > 30 and inventory.get_amount(&"coal") > 0,
		"Экономика и запас угля в норме после заезда: монет %d, уголь %d" % [economy.coins, inventory.get_amount(&"coal")])
	print("INFO  события: запуск %s, финал %s; награды: %s" % [started, finished.map(func(e: Dictionary) -> String: return "%s:%s" % [e["id"], e["success"]]), granted])
	await _free_main(main)
