extends SceneTree
## Автопроверка этапа 5, части 1 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage5_check.gd
## Проверяет сцену депо (помещение, рельсы, локомотив, освещение), камеру
## осмотра (вращение, зум, лимиты, плавность, коллизию с окружением),
## переходы «игра ↔ депо» и сохранение состояния экономики, инвентаря и
## локомотива в рамках сессии.

const FPS := 60.0
const FLOOR_Y := -0.61
const CEIL_Y := 7.39
const HALF_X := 10.0
const HALF_Z := 13.0
const EPS := 0.001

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


func _action_has_key(action: StringName, keycode: Key) -> bool:
	if not InputMap.has_action(action):
		return false
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key := event as InputEventKey
			if key.physical_keycode == keycode or key.keycode == keycode:
				return true
	return false


func _mouse_motion(relative: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.relative = relative
	return event


func _mouse_button(button: MouseButton, pressed := true) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	return event


func _inside_room(point: Vector3, margin := 0.0) -> bool:
	return point.x > -HALF_X + margin and point.x < HALF_X - margin \
		and point.z > -HALF_Z + margin and point.z < HALF_Z - margin \
		and point.y > FLOOR_Y + margin and point.y < CEIL_Y - margin


## AABB всех мешей поддерева в системе координат relative_to.
func _subtree_aabb(node: Node, relative_to: Node3D) -> AABB:
	var inv := relative_to.global_transform.affine_inverse()
	var result := AABB()
	var first := true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		for child in current.get_children():
			stack.append(child)
		if current is MeshInstance3D:
			var mesh_instance := current as MeshInstance3D
			if mesh_instance.mesh == null:
				continue
			var box: AABB = (inv * mesh_instance.global_transform) * mesh_instance.get_aabb()
			if first:
				result = box
				first = false
			else:
				result = result.merge(box)
	return result


func _mesh_aabb(mesh_instance: MeshInstance3D, relative_to: Node3D) -> AABB:
	return (relative_to.global_transform.affine_inverse() * mesh_instance.global_transform) * mesh_instance.get_aabb()


func _looks_at(camera: Camera3D, point: Vector3) -> bool:
	var to_point := (point - camera.global_position).normalized()
	return (-camera.global_basis.z).dot(to_point) > 0.999


func _set_orbit(cam: DepotCamera, yaw_degrees: float, pitch_degrees: float, distance_value: float) -> void:
	cam._yaw = deg_to_rad(yaw_degrees)
	cam._target_yaw = cam._yaw
	cam._pitch = deg_to_rad(pitch_degrees)
	cam._target_pitch = cam._pitch
	cam._distance = distance_value
	cam._target_distance = distance_value
	cam._update_rig()


func _run() -> void:
	await _check_depot_scene()
	await _check_depot_camera()
	await _check_game_session()
	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены (%d)" % _checks)
	else:
		print("ИТОГ: провалено проверок: %d из %d" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


func _check_depot_scene() -> void:
	print("--- Сцена депо: помещение, рельсы, локомотив, освещение, интерфейс ---")
	_check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/Game.tscn",
		"Главная сцена проекта — Game.tscn (сессия с переходом в депо)")
	_check(_action_has_key(&"toggle_depot", KEY_M), "Input Map: M — переход в депо и обратно")
	var packed := load("res://scenes/Depot.tscn") as PackedScene
	_check(packed != null, "Отдельная сцена res://scenes/Depot.tscn загружается")
	if packed == null:
		return
	var depot := packed.instantiate() as Depot
	_check(depot != null, "Корень сцены — Depot (Node3D со скриптом Depot.gd)")
	if depot == null:
		return
	root.add_child(depot)
	await _process_frames(2)
	await _physics_frames(2)

	var env_node := depot.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var room := depot.get_node_or_null("Room") as Node3D
	var track := depot.get_node_or_null("Track") as Node3D
	var props := depot.get_node_or_null("Props") as Node3D
	var lights := depot.get_node_or_null("Lights") as Node3D
	var model := depot.get_node_or_null("TrainModel") as Node3D
	var cam := depot.get_node_or_null("DepotCamera") as DepotCamera
	_check(env_node != null and env_node.environment != null
		and env_node.environment.background_mode == Environment.BG_COLOR
		and env_node.environment.ambient_light_energy >= 0.2,
		"Окружение депо: собственный Environment с заполняющим светом")
	_check(room != null and track != null and props != null and lights != null and model != null and cam != null,
		"В сцене есть помещение, путь, мастерская, свет, локомотив и камера")

	if room != null:
		var room_meshes := room.find_children("*", "MeshInstance3D", true, false)
		var collision := room.get_node_or_null("Collision") as StaticBody3D
		var shapes_ok := collision != null and collision.collision_layer == 1 and collision.get_child_count() >= 12
		if collision != null:
			for child in collision.get_children():
				if not (child is CollisionShape3D) or (child as CollisionShape3D).shape == null:
					shapes_ok = false
		_check(room_meshes.size() >= 40 and shapes_ok,
			"Помещение: пол, стены, потолок, балки и предметы (%d мешей, %d коллайдеров)" % [room_meshes.size(), collision.get_child_count() if collision != null else 0])
		_check(depot.find_children("*", "Light3D", true, false).size() >= 8,
			"Свет в сцене: лампы и заполняющие источники (%d)" % depot.find_children("*", "Light3D", true, false).size())

	# Рельсы и локомотив.
	var segment: TrackSegment = null
	var visual: Node3D = null
	var rails: MeshInstance3D = null
	var ballast: MeshInstance3D = null
	var sleepers: MultiMeshInstance3D = null
	if track != null:
		segment = track.get_node_or_null("TrackSegment") as TrackSegment
		visual = track.get_node_or_null("Visual") as Node3D
	if visual != null:
		rails = visual.get_node_or_null("Rails") as MeshInstance3D
		ballast = visual.get_node_or_null("Ballast") as MeshInstance3D
		sleepers = visual.get_node_or_null("Sleepers") as MultiMeshInstance3D
	_check(segment != null and visual != null and rails != null and ballast != null and sleepers != null,
		"Путь депо построен существующим TrackBuilder: рельсы, балласт, шпалы")
	if segment == null or rails == null or ballast == null or sleepers == null or model == null:
		depot.queue_free()
		await _process_frames(2)
		return

	var rails_box := _mesh_aabb(rails, depot)
	var ballast_box := _mesh_aabb(ballast, depot)
	var rail_top := rails_box.end.y
	_check(absf(rail_top) < 0.02, "Верх рельсов на y ≈ 0 (%.4f м)" % rail_top)
	_check(absf(ballast_box.position.y - FLOOR_Y) < 0.02,
		"Балласт лежит на полу депо (низ балласта %.3f м, пол %.3f м)" % [ballast_box.position.y, FLOOR_Y])
	_check(sleepers.multimesh != null and sleepers.multimesh.instance_count >= 30,
		"Шпалы расставлены вдоль пути депо (%d шт.)" % (sleepers.multimesh.instance_count if sleepers.multimesh != null else 0))
	_check(segment.get_length() > 24.0 and segment.get_start_forward().dot(Vector3(0, 0, -1)) > 0.999
		and segment.get_end_forward().dot(Vector3(0, 0, -1)) > 0.999,
		"Путь депо прямой вдоль -Z, длина %.1f м" % segment.get_length())

	# Та же модель локомотива, что и в Train.tscn (без дублирования геометрии).
	var train_inst := (load("res://scenes/Train.tscn") as PackedScene).instantiate()
	var train_model := train_inst.get_node_or_null("Model") as Node3D
	var train_mesh_count := 0
	if train_model != null:
		train_mesh_count = train_model.find_children("*", "MeshInstance3D", true, false).size()
	var depot_mesh_count := model.find_children("*", "MeshInstance3D", true, false).size()
	var same_model := train_model != null and train_mesh_count == depot_mesh_count \
		and train_model.scene_file_path == model.scene_file_path \
		and model.scene_file_path == "res://scenes/LocomotiveModel.tscn"
	_check(same_model, "Депо использует ту же модель локомотива, что Train.tscn (%d мешей)" % depot_mesh_count)
	train_inst.free()
	_check(depot.find_children("*", "FuelSystem", true, false).is_empty()
		and depot.find_children("*", "TrainController", true, false).is_empty(),
		"В депо нет FuelSystem/TrainController: уголь и движение игры не затрагиваются")
	var wheels := model.get_node_or_null("Wheels")
	var wheel_radius := 0.55
	if model.get("wheel_radius") != null:
		wheel_radius = float(model.get("wheel_radius"))
	_check(wheels != null and wheels.get_child_count() == 6, "У модели локомотива 6 колёс")
	var wheel_x := 0.0
	var wheels_on_rails := wheels != null and wheels.get_child_count() == 6
	if wheels != null:
		for wheel in wheels.get_children():
			var wheel_node := wheel as Node3D
			var wheel_pos := depot.global_transform.affine_inverse() * wheel_node.global_position
			wheel_x = absf(wheel_pos.x)
			var bottom := wheel_pos.y - wheel_radius
			if absf(bottom - rail_top) > 0.02 or wheel_pos.x < rails_box.position.x - 0.06 or wheel_pos.x > rails_box.end.x + 0.06:
				wheels_on_rails = false
	_check(wheels_on_rails, "Колёса стоят на рельсах: низ колёс y ≈ %.3f, колея %.3f = оси рельсов" % [rail_top, wheel_x * 2.0])

	var model_box := _subtree_aabb(model, depot)
	var model_center := model_box.get_center()
	var basis_ok := model.global_basis.is_equal_approx(Basis.IDENTITY)
	var aligned := (-model.global_basis.z).dot(segment.get_start_forward()) > 0.999
	_check(model.global_position.length() < EPS and basis_ok and aligned,
		"Локомотив в центре депо, ориентирован по пути (вперёд -Z)")
	_check(absf(model_box.position.y) < 0.02 and model_box.end.y > 3.5 and model_box.end.y < CEIL_Y,
		"Локомотив стоит на рельсах и полностью по высоте в помещении (y %.2f…%.2f м)" % [model_box.position.y, model_box.end.y])
	var inside := model_box.position.x > -HALF_X + 2.0 and model_box.end.x < HALF_X - 2.0 \
		and model_box.position.z > -HALF_Z + 2.0 and model_box.end.z < HALF_Z - 2.0
	_check(inside, "Локомотив целиком помещается в депо с запасом (x %.2f…%.2f, z %.2f…%.2f)" % [model_box.position.x, model_box.end.x, model_box.position.z, model_box.end.z])

	var overlaps := 0
	var prop_count := 0
	if props != null:
		for child in props.find_children("*", "MeshInstance3D", true, false):
			var prop_mesh := child as MeshInstance3D
			prop_count += 1
			if model_box.intersects(_mesh_aabb(prop_mesh, depot)):
				overlaps += 1
	_check(prop_count >= 25 and overlaps == 0,
		"Мастерская: верстак, щит, шкаф, ящики, стеллаж, уголь, бочки (%d мешей, пересечений с локомотивом: %d)" % [prop_count, overlaps])
	for required_prop: String in ["WorkbenchBody", "Pegboard", "CabinetBody", "CrateBig", "RackShelf0", "CoalBin", "Barrel0"]:
		if props == null or props.get_node_or_null(required_prop) == null:
			_check(false, "Есть элемент мастерской %s" % required_prop)
			break

	# Освещение со всех сторон.
	if lights != null:
		var spots: Array = lights.find_children("*", "SpotLight3D", true, false)
		var omnis: Array = lights.find_children("*", "OmniLight3D", true, false)
		var spots_ok := spots.size() >= 4
		var spot_left := 0
		var spot_right := 0
		var spot_front := 0
		var spot_back := 0
		var shadow_spots := 0
		for node in spots:
			var spot := node as SpotLight3D
			var to_center := (model_center - spot.global_position).normalized()
			var forward := -spot.global_basis.z.normalized()
			if not spot.is_visible_in_tree() or spot.light_energy <= 0.0 or spot.spot_range < 10.0 \
				or spot.spot_angle < 20.0 or forward.dot(to_center) < 0.75:
				spots_ok = false
			if spot.global_position.x < -1.0:
				spot_left += 1
			if spot.global_position.x > 1.0:
				spot_right += 1
			if spot.global_position.z < -1.0:
				spot_front += 1
			if spot.global_position.z > 1.0:
				spot_back += 1
			if spot.shadow_enabled:
				shadow_spots += 1
		_check(spots_ok and spot_left >= 1 and spot_right >= 1 and spot_front >= 1 and spot_back >= 1 and shadow_spots >= 2,
			"Потолочные лампы освещают локомотив спереди, сзади и с боков (%d прожекторов, теней: %d)" % [spots.size(), shadow_spots])
		var omnis_ok := omnis.size() >= 4
		var side_left := false
		var side_right := false
		var side_front := false
		var side_back := false
		var top_light := false
		for node in omnis:
			var omni := node as OmniLight3D
			if not omni.is_visible_in_tree() or omni.light_energy <= 0.0 or omni.omni_range < 8.0:
				omnis_ok = false
			if omni.global_position.x < -3.0:
				side_left = true
			if omni.global_position.x > 3.0:
				side_right = true
			if omni.global_position.z < -5.0:
				side_front = true
			if omni.global_position.z > 5.0:
				side_back = true
			if omni.global_position.y > 4.5:
				top_light = true
		_check(omnis_ok and side_left and side_right and side_front and side_back and top_light,
			"Заполняющий свет окружает локомотив слева, справа, спереди, сзади и сверху (%d источников)" % omnis.size())

	# Интерфейс депо: интерактивные панели по краям, центр обзора свободен,
	# фон пропускает мышь к камере.
	var coins_label := depot.get_node_or_null("%CoinsLabel") as Label
	var resources_label := depot.get_node_or_null("%ResourcesLabel") as Label
	var exit_button := depot.get_node_or_null("%ExitButton") as Button
	_check(coins_label != null and resources_label != null and exit_button != null,
		"Интерфейс депо: сводка монет/ресурсов и кнопка выхода")
	var ui_root := depot.get_node_or_null("DepotUI/Root") as DepotUI
	var loco_name := depot.get_node_or_null("%LocomotiveName") as Label
	var stats_grid := depot.get_node_or_null("%StatsGrid") as GridContainer
	var tab_buttons := [
		depot.get_node_or_null("%TabEngine"), depot.get_node_or_null("%TabFuel"),
		depot.get_node_or_null("%TabBrakes"), depot.get_node_or_null("%TabRunningGear"),
	]
	_check(ui_root != null and loco_name != null and stats_grid != null
		and depot.get_node_or_null("%CardList") != null and tab_buttons.all(func(b): return b is Button),
		"Интерфейс депо: панель локомотива, характеристики, 4 вкладки категорий и список карточек")
	if ui_root != null and exit_button != null:
		_check(stats_grid.get_child_count() == 18 and loco_name.text == "Локомотив",
			"Панель характеристик показывает 9 строк, название локомотива по умолчанию задано")
		var blocking: Array = []
		var center := Vector2(640, 360)
		var center_covered := false
		for child in depot.find_children("*", "Control", true, false):
			var control := child as Control
			if not control.is_visible_in_tree() or control.mouse_filter == Control.MOUSE_FILTER_IGNORE:
				continue
			blocking.append(control)
			if control.get_global_rect().has_point(center):
				center_covered = true
		_check(ui_root.mouse_filter == Control.MOUSE_FILTER_IGNORE and blocking.size() >= 5 and not center_covered,
			"Интерактивный UI депо не перекрывает центр обзора (%d активных элементов), фон пропускает мышь к камере" % blocking.size())
	_check(coins_label != null and coins_label.text == "Монеты: —" and resources_label != null and resources_label.text == "Ресурсы: —",
		"Без привязки к сессии сводка показывает прочерки")

	depot.queue_free()
	await _process_frames(2)


func _check_depot_camera() -> void:
	print("--- Камера осмотра депо: вращение, зум, лимиты, плавность, коллизия ---")
	var depot := (load("res://scenes/Depot.tscn") as PackedScene).instantiate() as Depot
	root.add_child(depot)
	await _process_frames(2)
	await _physics_frames(2)
	var cam := depot.get_node("DepotCamera") as DepotCamera
	var cam3d := cam.get_node("Camera3D") as Camera3D
	var model := depot.get_node("TrainModel") as Node3D
	var model_box := _subtree_aabb(model, depot)
	var pivot := model.global_position + Vector3(0, cam.look_height, 0)

	_check(cam.target == model and cam3d.current and depot.get_viewport().get_camera_3d() == cam3d,
		"Камера депо — активная, вращается вокруг локомотива")
	_check(_inside_room(cam3d.global_position, 0.05) and _looks_at(cam3d, pivot),
		"Начальная позиция камеры внутри помещения, взгляд на локомотив (%.2f, %.2f, %.2f)" % [cam3d.global_position.x, cam3d.global_position.y, cam3d.global_position.z])
	_check(cam.min_distance >= 5.0 and cam.min_distance < cam.max_distance
		and cam.requested_distance >= cam.min_distance - EPS and cam.requested_distance <= cam.max_distance + EPS,
		"Дистанция камеры ограничена [%.1f; %.1f] м" % [cam.min_distance, cam.max_distance])
	_check(cam.min_pitch_degrees < 0.0 and cam.max_pitch_degrees < 90.0 and cam.max_pitch_degrees > cam.min_pitch_degrees,
		"Вертикальный угол камеры ограничен [%.0f°; %.0f°]" % [cam.min_pitch_degrees, cam.max_pitch_degrees])

	# Вращение мышью и плавность.
	var yaw0 := cam.yaw_degrees
	var pitch0 := cam.pitch_degrees
	var yaw_target_delta := rad_to_deg(-120.0 * cam.mouse_sensitivity)
	var pitch_target_delta := rad_to_deg(60.0 * cam.mouse_sensitivity)
	cam._unhandled_input(_mouse_motion(Vector2(120.0, 60.0)))
	# process_frame испускается до _process узлов: ждём кадр, в котором камера обновится.
	await _process_frames(2)
	var yaw_step := cam.yaw_degrees - yaw0
	var pitch_step := cam.pitch_degrees - pitch0
	_check(yaw_step < -0.2 and pitch_step > 0.1 and absf(yaw_step) < absf(yaw_target_delta) * 0.8,
		"Мышь вращает камеру вокруг локомотива плавно: за кадр %.2f° из %.2f°" % [yaw_step, yaw_target_delta])
	await _process_frames(80)
	_check(absf((cam.yaw_degrees - yaw0) - yaw_target_delta) < 0.1
		and absf((cam.pitch_degrees - pitch0) - pitch_target_delta) < 0.1,
		"Вращение доходит до цели: yaw %.2f°, pitch %.2f°" % [cam.yaw_degrees - yaw0, cam.pitch_degrees - pitch0])
	_check(_inside_room(cam3d.global_position, 0.05) and _looks_at(cam3d, pivot),
		"После вращения камера смотрит на локомотив и остаётся в помещении")

	# Ограничения вертикального угла.
	cam._unhandled_input(_mouse_motion(Vector2(0.0, 100000.0)))
	await _process_frames(80)
	var high_pitch := cam.pitch_degrees
	var high_pos := cam3d.global_position
	_check(absf(high_pitch - cam.max_pitch_degrees) < 0.05 and _inside_room(high_pos, 0.05),
		"Верхний предел наклона %.1f° и потолок не пробиваются (камера y %.2f)" % [high_pitch, high_pos.y])
	cam._unhandled_input(_mouse_motion(Vector2(0.0, -100000.0)))
	await _process_frames(80)
	var low_pitch := cam.pitch_degrees
	var low_pos := cam3d.global_position
	_check(absf(low_pitch - cam.min_pitch_degrees) < 0.05 and _inside_room(low_pos, 0.05),
		"Нижний предел наклона %.1f° и пол не пробиваются (камера y %.2f)" % [low_pitch, low_pos.y])

	# Зум колёсиком: шаг, плавность, пределы.
	var before_zoom := cam.requested_distance
	cam._unhandled_input(_mouse_button(MOUSE_BUTTON_WHEEL_UP))
	await _process_frames(1)
	var mid_zoom := cam.requested_distance
	_check(mid_zoom < before_zoom - 0.01 and mid_zoom > before_zoom - cam.zoom_step + 0.01,
		"Колесо мыши приближает плавно: %.2f → %.2f м за кадр" % [before_zoom, mid_zoom])
	await _process_frames(80)
	_check(absf(cam.requested_distance - (before_zoom - cam.zoom_step)) < 0.02,
		"Приближение доходит до шага %.3f м" % cam.zoom_step)
	for i in 40:
		cam._unhandled_input(_mouse_button(MOUSE_BUTTON_WHEEL_UP))
	await _process_frames(100)
	_check(absf(cam.requested_distance - cam.min_distance) < 0.02 and _inside_room(cam3d.global_position, 0.05),
		"Ближний предел зума %.1f м не нарушается" % cam.min_distance)
	for i in 60:
		cam._unhandled_input(_mouse_button(MOUSE_BUTTON_WHEEL_DOWN))
	await _process_frames(100)
	_check(absf(cam.requested_distance - cam.max_distance) < 0.02 and _inside_room(cam3d.global_position, 0.05),
		"Дальний предел зума %.1f м не нарушается" % cam.max_distance)

	# Коллизия со стенами, потолком и крупным предметом.
	_set_orbit(cam, 90.0, 0.0, cam.max_distance)
	await _process_frames(1)
	var wall_hit_pos := cam3d.global_position
	_check(cam.current_distance < cam.requested_distance - 1.0
		and absf(wall_hit_pos.x - (HALF_X - cam.collision_margin)) < 0.15 and wall_hit_pos.x < HALF_X,
		"Стена останавливает камеру с зазором: x %.2f м при стене %.1f м (дистанция %.2f из %.2f)" % [wall_hit_pos.x, HALF_X, cam.current_distance, cam.requested_distance])
	_set_orbit(cam, -90.0, 0.0, cam.max_distance)
	await _process_frames(1)
	var left_wall_pos := cam3d.global_position
	_check(cam.current_distance < cam.requested_distance - 1.0 and left_wall_pos.x > -HALF_X
		and absf(left_wall_pos.x + (HALF_X - cam.collision_margin)) < 0.15,
		"Противоположная стена также останавливает камеру: x %.2f м" % left_wall_pos.x)
	_set_orbit(cam, 35.0, 70.0, cam.max_distance)
	await _process_frames(1)
	var ceiling_pos := cam3d.global_position
	_check(cam.current_distance < cam.requested_distance - 1.0 and ceiling_pos.y < CEIL_Y - 0.1 and _inside_room(ceiling_pos, 0.05),
		"Потолок останавливает камеру при верхнем наклоне: y %.2f м < %.2f м (дистанция %.2f)" % [ceiling_pos.y, CEIL_Y, cam.current_distance])
	var crate_yaw := rad_to_deg(atan2(8.12, -9.25))
	_set_orbit(cam, crate_yaw, -8.0, cam.max_distance)
	await _process_frames(1)
	var prop_pos := cam3d.global_position
	var crate_box := AABB(Vector3(8.12 - 0.875, FLOOR_Y, -9.25 - 0.875), Vector3(1.75, 1.9, 1.75))
	_check(cam.current_distance < cam.max_distance - 0.5 and not crate_box.has_point(prop_pos) and crate_box.grow(0.05).has_point(prop_pos) == false,
		"Крупный предмет (ящики) останавливает камеру раньше стены: дистанция %.2f м, позиция (%.2f, %.2f, %.2f)" % [cam.current_distance, prop_pos.x, prop_pos.y, prop_pos.z])

	# Круговой обзор: при максимальном отдалении камера никогда не выходит за стены.
	_set_orbit(cam, 0.0, 15.0, cam.max_distance)
	await _process_frames(1)
	var sweep_ok := true
	var sweep_worst := 0.0
	for i in 12:
		_set_orbit(cam, 30.0 * float(i), 15.0, cam.max_distance)
		await _process_frames(1)
		var pos := cam3d.global_position
		sweep_worst = maxf(sweep_worst, maxf(absf(pos.x), absf(pos.z)))
		if not _inside_room(pos, 0.05) or not _looks_at(cam3d, pivot) or cam.current_distance > cam.max_distance + EPS:
			sweep_ok = false
	_check(sweep_ok, "Круговой обзор на максимальном зуме остаётся внутри помещения (макс. |x|,|z| = %.2f)" % sweep_worst)

	# Ближний зум и наклоны не заводят камеру внутрь локомотива.
	var inside_model_ok := true
	for yaw_deg: float in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]:
		for pitch_deg: float in [-8.0, 0.0, 45.0, 70.0]:
			_set_orbit(cam, yaw_deg, pitch_deg, cam.min_distance)
			await _process_frames(1)
			var pos := cam3d.global_position
			if not _inside_room(pos, 0.05) or model_box.grow(0.02).has_point(pos) or not _looks_at(cam3d, pivot):
				inside_model_ok = false
	_check(inside_model_ok, "На ближнем зуме и любых углах камера не входит в локомотив и не выходит за стены")

	# Освобождение и возврат курсора.
	var yaw_before_esc := cam._target_yaw
	cam._unhandled_input(_action_event(&"ui_cancel"))
	_check(cam.get("_mouse_captured") == false, "Esc освобождает курсор для интерфейса")
	cam._unhandled_input(_mouse_motion(Vector2(200.0, 0.0)))
	_check(is_equal_approx(cam._target_yaw, yaw_before_esc), "При освобождённом курсоре мышь не вращает камеру")
	cam._unhandled_input(_mouse_button(MOUSE_BUTTON_LEFT))
	_check(cam.get("_mouse_captured") == true, "Клик по сцене возвращает захват мыши для осмотра")

	depot.queue_free()
	await _process_frames(2)


