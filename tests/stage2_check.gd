extends SceneTree
## Автопроверка этапа 2 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage2_check.gd
## Проверяет сеть сегментов, валидацию стыков, визуал пути, движение по прямым,
## поворотам, подъёмам и спускам, переходы между сегментами без скачков и потери
## скорости, обе ветки развилки, управление A/D/E, HUD, камеру, колёса и отладку.

## Частота физики: по умолчанию 60, переопределяется аргументом `-- --fps=30`.
var _fps := 60.0
var _dt := 1.0 / 60.0
var _max_frames := 120 * 60
const WHEEL_RADIUS := 0.55
const ROUTE_A: Array[StringName] = [&"start", &"left_turn", &"straight_after_left", &"climb", &"right_turn", &"to_junction", &"descent_left", &"end_left"]
const ROUTE_B: Array[StringName] = [&"start", &"left_turn", &"straight_after_left", &"climb", &"right_turn", &"to_junction", &"combined_right", &"end_right"]

var _failures := 0
var _checks := 0


## Статистика одного заезда: шаги положения/ориентации/камеры, ошибка
## нахождения на пути, наклоны и посещённые сегменты.
class RouteStats:
	var max_pos_step := 0.0
	var max_orientation_step := 0.0
	var max_frame_error := 0.0
	var max_camera_step := 0.0
	var max_speed_step := 0.0
	var visited: Array[StringName] = []
	var entry_speeds: Dictionary = {}
	var climb_max_pitch := 0.0
	var descent_max_pitch := 0.0
	var combined_max_descent := 0.0
	var left_turn_min_fx := 1.0
	var right_turn_max_fx := -1.0
	var _prev_position := Vector3.ZERO
	var _prev_basis := Basis.IDENTITY
	var _prev_camera := Vector3.ZERO
	var _prev_speed := 0.0
	var _prev_frame := -1

	func sample(train: TrainController, camera: TrainCamera) -> void:
		var frame := Engine.get_physics_frames()
		var segment := train.current_segment
		var frame_expected := segment.global_transform * segment.get_frame(train.segment_distance)
		max_frame_error = maxf(max_frame_error, train.global_position.distance_to(frame_expected.origin))
		var basis := train.global_transform.basis
		var speed := train.speed_mps
		if _prev_frame >= 0 and frame == _prev_frame + 1:
			max_pos_step = maxf(max_pos_step, train.global_position.distance_to(_prev_position))
			max_camera_step = maxf(max_camera_step, camera.global_position.distance_to(_prev_camera))
			var forward_angle := rad_to_deg((-_prev_basis.z).angle_to(-basis.z))
			var up_angle := rad_to_deg(_prev_basis.y.angle_to(basis.y))
			max_orientation_step = maxf(max_orientation_step, maxf(forward_angle, up_angle))
			if speed > 0.0:
				# Остановка в тупике исключена: там скорость сбрасывается намеренно.
				max_speed_step = maxf(max_speed_step, absf(speed - _prev_speed))
		var id := segment.segment_id
		if visited.is_empty() or visited[visited.size() - 1] != id:
			visited.append(id)
			entry_speeds[id] = speed
		var forward := -basis.z
		match id:
			&"climb":
				climb_max_pitch = maxf(climb_max_pitch, forward.y)
			&"descent_left":
				descent_max_pitch = maxf(descent_max_pitch, -forward.y)
			&"combined_right":
				combined_max_descent = maxf(combined_max_descent, -forward.y)
			&"left_turn":
				left_turn_min_fx = minf(left_turn_min_fx, forward.x)
			&"right_turn":
				right_turn_max_fx = maxf(right_turn_max_fx, forward.x)
		_prev_position = train.global_position
		_prev_basis = basis
		_prev_camera = camera.global_position
		_prev_speed = speed
		_prev_frame = frame


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fps="):
			_fps = float(arg.trim_prefix("--fps="))
	_dt = 1.0 / _fps
	_max_frames = int(120.0 * _fps)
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


