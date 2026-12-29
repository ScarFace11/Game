extends SceneTree
## Автопроверка этапа 1 (запуск без окна):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage1_check.gd
## Проверяет разгон, торможение, сопротивление, макс. скорость, конец участка,
## нахождение на рельсах, вращение колёс, камеру и HUD.

const WHEEL_RADIUS := 0.55
const FPS := 60.0
const DT := 1.0 / FPS

var _failures := 0
var _main: Node
var _train: TrainController
var _network: TrackNetwork
var _camera: TrainCamera
var _hud: Hud
var _speed_label: Label
var _power_bar: ProgressBar
var _power_value: Label
var _brake_label: Label


func _initialize() -> void:
	_run()


func _check(ok: bool, message: String) -> void:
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


func _on_rails() -> bool:
	var segment := _train.current_segment
	var expected: Transform3D = segment.global_transform * segment.get_frame(_train.segment_distance)
	return _train.global_position.distance_to(expected.origin) < 0.001 and _train.global_transform.basis.is_equal_approx(expected.basis)


## Суммарная длина маршрута по соединениям по умолчанию от стартового сегмента.
func _default_route_length() -> float:
	var total := 0.0
	var segment := _network.get_start_segment()
	while segment != null:
		total += segment.get_length()
		segment = _network.get_active_next(segment)
	return total