func _check_game_session() -> void:
	print("--- Переходы «игра ↔ депо» и сохранение состояния сессии ---")
	var game_scene := load("res://scenes/Game.tscn") as PackedScene
	_check(game_scene != null, "Сцена сессии res://scenes/Game.tscn загружается")
	if game_scene == null:
		return
	var session := game_scene.instantiate() as GameSession
	root.add_child(session)
	await _process_frames(2)
	await _physics_frames(2)

	var gameplay := session.get_node_or_null("Gameplay") as Node3D
	_check(session != null and gameplay != null and not session.is_in_depot(),
		"Сессия стартует в игровой сцене с прежними системами внутри")
	if gameplay == null:
		return
	var train := gameplay.get_node_or_null("Train") as TrainController
	var network := gameplay.get_node_or_null("TestNetwork") as TrackNetwork
	var inventory := gameplay.get_node_or_null("Inventory") as ResourceInventory
	var economy := gameplay.get_node_or_null("Economy") as EconomyManager
	var hud := gameplay.get_node_or_null("HUD") as CanvasLayer
	var world_env := gameplay.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var game_camera := gameplay.get_node_or_null("TrainCamera") as TrainCamera
	_check(train != null and network != null and inventory != null and economy != null
		and hud != null and world_env != null and game_camera != null,
		"В игровой сцене на месте поезд, сеть, инвентарь, экономика, HUD и камера")
	if train == null or inventory == null or economy == null or hud == null or world_env == null or game_camera == null:
		session.queue_free()
		await _process_frames(2)
		return
	var game_cam3d := game_camera.get_node("Camera3D") as Camera3D
	_check(session.get_viewport().get_camera_3d() == game_cam3d, "В игре активна камера локомотива TrainCamera")
	_check(economy.coins == 30 and inventory.get_amount(&"coal") == 50 and inventory.get_amount(&"scrap_metal") == 0,
		"Стартовое состояние: 30 монет, 50 угля (стартовый баланс прежний)")

	# Меняем состояние сессии законными операциями: монеты, ресурс, движение поезда.
	economy.add_coins(17, &"test")
	inventory.add(&"scrap_metal", 2, &"test")
	Input.action_press("train_power")
	await _physics_frames(60)
	Input.action_release("train_power")
	Input.action_press("train_brake")
	for i in 300:
		await physics_frame
		if train.speed_mps <= 0.0 and train.throttle <= 0.0:
			break
	Input.action_release("train_brake")
	for i in 120:
		await physics_frame
		if train.brake <= 0.0:
			break
	_check(train.speed_mps == 0.0 and train.brake == 0.0 and train.distance > 0.05,
		"Подготовка состояния: поезд проехал %.3f м и остановлен" % train.distance)
	var coins_before := economy.coins
	var coal_before := inventory.get_amount(&"coal")
	var scrap_before := inventory.get_amount(&"scrap_metal")
	var parts_before := inventory.get_amount(&"spare_parts")
	var tech_before := inventory.get_amount(&"tech_components")
	var train_pos_before := train.global_position
	var train_dist_before := train.distance
	var train_speed_before := train.speed_mps
	var fuel_before := train.fuel.fuel()
	var temp_before := train.engine.temperature
	var segment_before := train.current_segment.segment_id
	var env_before := world_env.environment

	# Вход в депо клавишей M.
	session._unhandled_input(_action_event(&"toggle_depot"))
	await _process_frames(2)
	var depot := session.get_node_or_null("Depot") as Depot
	_check(session.is_in_depot() and depot != null, "M открывает депо")
	if depot == null:
		session.queue_free()
		await _process_frames(2)
		return
	var depot_count := 0
	for child in session.get_children():
		if child.name.begins_with("Depot"):
			depot_count += 1
	_check(depot_count == 1, "В сессии ровно одна сцена депо")
	_check(gameplay.visible == false and not gameplay.can_process() and hud.visible == false and world_env.environment == null,
		"На время депо игровая сцена скрыта, остановлена, HUD выключен, свет игры убран")
	var depot_cam := depot.get_node("DepotCamera") as DepotCamera
	var depot_cam3d := depot_cam.get_node("Camera3D") as Camera3D
	_check(session.get_viewport().get_camera_3d() == depot_cam3d and depot_cam.get("_mouse_captured") == true,
		"В депо активна орбитальная камера депо с захватом мыши")
	var coins_label := depot.get_node("%CoinsLabel") as Label
	var resources_label := depot.get_node("%ResourcesLabel") as Label
	var coal_name := inventory.get_definition(&"coal").display_name
	var scrap_name := inventory.get_definition(&"scrap_metal").display_name
	_check(coins_label.text == "Монеты: %d" % coins_before
		and resources_label.text.contains("%s: %d" % [coal_name, coal_before])
		and resources_label.text.contains("%s: %d" % [scrap_name, scrap_before]),
		"Сводка депо показывает текущие монеты и ресурсы сессии: '%s' / '%s'" % [coins_label.text, resources_label.text])
	_check(session.get_node("Gameplay/Train") == train and session.get_node("Gameplay/Economy") == economy
		and session.get_node("Gameplay/Inventory") == inventory,
		"Ссылки на поезд, экономику и инвентарь сохраняются при входе в депо")

	# Пока открыто депо, игровые системы не тикают.
	await _physics_frames(60)
	await _process_frames(10)
	_check(economy.coins == coins_before and inventory.get_amount(&"coal") == coal_before
		and inventory.get_amount(&"scrap_metal") == scrap_before and inventory.get_amount(&"spare_parts") == parts_before
		and inventory.get_amount(&"tech_components") == tech_before,
		"За время осмотра депо монеты и инвентарь не изменились")
	_check(train.global_position.distance_to(train_pos_before) < EPS and is_equal_approx(train.distance, train_dist_before)
		and is_equal_approx(train.speed_mps, train_speed_before) and train.fuel.fuel() == fuel_before
		and is_equal_approx(train.engine.temperature, temp_before) and train.current_segment.segment_id == segment_before,
		"За время осмотра депо локомотив (позиция, путь, скорость, уголь, температура) не изменился")

	# Выход кнопкой интерфейса.
	var exit_button := depot.get_node("%ExitButton") as Button
	exit_button.pressed.emit()
	await _process_frames(2)
	await _physics_frames(2)
	_check(not session.is_in_depot() and session.get_node_or_null("Depot") == null,
		"Кнопка «Выйти в игру» возвращает в игровую сцену и убирает депо")
	_check(gameplay.visible and gameplay.can_process() and hud.visible and world_env.environment == env_before,
		"Игровая сцена, HUD и окружение восстановлены после выхода из депо")
	_check(session.get_viewport().get_camera_3d() == game_cam3d and game_camera.get("_mouse_captured") == true,
		"После выхода снова активна камера локомотива с захватом мыши")
	_check(economy.coins == coins_before and inventory.get_amount(&"coal") == coal_before
		and inventory.get_amount(&"scrap_metal") == scrap_before and inventory.get_amount(&"spare_parts") == parts_before
		and inventory.get_amount(&"tech_components") == tech_before,
		"После выхода из депо монеты и инвентарь сохранились: %d монет, уголь %d, металлолом %d" % [economy.coins, inventory.get_amount(&"coal"), inventory.get_amount(&"scrap_metal")])
	_check(train.global_position.distance_to(train_pos_before) < EPS and is_equal_approx(train.distance, train_dist_before)
		and is_equal_approx(train.speed_mps, train_speed_before) and train.fuel.fuel() == fuel_before
		and is_equal_approx(train.engine.temperature, temp_before) and train.current_segment.segment_id == segment_before,
		"После выхода из депо локомотив остался на том же месте и в том же состоянии")
	_check(session.get_node("Gameplay/Train") == train and session.get_node("Gameplay/Economy") == economy
		and session.get_node("Gameplay/Inventory") == inventory,
		"После выхода используются те же экземпляры систем (без пересоздания сцены)")

	# Повторный вход и выход клавишей M.
	session._unhandled_input(_action_event(&"toggle_depot"))
	await _process_frames(2)
	var depot2 := session.get_node_or_null("Depot") as Depot
	_check(session.is_in_depot() and depot2 != null and depot2 != depot, "Повторный M снова открывает депо")
	session._unhandled_input(_action_event(&"toggle_depot"))
	await _process_frames(2)
	_check(not session.is_in_depot() and session.get_node_or_null("Depot") == null and gameplay.visible and gameplay.can_process(),
		"Повторный M закрывает депо и возвращает управление игре")
	_check(economy.coins == coins_before and inventory.get_amount(&"coal") == coal_before
		and train.global_position.distance_to(train_pos_before) < EPS and is_equal_approx(train.distance, train_dist_before),
		"После повторного перехода состояние сессии не потеряно")

	# Игра продолжает обновляться после возврата.
	Input.action_press("train_power")
	await _physics_frames(15)
	Input.action_release("train_power")
	_check(train.distance > train_dist_before + 0.0005,
		"После выхода из депо локомотив снова управляется (проехал ещё %.4f м)" % (train.distance - train_dist_before))

	Input.action_release("train_power")
	Input.action_release("train_brake")
	session.queue_free()
	await _process_frames(2)
