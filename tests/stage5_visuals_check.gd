extends SceneTree
## Автопроверка этапа 5, части 3 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage5_visuals_check.gd
## Проверяет визуальную модернизацию локомотива: общий контроллер модели,
## изменение внешнего вида при покупке каждого уровня, отсутствие дублей,
## целостность геометрии, совпадение вида в поездке и депо, повторное
## открытие депо и сохранение работы покупок/характеристик.

const FPS := 60.0
const UPGRADE_IDS: Array[StringName] = [
	&"engine_power", &"boiler", &"fuel_tank", &"fuel_saving", &"brakes", &"wheels", &"top_speed",
]
const EPS := 0.001

var _failures := 0
var _checks := 0
var _base_mesh_count := 0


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
	(main.get_node("Pickups") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return main


func _free_node(node: Node) -> void:
	Input.action_release("train_power")
	Input.action_release("train_brake")
	node.queue_free()
	await _process_frames(2)


func _grant(main: Node, coins: int, materials: int) -> void:
	var economy := main.get_node("Economy") as EconomyManager
	var inventory := main.get_node("Inventory") as ResourceInventory
	economy.add_coins(coins, &"test", "test")
	for resource_id in [&"scrap_metal", &"spare_parts", &"tech_components"]:
		inventory.add(resource_id, materials, &"test")


func _expected_meshes(id: StringName, level: int) -> int:
	if level <= 0:
		return 0
	match id:
		&"engine_power":
			return level * 2
		&"boiler":
			return level
		&"fuel_tank":
			return 2
		&"fuel_saving":
			return 1
		&"brakes":
			return mini(level, 3) * 2 + (2 if level >= 4 else 0) + (2 if level >= 5 else 0)
		&"wheels":
			return level * 6
		&"top_speed":
			return 2
	return 0


func _component_mesh_count(model: Node, controller: UpgradeVisualController, id: StringName) -> int:
	var root := controller.get_component_root(id)
	if root == null:
		return 0
	var count := root.find_children("*", "MeshInstance3D", true, false).size()
	if id == &"wheels":
		var wheels := model.get_node_or_null("Wheels")
		if wheels != null:
			for wheel in wheels.get_children():
				for child in wheel.get_children():
					if child is MeshInstance3D and child.name in [&"Rim", &"HubCap", &"Counterweight"]:
						count += 1
	return count


func _extra_mesh_count(model: Node) -> int:
	return model.find_children("*", "MeshInstance3D", true, false).size() - _base_mesh_count


func _aabb_in(node: Node, relative_to: Node3D) -> AABB:
	var inv := relative_to.global_transform.affine_inverse()
	var result := AABB()
	var first := true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		for child in current.get_children():
			stack.append(child)
		if current is MeshInstance3D:
			var mi := current as MeshInstance3D
			if mi.mesh == null:
				continue
			var box: AABB = (inv * mi.global_transform) * mi.get_aabb()
			result = box if first else result.merge(box)
			first = false
	return result


func _visual_names(model: Node, controller: UpgradeVisualController) -> PackedStringArray:
	var names := PackedStringArray()
	for mesh in controller.find_children("*", "MeshInstance3D", true, false):
		names.append(String(mesh.name))
	var wheels := model.get_node_or_null("Wheels")
	if wheels != null:
		for wheel in wheels.get_children():
			for child in wheel.get_children():
				if child is MeshInstance3D and child.name in [&"Rim", &"HubCap", &"Counterweight"]:
					names.append(String(child.name))
	names.sort()
	return names


func _levels_match(controller: UpgradeVisualController, manager: UpgradeManager, model: Node) -> bool:
	var ok := true
	for id in UPGRADE_IDS:
		var level := manager.get_level(id)
		if controller.get_applied_level(id) != level \
			or _component_mesh_count(model, controller, id) != _expected_meshes(id, level):
			ok = false
	return ok


func _run() -> void:
	var base_model := (load("res://scenes/LocomotiveModel.tscn") as PackedScene).instantiate()
	_base_mesh_count = base_model.find_children("*", "MeshInstance3D", true, false).size()
	base_model.free()
	await _check_model_and_wiring()
	await _check_purchase_visuals()
	await _check_geometry_and_reuse()
	await _check_session_and_depot()
	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены (%d)" % _checks)
	else:
		print("ИТОГ: провалено проверок: %d из %d" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- 1. Общий контроллер в модели, отсутствие визуала без улучшений ---

func _check_model_and_wiring() -> void:
	print("--- Модель локомотива: контроллер визуальных улучшений, базовый вид ---")
	var model_scene := load("res://scenes/LocomotiveModel.tscn") as PackedScene
	var fresh := model_scene.instantiate() as Node3D
	var fresh_controller := fresh.get_node_or_null("UpgradeVisuals") as UpgradeVisualController
	_check(fresh_controller != null, "В LocomotiveModel.tscn есть узел UpgradeVisuals с UpgradeVisualController")
	_check(fresh.get_script() == load("res://scripts/TrainVisuals.gd"), "Корень модели по-прежнему TrainVisuals")
	fresh.free()

	var depot_packed := load("res://scenes/Depot.tscn") as PackedScene
	var depot := depot_packed.instantiate() as Depot
	root.add_child(depot)
	await _process_frames(2)
	var depot_model := depot.get_node("TrainModel") as Node3D
	var depot_controller := depot_model.get_node_or_null("UpgradeVisuals") as UpgradeVisualController
	_check(depot_controller != null, "В депо у модели есть UpgradeVisualController")
	var zero_ok := depot_controller != null and _extra_mesh_count(depot_model) == 0
	if zero_ok:
		for id in UPGRADE_IDS:
			if depot_controller.get_applied_level(id) != 0 or _component_mesh_count(depot_model, depot_controller, id) != 0:
				zero_ok = false
	_check(zero_ok, "Без улучшений контроллер не добавляет ни одного меша (базовый вид не изменён)")
	var wheels := depot_model.get_node_or_null("Wheels")
	_check(wheels != null and wheels.get_child_count() == 6, "Контейнер Wheels по-прежнему содержит 6 колёс")
	_check(depot.find_children("*", "FuelSystem", true, false).is_empty() \
		and depot.find_children("*", "TrainController", true, false).is_empty(),
		"В депо нет FuelSystem/TrainController")
	await _free_node(depot)

	var main := _new_main()
	await _physics_frames(2)
	var train := main.get_node("Train") as TrainController
	var trip_model := train.get_node("Model") as Node3D
	var trip_controller := trip_model.get_node_or_null("UpgradeVisuals") as UpgradeVisualController
	var manager := main.get_node("UpgradeManager") as UpgradeManager
	_check(trip_controller != null and train.stats != null and train.stats.get_upgrade_manager() == manager,
		"В поездке контроллер модели привязан к тому же UpgradeManager через Train/Stats")
	_check(trip_controller != null and _extra_mesh_count(trip_model) == 0 and _levels_match(trip_controller, manager, trip_model),
		"В начале поездки визуал соответствует нулевым уровням")
	await _free_node(main)


# --- 2. Покупка уровней и изменение внешнего вида ---

func _check_purchase_visuals() -> void:
	print("--- Покупка улучшений: каждый уровень меняет вид, без дублей ---")
	var main := _new_main()
	await _physics_frames(2)
	_grant(main, 1000000, 100000)
	var manager := main.get_node("UpgradeManager") as UpgradeManager
	var train := main.get_node("Train") as TrainController
	var model := train.get_node("Model") as Node3D
	var controller := model.get_node("UpgradeVisuals") as UpgradeVisualController
	var all_levels_ok := true
	var all_changed := true
	var failure_id := ""
	for id in UPGRADE_IDS:
		var prev_count := 0
		var prev_size := Vector3.ZERO
		for level in range(1, 6):
			var coins_before := (main.get_node("Economy") as EconomyManager).coins
			var result := manager.purchase(id)
			if not bool(result["success"]):
				all_levels_ok = false
				failure_id = "%s: %s" % [id, result.get("reason", "?")]
				break
			var economy := main.get_node("Economy") as EconomyManager
			if economy.coins >= coins_before:
				all_levels_ok = false
				failure_id = "%s: монеты не списаны" % id
			var count := _component_mesh_count(model, controller, id)
			var size := _aabb_in(controller.get_component_root(id), model).size
			var changed := count != prev_count or not size.is_equal_approx(prev_size)
			if controller.get_applied_level(id) != level or count != _expected_meshes(id, level) \
				or count <= 0 or not changed:
				all_changed = false
				failure_id = "%s L%d: applied=%d count=%d/%d size=%s" % [id, level, controller.get_applied_level(id), count, _expected_meshes(id, level), size]
			prev_count = count
			prev_size = size
		if not all_changed:
			break
	_check(all_levels_ok, "Покупка всех 7 улучшений до 5 уровня работает через UpgradeManager")
	_check(all_changed, "Каждый уровень каждого улучшения меняет вид компонента (кол-во деталей или размеры) %s" % failure_id)

	var max_ok := true
	for id in UPGRADE_IDS:
		if controller.get_applied_level(id) != 5 or manager.get_level(id) != 5 \
			or _component_mesh_count(model, controller, id) != _expected_meshes(id, 5):
			max_ok = false
	_check(max_ok and _extra_mesh_count(model) == 60,
		"Максимальные уровни показывают полный комплект деталей (%d мешей, ожидалось 60)" % _extra_mesh_count(model))

	# Повторное обновление и повторная привязка не дублируют детали.
	var counts_before: Array[int] = []
	for id in UPGRADE_IDS:
		counts_before.append(_component_mesh_count(model, controller, id))
	var total_before := model.find_children("*", "MeshInstance3D", true, false).size()
	controller.refresh()
	controller.bind_upgrades(manager)
	controller.bind_upgrades(manager)
	var counts_after: Array[int] = []
	for id in UPGRADE_IDS:
		counts_after.append(_component_mesh_count(model, controller, id))
	var total_after := model.find_children("*", "MeshInstance3D", true, false).size()
	_check(counts_before == counts_after and total_before == total_after,
		"Повторный refresh и повторная привязка не добавляют дублей (%d мешей)" % total_after)

	# Характеристики и покупки не сломаны визуальной частью.
	var stats_ok := is_equal_approx(train.max_acceleration, 0.9 * (1.0 + 0.08 * 5.0)) \
		and train.fuel.max_coal == 200 and is_equal_approx(train.max_speed_kmh, 85.0)
	_check(stats_ok, "Характеристики после 5 уровней всех улучшений пересчитаны (мощность %.3f, бак %d, скорость %.0f)" \
		% [train.max_acceleration, train.fuel.max_coal, train.max_speed_kmh])
	await _free_node(main)


# --- 3. Геометрия, расположение, переиспользование, вращение колёс ---

func _check_geometry_and_reuse() -> void:
	print("--- Геометрия новых деталей, расположение, переиспользование и вращение ---")
	var main := _new_main()
	await _physics_frames(2)
	_grant(main, 1000000, 100000)
	var manager := main.get_node("UpgradeManager") as UpgradeManager
	var train := main.get_node("Train") as TrainController
	var model := train.get_node("Model") as Node3D
	var controller := model.get_node("UpgradeVisuals") as UpgradeVisualController
	for id in UPGRADE_IDS:
		for level in 5:
			manager.purchase(id)

	var box := _aabb_in(model, model)
	_check(box.position.x > -1.6 and box.end.x < 1.6 and box.position.y > -0.001 and box.end.y < 4.9 \
		and box.position.z > -4.9 and box.end.z < 4.25,
		"Все детали в пределах габаритов локомотива (x %.2f…%.2f, y %.2f…%.2f, z %.2f…%.2f)" \
		% [box.position.x, box.end.x, box.position.y, box.end.y, box.position.z, box.end.z])

	var finite_ok := true
	var scale_ok := true
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	for node in meshes:
		var mi := node as MeshInstance3D
		if not mi.position.is_finite() or not mi.global_position.is_finite() or not mi.scale.is_finite() \
			or mi.scale.x <= 0.0 or mi.scale.y <= 0.0 or mi.scale.z <= 0.0:
			scale_ok = false
		if mi.mesh == null:
			finite_ok = false
	_check(finite_ok and scale_ok, "Геометрия корректна: нет пустых мешей, NaN и нулевых масштабов")

	# Расположение ключевых деталей.
	var boiler_root := controller.get_component_root(&"boiler")
	var boiler_box := _aabb_in(boiler_root, model)
	var bands_ok := boiler_box.position.y > 1.25 and boiler_box.end.y < 3.05 \
		and boiler_box.position.z > -3.7 and boiler_box.end.z < 1.1
	var engine_root := controller.get_component_root(&"engine_power")
	var engine_box := _aabb_in(engine_root, model)
	var pipes_ok := engine_box.position.x < -0.7 and engine_box.end.x > 0.7 \
		and engine_box.position.y > 2.45 and engine_box.end.y < 2.75
	var tank_root := controller.get_component_root(&"fuel_tank")
	var tank_box := _aabb_in(tank_root, model)
	var tank_ok := absf(tank_box.position.y - 1.36) < 0.02 and tank_box.position.x > -1.4 and tank_box.end.x < 1.4
	var saving_root := controller.get_component_root(&"fuel_saving")
	var saving_box := _aabb_in(saving_root, model)
	var stack_ok := absf(saving_box.position.y - 4.03) < 0.02 and saving_box.end.y > 4.3 \
		and absf(saving_box.position.x + saving_box.end.x) < 0.05
	var brakes_root := controller.get_component_root(&"brakes")
	var brakes_box := _aabb_in(brakes_root, model)
	var brakes_ok := brakes_box.position.y > 0.2 and brakes_box.end.y < 1.3 \
		and brakes_box.end.z > 2.0 and brakes_box.position.z < -1.0
	var speed_root := controller.get_component_root(&"top_speed")
	var speed_box := _aabb_in(speed_root, model)
	var speed_ok := speed_box.position.x < -0.9 and speed_box.end.x > 0.9 \
		and speed_box.position.y > 2.0 and speed_box.end.y < 2.9 and speed_box.position.z < -2.5
	_check(bands_ok, "Бандажи котла на своём месте (z %.2f…%.2f, y %.2f…%.2f)" \
		% [boiler_box.position.z, boiler_box.end.z, boiler_box.position.y, boiler_box.end.y])
	_check(pipes_ok, "Паропроводы двигателя симметрично по бокам котла (x %.2f…%.2f, y %.2f…%.2f)" \
		% [engine_box.position.x, engine_box.end.x, engine_box.position.y, engine_box.end.y])
	_check(tank_ok, "Боковые баки стоят на беговой площадке (низ y %.3f, x %.2f…%.2f)" \
		% [tank_box.position.y, tank_box.position.x, tank_box.end.x])
	_check(stack_ok, "Экономайзер над дымовой трубой (y %.2f…%.2f)" % [saving_box.position.y, saving_box.end.y])
	_check(brakes_ok, "Тормозные механизмы у колёс и рамы (y %.2f…%.2f, z %.2f…%.2f)" \
		% [brakes_box.position.y, brakes_box.end.y, brakes_box.position.z, brakes_box.end.z])
	_check(speed_ok, "Обтекатели по бокам передней части котла (x %.2f…%.2f, z %.2f…%.2f)" \
		% [speed_box.position.x, speed_box.end.x, speed_box.position.z, speed_box.end.z])

	# Переиспользование мешей и материалов.
	var wheels := model.get_node("Wheels") as Node3D
	var rim_meshes: Array[Mesh] = []
	var hub_meshes: Array[Mesh] = []
	var weights: Array[MeshInstance3D] = []
	for wheel in wheels.get_children():
		for child in wheel.get_children():
			if child is MeshInstance3D and child.name == &"Rim":
				rim_meshes.append((child as MeshInstance3D).mesh)
			if child is MeshInstance3D and child.name == &"HubCap":
				hub_meshes.append((child as MeshInstance3D).mesh)
			if child is MeshInstance3D and child.name == &"Counterweight":
				weights.append(child as MeshInstance3D)
	var shared_ok := rim_meshes.size() == 6 and hub_meshes.size() == 6 and weights.size() == 6
	var shared_rim := rim_meshes.size() == 6
	for mesh in rim_meshes:
		if mesh != rim_meshes[0]:
			shared_rim = false
	var mats := {}
	for mesh in rim_meshes:
		if mesh != null and mesh.material != null:
			mats[mesh.material.get_instance_id()] = true
	var tanks_shared := true
	var tank_parts := tank_root.get_children()
	if tank_parts.size() == 2:
		tanks_shared = (tank_parts[0] as MeshInstance3D).mesh == (tank_parts[1] as MeshInstance3D).mesh
	else:
		tanks_shared = false
	_check(shared_ok and shared_rim and mats.size() == 1 and tanks_shared,
		"Детали переиспользуют общие меши и материалы (бандажи колёс, баки)")
	var wheels_root_meshes := controller.get_component_root(&"wheels").find_children("*", "MeshInstance3D", true, false).size()
	_check(wheels_root_meshes == 12 and _component_mesh_count(model, controller, &"wheels") == 30,
		"Колёса: 18 вращающихся деталей на колёсах и 12 статичных на раме (всего 30)")
	var extras_children_ok := true
	for wheel in wheels.get_children():
		if wheel.get_child_count() != 6:  # 3 базовых + 3 улучшения
			extras_children_ok = false
	_check(wheels.get_child_count() == 6 and extras_children_ok,
		"Колёса остались 6 узлами Wheels; детали улучшений — их дочерние узлы")

	# Вращение колёс: новые детали вращаются вместе с колесом.
	var rim := wheels.get_child(0).get_node("Rim") as MeshInstance3D
	var rim_box := _aabb_in(rim, model)
	_check(rim_box.size.x < 0.2 and rim_box.size.y > 1.0 and rim_box.size.z > 1.0,
		"Бандаж колеса — кольцо в плоскости колеса (толщина %.2f, диаметр %.2f × %.2f)" \
		% [rim_box.size.x, rim_box.size.y, rim_box.size.z])
	var basis_before := rim.global_basis
	var angle_before := (wheels.get_child(0) as Node3D).rotation.x
	train._throttle = 1.0
	await _physics_frames(20)
	train._throttle = 0.0
	var angle_after := (wheels.get_child(0) as Node3D).rotation.x
	_check(train.speed_mps > 0.0 and absf(angle_after - angle_before) > 0.01 and not rim.global_basis.is_equal_approx(basis_before),
		"Детали на колёсах вращаются вместе с колесом при движении")
	await _free_node(main)


# --- 4. Сессия: совпадение вида в поездке и депо, повторное открытие ---

func _check_session_and_depot() -> void:
	print("--- Сессия «поездка ↔ депо»: одинаковый вид, покупки в депо, без дублей ---")
	var session := (load("res://scenes/Game.tscn") as PackedScene).instantiate() as GameSession
	root.add_child(session)
	await _process_frames(3)
	var gameplay := session.get_node("Gameplay")
	(gameplay.get_node("Challenges") as ChallengeManager).enabled = false
	(gameplay.get_node("Events") as EventManager).enabled = false
	var manager := gameplay.get_node("UpgradeManager") as UpgradeManager
	var economy := gameplay.get_node("Economy") as EconomyManager
	var inventory := gameplay.get_node("Inventory") as ResourceInventory
	var train := gameplay.get_node("Train") as TrainController
	economy.add_coins(1000000, &"test", "test")
	for resource_id in [&"scrap_metal", &"spare_parts", &"tech_components"]:
		inventory.add(resource_id, 100000, &"test")

	var purchases := {
		&"engine_power": 2, &"boiler": 3, &"fuel_tank": 2, &"fuel_saving": 1,
		&"brakes": 2, &"wheels": 2, &"top_speed": 1,
	}
	for id in UPGRADE_IDS:
		for level in int(purchases[id]):
			manager.purchase(id)
	var trip_model := train.get_node("Model") as Node3D
	var trip_controller := trip_model.get_node("UpgradeVisuals") as UpgradeVisualController
	_check(_levels_match(trip_controller, manager, trip_model),
		"После покупок в поездке вид соответствует уровням всех 7 улучшений")
	var trip_counts: Array[int] = []
	for id in UPGRADE_IDS:
		trip_counts.append(_component_mesh_count(trip_model, trip_controller, id))
	var trip_total := _extra_mesh_count(trip_model)

	var enter := InputEventAction.new()
	enter.action = &"toggle_depot"
	enter.pressed = true
	session._unhandled_input(enter)
	await _process_frames(2)
	var depot := session.get_node_or_null("Depot") as Depot
	_check(session.is_in_depot() and depot != null, "Переход в депо выполнен")
	if depot == null:
		await _free_node(session)
		return
	var depot_model := depot.get_node("TrainModel") as Node3D
	var depot_controller := depot_model.get_node("UpgradeVisuals") as UpgradeVisualController
	var depot_counts: Array[int] = []
	for id in UPGRADE_IDS:
		depot_counts.append(_component_mesh_count(depot_model, depot_controller, id))
	var same_levels := depot_controller != null and _levels_match(depot_controller, manager, depot_model)
	var same_names := depot_controller != null and _visual_names(trip_model, trip_controller) == _visual_names(depot_model, depot_controller)
	var same_aabb := true
	for id in UPGRADE_IDS:
		var a := _aabb_in(trip_controller.get_component_root(id), trip_model)
		var b := _aabb_in(depot_controller.get_component_root(id), depot_model)
		if not a.position.is_equal_approx(b.position) or not a.size.is_equal_approx(b.size):
			same_aabb = false
	_check(same_levels, "При первом открытии депо виды всех компонентов соответствуют уровням")
	_check(depot_counts == trip_counts and _extra_mesh_count(depot_model) == trip_total and trip_total > 0,
		"Число деталей в депо и поездке совпадает (%d мешей)" % trip_total)
	_check(same_names and same_aabb, "Состав и геометрия деталей в депо и поездке идентичны")
	_check(depot.find_children("*", "FuelSystem", true, false).is_empty() \
		and depot.find_children("*", "TrainController", true, false).is_empty(),
		"Депо по-прежнему без FuelSystem/TrainController")

	# Покупка улучшения при открытом депо обновляет и депо, и поездку.
	var tank_before := _aabb_in(depot_controller.get_component_root(&"fuel_tank"), depot_model).size
	var coins_before := economy.coins
	var result := manager.purchase(&"fuel_tank")
	await _process_frames(1)
	var tank_after := _aabb_in(depot_controller.get_component_root(&"fuel_tank"), depot_model).size
	var trip_tank := _aabb_in(trip_controller.get_component_root(&"fuel_tank"), trip_model).size
	_check(bool(result["success"]) and manager.get_level(&"fuel_tank") == 3 \
		and depot_controller.get_applied_level(&"fuel_tank") == 3 \
		and trip_controller.get_applied_level(&"fuel_tank") == 3 \
		and _component_mesh_count(depot_model, depot_controller, &"fuel_tank") == 2 \
		and tank_after.y > tank_before.y + 0.05 and tank_after.is_equal_approx(trip_tank) \
		and economy.coins < coins_before,
		"Покупка бака в депо сразу обновляет бак и в депо, и в поездке (высота %.2f → %.2f)" % [tank_before.y, tank_after.y])
	_check(train.fuel.max_coal == 160 and is_equal_approx(train.max_acceleration, 0.9 * (1.0 + 0.08 * 2.0)),
		"Покупка в депо по-прежнему пересчитывает характеристики (бак %d, мощность %.3f)" \
		% [train.fuel.max_coal, train.max_acceleration])

	var leave := InputEventAction.new()
	leave.action = &"toggle_depot"
	leave.pressed = true
	session._unhandled_input(leave)
	await _process_frames(2)
	var after_leave_ok := not session.is_in_depot() and session.get_node_or_null("Depot") == null \
		and _levels_match(trip_controller, manager, trip_model) \
		and _extra_mesh_count(trip_model) == trip_total
	_check(after_leave_ok, "После выхода из депо вид в поездке сохраняет новое улучшение без дублей")

	# Повторное открытие депо: тот же вид, без накопления деталей.
	session._unhandled_input(enter)
	await _process_frames(2)
	depot = session.get_node_or_null("Depot") as Depot
	var reenter_ok := depot != null
	if depot != null:
		depot_model = depot.get_node("TrainModel") as Node3D
		depot_controller = depot_model.get_node("UpgradeVisuals") as UpgradeVisualController
		var reenter_counts: Array[int] = []
		for id in UPGRADE_IDS:
			reenter_counts.append(_component_mesh_count(depot_model, depot_controller, id))
		reenter_ok = _levels_match(depot_controller, manager, depot_model) \
			and _extra_mesh_count(depot_model) == trip_total \
			and _visual_names(depot_model, depot_controller) == _visual_names(trip_model, trip_controller) \
			and reenter_counts[0] == _expected_meshes(&"engine_power", 2)
	_check(reenter_ok, "Повторное открытие депо показывает тот же вид без дублирования деталей")
	session._unhandled_input(leave)
	await _process_frames(2)
	_check(not session.is_in_depot(), "Выход из депо после повторного открытия выполнен")
	await _free_node(session)