## Предел шага камеры за кадр: скорость × больший из шагов (физика/рендер) + запас.
func camera_step_limit(train: TrainController) -> float:
	return train.max_speed_kmh / 3.6 * maxf(_dt, 1.0 / _fps) * 1.3 + 0.02


func _press(train: TrainController, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	train._unhandled_input(event)


func _make_curve(from: Vector3, to: Vector3) -> Curve3D:
	var curve := Curve3D.new()
	var direction := to - from
	curve.add_point(from, Vector3.ZERO, direction / 3.0)
	curve.add_point(to, -direction / 3.0, Vector3.ZERO)
	return curve


func _instantiate_main() -> Node:
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	return main


func _run() -> void:
	await _check_network()
	await _run_route_a()
	await _run_route_b()
	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены (%d)" % _checks)
	else:
		print("ИТОГ: провалено проверок: %d из %d" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


func _check_network() -> void:
	print("--- Сеть, стыки и визуал пути ---")
	_check(_action_has_key("train_switch_prev", KEY_A) and _action_has_key("train_switch_next", KEY_D)
		and _action_has_key("train_confirm", KEY_E) and _action_has_key("debug_toggle", KEY_F3),
		"Input Map: A/D — стрелки, E — подтверждение, F3 — отладка")
	var main := _instantiate_main()
	await _physics_frames(2)
	await _process_frames(2)
	var network := main.get_node("TestNetwork") as TrackNetwork
	var train := main.get_node("Train") as TrainController
	# Проверка этапа 2 — чистая механика пути: расход угля и нагрев отключены
	# (они проверяются в stage3_check.gd).
	train.fuel.set_physics_process(false)
	train.engine.set_physics_process(false)
	var camera := main.get_node("TrainCamera") as TrainCamera
	var hud := main.get_node("HUD") as Hud
	# Фактический шаг физики (при --fixed-fps 144 физика всё равно идёт с 60 Гц).
	_dt = train.get_physics_process_delta_time()
	print("Шаг физики: %.5f с (%.0f Гц), кадров в прогоне до %d" % [_dt, 1.0 / _dt, _max_frames])
	_check(train.network == network and camera.target == train and hud.train == train, "Ссылки сцены: поезд ↔ сеть, камера, HUD")
	_check(network.get_connection_errors().is_empty(), "Сеть построена без ошибок соединений: %s" % [network.get_connection_errors()])
	var segments := network.get_segments()
	_check(segments.size() == 10, "В тестовой сети %d сегментов" % segments.size())
	var junction := network.get_segment(&"to_junction")
	_check(network.is_junction(junction) and network.get_choice_count(junction) == 2, "Развилка to_junction имеет 2 направления")
	_check(network.get_active_next(junction) == network.get_segment(&"descent_left"), "По умолчанию выбрана первая ветка (спуск прямо)")
	_check(network.get_active_next(network.get_segment(&"end_left")) == null, "Тупик не имеет следующего сегмента")
	var ids: Array[StringName] = []
	for segment in segments:
		ids.append(segment.segment_id)
	for required: StringName in [&"start", &"left_turn", &"right_turn", &"climb", &"descent_left", &"combined_right", &"end_left", &"end_right"]:
		_check(ids.has(required), "Есть сегмент '%s'" % required)

	# Проверка стыков: расхождение точек и направлений на всех соединениях.
	var max_gap := 0.0
	var max_angle := 0.0
	var links := 0
	for segment in segments:
		for next in network.get_outgoing(segment):
			links += 1
			max_gap = maxf(max_gap, segment.get_end_point().distance_to(next.get_start_point()))
			max_angle = maxf(max_angle, rad_to_deg(segment.get_end_forward().angle_to(next.get_start_forward())))
	_check(links == 9 and max_gap < 0.001 and max_angle < 0.05, "Все %d стыков совпадают: зазор ≤ %.4f м, угол ≤ %.3f°" % [links, max_gap, max_angle])

	# Визуал вдоль кривой.
	var all_visuals_ok := true
	var sleepers_total := 0
	var rails_vertices := 0
	for segment in segments:
		var visual := segment.get_node_or_null("Visual")
		if visual == null:
			all_visuals_ok = false
			continue
		for child_name: String in ["Rails", "Ballast", "Shoulder", "Sleepers"]:
			if visual.get_node_or_null(child_name) == null:
				all_visuals_ok = false
		var rails := visual.get_node_or_null("Rails") as MeshInstance3D
		var sleepers := visual.get_node_or_null("Sleepers") as MultiMeshInstance3D
		if rails == null or rails.mesh == null or sleepers == null or sleepers.multimesh == null:
			all_visuals_ok = false
			continue
		rails_vertices += (rails.mesh as ArrayMesh).surface_get_array_len(0)
		sleepers_total += sleepers.multimesh.instance_count
	_check(all_visuals_ok and rails_vertices > 20000, "У всех сегментов есть рельсы, шпалы, балласт и обочина (вершин рельсов: %d)" % rails_vertices)
	_check(sleepers_total > 800, "Шпалы расставлены вдоль всех кривых (%d шт.)" % sleepers_total)

	# Валидация стыков: несовместимые соединения отклоняются.
	var start_segment := network.get_segment(&"start")
	var end_frame := start_segment.get_end_global_frame()
	var start_frame := start_segment.get_start_global_frame()
	_check(not network.validate_join(end_frame, start_frame).is_empty(), "Стык с разрывом отклоняется")
	var turned := Transform3D(Basis(Vector3.UP, PI * 0.5), end_frame.origin)
	_check(not network.validate_join(end_frame, turned).is_empty(), "Стык со встречным/повёрнутым направлением отклоняется")
	_check(network.validate_join(end_frame, network.get_segment(&"left_turn").get_start_global_frame()).is_empty(), "Реальный стык проходит проверку")

	# Сеть с заведомо плохим соединением: связь не создаётся (ошибка в логе ожидаема).
	print("  (следующая строка ERROR ожидаема: проверка отклонения плохого стыка)")
	var bad_network := TrackNetwork.new()
	var seg_a := TrackSegment.new()
	seg_a.name = "A"
	seg_a.segment_id = &"a"
	seg_a.curve = _make_curve(Vector3.ZERO, Vector3(0.0, 0.0, -10.0))
	var seg_b := TrackSegment.new()
	seg_b.name = "B"
	seg_b.segment_id = &"b"
	seg_b.curve = _make_curve(Vector3(5.0, 0.0, 0.0), Vector3(5.0, 0.0, -10.0))
	seg_a.next_segment_paths = [NodePath("../B")]
	bad_network.add_child(seg_a)
	bad_network.add_child(seg_b)
	root.add_child(bad_network)
	await _physics_frames(1)
	_check(bad_network.get_connection_errors().size() == 1 and bad_network.get_outgoing(seg_a).is_empty()
		and bad_network.get_active_next(seg_a) == null and seg_a.get_end_point().distance_to(seg_b.get_start_point()) > 4.0,
		"Несовместимое соединение отклонено: поезд не попадёт на другой конец карты")
	bad_network.queue_free()
	await _process_frames(1)

	# Отладочный вид: выключен по умолчанию, включается параметром и клавишей F3.
	_check(not network.is_debug_enabled() and network.get_node_or_null("Debug") == null, "Отладка по умолчанию выключена")
	network.set_debug_enabled(true)
	var debug_view := network.get_node_or_null("Debug")
	_check(debug_view != null and debug_view.get_child_count() > 40, "Отладочный вид включён параметром (%d маркеров)" % (debug_view.get_child_count() if debug_view != null else 0))
	_seg_only_debug(network)
	network._unhandled_input(_action_event("debug_toggle"))
	_check(not network.is_debug_enabled(), "F3 выключает отладочный вид")
	network._unhandled_input(_action_event("debug_toggle"))
	_check(network.is_debug_enabled(), "F3 включает отладочный вид")
	network.set_debug_enabled(false)
	await _process_frames(2)
	_check(network.get_node_or_null("Debug") == null, "Отладочный узел удалён после выключения")

	# HUD при старте и отсутствие переключения вне зоны развилки.
	_check(network.get_outgoing(start_segment).size() == 1, "Стартовый сегмент не является развилкой")
	_press(train, "train_switch_next")
	_check(network.get_selected_index(junction) == 0 and network.get_confirmed_index(junction) == 0, "Вне зоны развилки выбор не меняется")
	main.queue_free()
	await _process_frames(2)


func _action_event(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _seg_only_debug(network: TrackNetwork) -> void:
	network.select_relative(network.get_segment(&"to_junction"), 1)
	network.confirm_selection(network.get_segment(&"to_junction"))
	_check(network.is_debug_enabled(), "Отладочный вид обновляется при переключении стрелки без ошибок")
	network.reset_junction(network.get_segment(&"to_junction"))


func _run_route_a() -> void:
	print("--- Маршрут A: ветка по умолчанию (прямо — спуск) ---")
	var main := _instantiate_main()
	await _physics_frames(2)
	await _process_frames(2)
	var network := main.get_node("TestNetwork") as TrackNetwork
	var train := main.get_node("Train") as TrainController
	# Проверка этапа 2 — чистая механика пути: расход угля и нагрев отключены
	# (они проверяются в stage3_check.gd).
	train.fuel.set_physics_process(false)
	train.engine.set_physics_process(false)
	var camera := main.get_node("TrainCamera") as TrainCamera
	var hud := main.get_node("HUD") as Hud
	var panel := hud.get_node("%JunctionPanel") as PanelContainer
	var speed_label := hud.get_node("%SpeedLabel") as Label
	var power_value := hud.get_node("%PowerValue") as Label
	var brake_label := hud.get_node("%BrakeLabel") as Label
	_check(train.current_segment.segment_id == &"start" and is_equal_approx(train.segment_distance, 8.0), "Старт: сегмент start, 8-й метр")
	_check(train.global_position.distance_to(Vector3(0.0, 0.0, -8.0)) < 0.001 and camera.global_position.z > train.global_position.z, "Локомотив на рельсах, камера позади")
	_check(not panel.visible and speed_label.text == "Скорость: 0 км/ч" and power_value.text == "0 %" and brake_label.text == "Тормоз: выключен",
		"HUD при старте: скорость 0, мощность 0 %%, тормоз выключен, панель развилки скрыта")
	var wheels := train.get_node("Model/Wheels").get_children()
	var start_wheels := {}
	for wheel in wheels:
		start_wheels[wheel.name] = (wheel as Node3D).rotation.x
	var deadline := network.get_segment(&"end_left")
	Input.action_press("train_power")
	var stats := RouteStats.new()
	var frames := 0
	while frames < _max_frames:
		await physics_frame
		frames += 1
		stats.sample(train, camera)
		if train.current_segment == deadline and train.speed_mps == 0.0 and train.segment_distance >= deadline.get_length() - 0.0001:
			break
	var step_limit := train.max_speed_kmh / 3.6 * _dt + 0.003
	_check(frames < _max_frames, "Поезд доехал до тупика левой ветки (%.1f с)" % (frames * _dt))
	_check(stats.visited == ROUTE_A, "Пройдены все сегменты ветки A: %s" % [stats.visited])
	_check(stats.max_pos_step <= step_limit, "Нет телепортаций: макс. шаг %.4f м ≤ %.4f м (скорость × _dt)" % [stats.max_pos_step, step_limit])
	_check(stats.max_orientation_step < 1.0, "Нет скачков ориентации: макс. %.3f°/кадр (стыки и кривые)" % stats.max_orientation_step)
	_check(stats.max_frame_error < 0.001, "Локомотив точно на кривой: макс. отклонение %.5f м" % stats.max_frame_error)
	_check(stats.max_speed_step <= train.max_acceleration * _dt + 0.001, "Скорость меняется плавно и сохраняется на стыках: макс. шаг %.4f м/с" % stats.max_speed_step)
	var min_entry := 1000.0
	for i in range(1, stats.visited.size()):
		var id: StringName = stats.visited[i]
		min_entry = minf(min_entry, float(stats.entry_speeds[id]))
	_check(min_entry > 8.0, "При переходе между сегментами скорость не сбрасывается (мин. на входе %.1f м/с)" % min_entry)
	_check(stats.climb_max_pitch > 0.03, "На подъёме локомотив наклоняется вверх (sin угла %.3f)" % stats.climb_max_pitch)
	_check(stats.descent_max_pitch > 0.03, "На спуске локомотив наклоняется вниз (sin угла %.3f)" % stats.descent_max_pitch)
	_check(stats.left_turn_min_fx < -0.65, "На левом повороте локомотив поворачивает налево (forward.x %.2f)" % stats.left_turn_min_fx)
	_check(stats.right_turn_max_fx > -0.05, "На правом повороте локомотив возвращается к -Z (forward.x %.2f)" % stats.right_turn_max_fx)
	var camera_limit := camera_step_limit(train)
	_check(stats.max_camera_step < camera_limit, "Камера следует плавно: макс. шаг %.3f м/кадр ≤ %.3f" % [stats.max_camera_step, camera_limit])
	var cam_offset := camera.global_position - train.global_position
	_check(cam_offset.length() < 40.0, "Камера удерживается рядом с поездом (%.1f м)" % cam_offset.length())
	var expected_travel := train.distance
	var expected_angle := -expected_travel / WHEEL_RADIUS
	var wheels_ok := true
	for wheel in wheels:
		var current: float = (wheel as Node3D).rotation.x
		var delta_angle: float = current - float(start_wheels[wheel.name])
		if absf(wrapf(delta_angle - expected_angle, -PI, PI)) > 0.05:
			wheels_ok = false
	_check(wheels_ok and expected_travel > 600.0, "Колёса вращаются по пройденному пути (%.1f м)" % expected_travel)
	await _process_frames(3)
	_check(speed_label.text == "Скорость: 0 км/ч" and power_value.text == "100 %" and not panel.visible,
		"HUD в тупике: '%s', мощность '%s', панель развилки скрыта" % [speed_label.text, power_value.text])
	Input.action_release("train_power")
	_check(not network.is_junction(train.current_segment) and network.get_active_next(train.current_segment) == null, "В тупике следующий сегмент отсутствует")
	main.queue_free()
	await _process_frames(2)


func _run_route_b() -> void:
	print("--- Маршрут B: переключение развилки A/D/E на правую ветку ---")
	var main := _instantiate_main()
	await _physics_frames(2)
	await _process_frames(2)
	var network := main.get_node("TestNetwork") as TrackNetwork
	var train := main.get_node("Train") as TrainController
	# Проверка этапа 2 — чистая механика пути: расход угля и нагрев отключены
	# (они проверяются в stage3_check.gd).
	train.fuel.set_physics_process(false)
	train.engine.set_physics_process(false)
	var camera := main.get_node("TrainCamera") as TrainCamera
	var hud := main.get_node("HUD") as Hud
	var panel := hud.get_node("%JunctionPanel") as PanelContainer
	var title := hud.get_node("%JunctionTitle") as Label
	var choices := hud.get_node("%JunctionChoices") as RichTextLabel
	var junction := network.get_segment(&"to_junction")
	var deadline := network.get_segment(&"end_right")
	Input.action_press("train_power")
	var stats := RouteStats.new()
	var frames := 0
	var pre_zone_checked := false
	var zone_checked := false
	while frames < _max_frames:
		await physics_frame
		frames += 1
		stats.sample(train, camera)
		if not pre_zone_checked and train.current_segment == junction:
			pre_zone_checked = true
			_press(train, "train_switch_next")
			_press(train, "train_confirm")
			_check(network.get_selected_index(junction) == 0 and network.get_confirmed_index(junction) == 0,
				"До входа в зону развилки (%.0f м) A/D/E игнорируются" % (junction.get_length() - train.segment_distance))
			await _process_frames(2)
			_check(not panel.visible, "Панель развилки скрыта вне зоны переключения")
		if not zone_checked and train.approaching_junction() == junction:
			zone_checked = true
			await _process_frames(2)
			_check(panel.visible and title.text.begins_with("Развилка"), "Панель развилки появилась: '%s'" % title.text)
			_check(choices.text.contains("Прямо — спуск") and choices.text.contains("Направо — поворот и спуск"),
				"HUD показывает оба доступных направления")
			_press(train, "train_switch_prev")
			_check(network.get_selected_index(junction) == 1, "A переключает выбор на предыдущее направление (1)")
			_press(train, "train_switch_next")
			_check(network.get_selected_index(junction) == 0, "D переключает выбор на следующее направление (0)")
			_press(train, "train_switch_next")
			_check(network.get_selected_index(junction) == 1 and network.get_confirmed_index(junction) == 0,
				"Выбор смещён на правую ветку, но ещё не подтверждён")
			_press(train, "train_confirm")
			_check(network.get_confirmed_index(junction) == 1, "E подтверждает выбранную ветку")
			await _process_frames(2)
			_check(choices.text.contains("Направо — поворот и спуск (подтверждено)") and choices.text.contains("[color=#ffd166]> Направо"),
				"HUD подсвечивает выбранную и подтверждённую ветку")
			for i in 20:
				await physics_frame
				stats.sample(train, camera)
			_check(network.get_confirmed_index(junction) == 1 and train.approaching_junction() == junction,
				"Подтверждённый выбор сохраняется до прохождения развилки")
		if train.current_segment == deadline and train.speed_mps == 0.0 and train.segment_distance >= deadline.get_length() - 0.0001:
			break
	var step_limit := train.max_speed_kmh / 3.6 * _dt + 0.003
	var camera_limit := camera_step_limit(train)
	_check(frames < _max_frames, "Поезд доехал до тупика правой ветки (%.1f с)" % (frames * _dt))
	_check(pre_zone_checked and zone_checked, "Оба этапа проверки развилки выполнены")
	_check(stats.visited == ROUTE_B, "Пройдены сегменты выбранной ветки B: %s" % [stats.visited])
	_check(not stats.visited.has(&"descent_left") and not stats.visited.has(&"end_left"), "Левая ветка не затронута")
	_check(stats.max_pos_step <= step_limit, "Ветка B без телепортаций: макс. шаг %.4f м ≤ %.4f м" % [stats.max_pos_step, step_limit])
	_check(stats.max_orientation_step < 1.0, "Ветка B без скачков ориентации: макс. %.3f°/кадр" % stats.max_orientation_step)
	_check(stats.max_frame_error < 0.001, "Ветка B: локомотив точно на кривой (макс. отклонение %.5f м)" % stats.max_frame_error)
	_check(stats.max_speed_step <= train.max_acceleration * _dt + 0.001, "Ветка B: скорость сохраняется на стыках (макс. шаг %.4f м/с)" % stats.max_speed_step)
	_check(stats.combined_max_descent > 0.03, "Комбинированный участок: поворот с наклоном вниз (sin %.3f)" % stats.combined_max_descent)
	var combined := network.get_segment(&"combined_right")
	var combined_end_forward := combined.get_end_forward()
	_check(combined_end_forward.x > 0.7 and absf(combined.get_start_point().y - 8.0) < 0.01 and absf(combined.get_end_point().y) < 0.01,
		"Комбинированный участок: поворот направо на 50° со спуском 8 → 0 м")
	_check(not is_equal_approx(network.get_segment(&"descent_left").get_length(), combined.get_length()), "Ветви развилки различаются геометрией и длиной")
	_check(network.get_selected_index(junction) == 0 and network.get_confirmed_index(junction) == 0,
		"После прохождения развилки выбор сброшен")
	_check(stats.max_camera_step < camera_limit, "Ветка B: камера движется плавно (макс. шаг %.3f м/кадр ≤ %.3f)" % [stats.max_camera_step, camera_limit])
	await _process_frames(3)
	_check(not panel.visible and train.global_position.distance_to(deadline.get_end_point()) < 0.01,
		"Панель развилки скрыта после прохождения; поезд в тупике правой ветки")
	Input.action_release("train_power")
	Input.action_release("train_brake")
	main.queue_free()
	await _process_frames(2)