func _run() -> void:
	_main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	_train = _main.get_node("Train") as TrainController
	# Этап 1 проверяет чистую механику движения: расход угля и нагрев двигателя
	# отключены (их проверяет stage3_check.gd).
	_train.fuel.set_physics_process(false)
	_train.engine.set_physics_process(false)
	_network = _main.get_node("TestNetwork") as TrackNetwork
	_camera = _main.get_node("TrainCamera") as TrainCamera
	_hud = _main.get_node("HUD") as Hud
	_speed_label = _hud.get_node("%SpeedLabel") as Label
	_power_bar = _hud.get_node("%PowerBar") as ProgressBar
	_power_value = _hud.get_node("%PowerValue") as Label
	_brake_label = _hud.get_node("%BrakeLabel") as Label
	await _physics_frames(5)
	await _process_frames(3)

	print("--- Связи и начальное состояние ---")
	_check(_action_has_key("train_power", KEY_W) and _action_has_key("train_brake", KEY_S), "Input Map: train_power = W, train_brake = S")
	_check(_camera.target == _train, "Камера получает ссылку на локомотив")
	_check(_hud.train == _train, "HUD получает ссылку на локомотив")
	_check(_train.speed_mps == 0.0 and _train.power == 0.0 and _train.brake == 0.0, "Старт: скорость, мощность и тормоз равны нулю")
	_check(absf(_train.global_position.z + 8.0) < 0.001, "Локомотив стартует на 8-м метре пути (z=%.2f)" % _train.global_position.z)
	_check(_on_rails(), "Локомотив стоит точно на пути")
	_check(_speed_label.text == "Скорость: 0 км/ч" and _power_value.text == "0 %" and _brake_label.text == "Тормоз: выключен",
		"HUD при старте: '%s', '%s', '%s'" % [_speed_label.text, _power_value.text, _brake_label.text])

	print("--- Разгон (W) ---")
	Input.action_press("train_power")
	await physics_frame  # сигнал перед обработкой кадра — ввода ещё нет
	await physics_frame  # состояние после одного обработанного физического кадра
	var v_after_one := _train.speed_mps
	var step_limit := _train.max_acceleration * DT + 0.0002
	_check(v_after_one > 0.0 and v_after_one <= step_limit, "За 1 кадр скорость выросла плавно (%.4f м/с, предел %.4f)" % [v_after_one, step_limit])
	_check(_train.power > 0.0 and _train.power < 1.0, "Мощность растёт постепенно (%.2f за кадр)" % _train.power)

	var frames := 0
	var max_step := 0.0
	var prev := _train.speed_mps
	var reached_time := -1.0
	var max_kmh := 0.0
	var left_rails := false
	while frames < int(60.0 * FPS):
		await physics_frame
		frames += 1
		var v := _train.speed_mps
		max_step = maxf(max_step, absf(v - prev))
		prev = v
		max_kmh = maxf(max_kmh, _train.speed_kmh)
		if not _on_rails():
			left_rails = true
		if _train.speed_kmh >= _train.max_speed_kmh - 0.001:
			reached_time = frames / FPS
			break
	_check(reached_time > 5.0 and reached_time < 45.0, "Разгон до максимума занимает %.1f с (постепенно)" % reached_time)
	_check(max_step <= step_limit, "Максимальный прирост скорости за кадр %.4f <= %.4f (нет мгновенного разгона)" % [max_step, step_limit])
	_check(not left_rails, "Во время разгона локомотив не сходил с пути")
	_check(_train.power == 1.0, "При удержании W мощность достигает 100 %")

	await _physics_frames(120)
	_check(absf(_train.speed_kmh - _train.max_speed_kmh) < 0.001 and max_kmh <= _train.max_speed_kmh + 1e-6,
		"Скорость ограничена максимумом %.0f км/ч (сейчас %.2f)" % [_train.max_speed_kmh, _train.speed_kmh])
	await _process_frames(3)
	_check(_speed_label.text == "Скорость: %d км/ч" % roundi(_train.speed_kmh), "HUD показывает скорость: '%s'" % _speed_label.text)
	_check(roundi(_power_bar.value) == 100 and _power_value.text == "100 %", "HUD показывает мощность 100 %")

	print("--- Выбег (клавиши отпущены) ---")
	var distance_before := _train.distance
	Input.action_release("train_power")
	await physics_frame  # сигнал перед обработкой кадра — ввода ещё нет
	await physics_frame  # состояние после одного обработанного физического кадра
	var coast_start := _train.speed_kmh
	_check(_train.power < 1.0, "После отпускания W мощность снижается (%.2f)" % _train.power)
	await _physics_frames(89)
	_check(_train.power == 0.0, "Через 1.5 с мощность равна 0")
	var coast_kmh := _train.speed_kmh
	_check(coast_kmh < coast_start and coast_kmh > coast_start - 8.0, "Сопротивление плавно снижает скорость: %.1f -> %.1f км/ч за 1.5 с" % [coast_start, coast_kmh])
	await _physics_frames(300)
	var coast_after := _train.speed_kmh
	_check(coast_after < coast_kmh - 3.0 and coast_after > 0.0, "На выбеге скорость продолжает падать без скачков: %.1f км/ч через 5 с" % coast_after)
	_check(_train.distance > distance_before, "Поезд движется вперёд по пути (пройдено %.1f м)" % _train.distance)
	_check(_on_rails(), "На выбеге локомотив остаётся на рельсах")

	print("--- Торможение (S) ---")
	var coast_drop := coast_kmh - coast_after
	Input.action_press("train_brake")
	await _physics_frames(60)
	_check(_train.brake == 1.0, "При удержании S торможение достигает 100 %")
	var braking_kmh := _train.speed_kmh
	_check(coast_kmh - braking_kmh > coast_drop * 0.9, "Тормоз замедляет сильнее сопротивления: %.1f км/ч за 1 с" % (coast_kmh - braking_kmh))
	await _process_frames(3)
	_check(_brake_label.text == "Тормоз: 100 %", "HUD показывает торможение: '%s'" % _brake_label.text)

	var brake_frames := 0
	while _train.speed_mps > 0.0 and brake_frames < int(30.0 * FPS):
		await physics_frame
		brake_frames += 1
	_check(_train.speed_mps == 0.0, "Тормоз останавливает поезд за %.1f с" % (brake_frames / FPS))
	var stop_distance := _train.distance
	await _physics_frames(60)
	_check(_train.speed_mps == 0.0 and _train.distance == stop_distance, "На стоянке поезд не катится назад (скорость 0, дистанция неизменна)")
	_check(_on_rails(), "После торможения локомотив на рельсах")

	Input.action_release("train_brake")
	await _physics_frames(90)
	await _process_frames(3)
	_check(_train.brake == 0.0 and _brake_label.text == "Тормоз: выключен", "Тормоз отпущен, HUD: '%s'" % _brake_label.text)

	print("--- Вращение колёс ---")
	var wheels := _train.get_node("Model/Wheels").get_children()
	var angles_before := {}
	for wheel in wheels:
		angles_before[wheel.name] = (wheel as Node3D).rotation.x
	var start_distance := _train.distance
	Input.action_press("train_power")
	await _physics_frames(180)
	Input.action_release("train_power")
	Input.action_press("train_brake")
	await _physics_frames(240)
	Input.action_release("train_brake")
	await _physics_frames(90)
	await _process_frames(2)
	var travelled := _train.distance - start_distance
	var expected_angle := -travelled / WHEEL_RADIUS
	# rotation.x возвращает угол, свёрнутый в (-PI, PI], поэтому сравниваем по модулю 2*PI.
	var all_rotated := true
	for wheel in wheels:
		var delta_angle: float = (wheel as Node3D).rotation.x - float(angles_before[wheel.name])
		var diff := wrapf(delta_angle - expected_angle, -PI, PI)
		if absf(diff) > 0.05:
			all_rotated = false
			print("  колесо %s: %.3f, ожидалось %.3f" % [wheel.name, delta_angle, wrapf(expected_angle, -PI, PI)])
	_check(all_rotated and travelled > 2.0, "Все %d колёс вращаются по пройденному пути (%.1f м, угол %.1f рад)" % [wheels.size(), travelled, expected_angle])
	var frozen_angle := (wheels[0] as Node3D).rotation.x
	await _physics_frames(60)
	await _process_frames(2)
	_check((wheels[0] as Node3D).rotation.x == frozen_angle, "На стоянке колёса не вращаются")
	_check(_on_rails(), "После второй поездки локомотив на рельсах")

	print("--- Камера ---")
	var rig_pos := _camera.global_position
	var pivot := _train.global_position + Vector3(0.0, _camera.look_height, 0.0)
	var offset := rig_pos - pivot
	_check(offset.z > 0.0 and offset.y > 0.0, "Камера позади (z+%.1f) и выше локомотива (y+%.1f)" % [offset.z, offset.y])
	_check(absf(offset.length() - _camera.distance) < 0.05, "Начальная дистанция камеры %.2f м" % offset.length())

	# В headless-режиме события мыши не доставляются окном, поэтому
	# проверяем обработчик камеры напрямую теми же событиями.
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(200.0, 0.0)
	_camera._unhandled_input(motion)
	await _process_frames(3)
	var rotated_offset := _camera.global_position - pivot
	_check(absf(rotated_offset.x) > 0.5 and absf(rotated_offset.length() - _camera.distance) < 0.05, "Мышь вращает камеру вокруг поезда (смещение по X %.2f м)" % rotated_offset.x)

	# Вертикаль инвертирована: мышь вниз поднимает камеру, мышь вверх — опускает.
	var pitch_down := InputEventMouseMotion.new()
	pitch_down.relative = Vector2(0.0, 100000.0)
	_camera._unhandled_input(pitch_down)
	await _process_frames(3)
	var high := _camera.global_position - pivot
	var high_pitch := rad_to_deg(asin(clampf(high.y / high.length(), -1.0, 1.0)))
	_check(high_pitch <= _camera.max_pitch_degrees + 0.05 and high_pitch > _camera.max_pitch_degrees - 0.5, "Мышь вниз поднимает камеру до предела: %.1f° (макс %.0f°)" % [high_pitch, _camera.max_pitch_degrees])
	var pitch_up := InputEventMouseMotion.new()
	pitch_up.relative = Vector2(0.0, -100000.0)
	_camera._unhandled_input(pitch_up)
	await _process_frames(3)
	var low := _camera.global_position - pivot
	var low_pitch := rad_to_deg(asin(clampf(low.y / low.length(), -1.0, 1.0)))
	_check(low_pitch >= _camera.min_pitch_degrees - 0.05 and low_pitch < _camera.min_pitch_degrees + 0.5, "Мышь вверх опускает камеру до предела: %.1f° (мин %.0f°)" % [low_pitch, _camera.min_pitch_degrees])

	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	_camera._unhandled_input(wheel_up)
	await _process_frames(2)
	_check(_camera.current_distance < _camera.distance and _camera.current_distance > _camera.distance - 1.0, "Приближение плавное: за 2 кадра %.2f -> %.2f м" % [_camera.distance, _camera.current_distance])
	for i in 30:
		_camera._unhandled_input(wheel_up)
	await _process_frames(120)
	_check(absf(_camera.current_distance - _camera.min_distance) < 0.05, "Приближение ограничено минимумом %.0f м (сейчас %.2f)" % [_camera.min_distance, _camera.current_distance])
	_check(_camera.global_position.distance_to(pivot) >= _camera.min_distance - 0.05, "Камера не подходит ближе минимума")
	var wheel_down := InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	for i in 30:
		_camera._unhandled_input(wheel_down)
	await _process_frames(120)
	_check(absf(_camera.current_distance - _camera.max_distance) < 0.05, "Отдаление ограничено максимумом %.0f м (сейчас %.2f)" % [_camera.max_distance, _camera.current_distance])
	for i in 7:
		_camera._unhandled_input(wheel_up)
	await _process_frames(120)

	# Возвращаем камеру в исходный ракурс для проверки плавности на ходу.
	var yaw_back := InputEventMouseMotion.new()
	yaw_back.relative = Vector2(-200.0, 0.0)
	_camera._unhandled_input(yaw_back)
	await _process_frames(2)
	var pitch_back := InputEventMouseMotion.new()
	pitch_back.relative = Vector2(0.0, 100000.0)
	_camera._unhandled_input(pitch_back)
	await _process_frames(3)

	Input.action_press("train_power")
	await _physics_frames(600)
	var max_camera_step := 0.0
	var prev_cam := _camera.global_position
	for i in 60:
		await physics_frame
		var now_cam := _camera.global_position
		max_camera_step = maxf(max_camera_step, now_cam.distance_to(prev_cam))
		prev_cam = now_cam
	Input.action_release("train_power")
	_check(max_camera_step < 1.0, "Камера движется плавно на ходу (макс. шаг %.3f м за кадр)" % max_camera_step)
	_check(_camera.global_position.z > _train.global_position.z, "Камера удерживается позади движущегося поезда")

	print("--- Конец участка ---")
	Input.action_press("train_power")
	# distance — пройденный путь от старта, поэтому конец маршрута на start_distance меньше.
	var length := _default_route_length() - _train.start_distance
	var end_frames := 0
	var end_rails_ok := true
	while _train.distance < length - 0.001 and end_frames < int(180.0 * FPS):
		await physics_frame
		end_frames += 1
		if not _on_rails():
			end_rails_ok = false
	_check(absf(_train.distance - length) < 0.001 and _train.speed_mps == 0.0, "На конце участка (%.0f м) поезд остановлен (t=%.1f с)" % [length, end_frames / FPS])
	_check(end_rails_ok, "На всём пути до конца участка локомотив не сходил с рельсов")
	await _physics_frames(60)
	_check(absf(_train.distance - length) < 0.001 and _train.speed_mps == 0.0, "У конца участка поезд остаётся на месте даже при нажатом W")
	_check(_on_rails(), "В конце участка локомотив на рельсах (z=%.1f)" % _train.global_position.z)
	Input.action_release("train_power")
	Input.action_release("train_brake")

	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены")
	else:
		print("ИТОГ: провалено проверок: %d" % _failures)
	quit(1 if _failures > 0 else 0)
