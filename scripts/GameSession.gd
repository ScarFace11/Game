class_name GameSession
extends Node
## Корневая сессия игры: держит игровую сцену и депо и переключает их между
## собой, не освобождая игровую сцену, поэтому экономика, инвентарь и
## локомотив сохраняют состояние в рамках текущего запуска.

const MAIN_SCENE := preload("res://scenes/Main.tscn")
const DEPOT_SCENE := preload("res://scenes/Depot.tscn")

var _gameplay: Node3D
var _depot: Depot
var _world_env: WorldEnvironment
var _saved_environment: Environment
var _hud: CanvasLayer
var _train_camera: TrainCamera


func _ready() -> void:
	_gameplay = MAIN_SCENE.instantiate() as Node3D
	_gameplay.name = "Gameplay"
	add_child(_gameplay)
	_world_env = _gameplay.get_node("WorldEnvironment") as WorldEnvironment
	_saved_environment = _world_env.environment
	_hud = _gameplay.get_node("HUD") as CanvasLayer
	_train_camera = _gameplay.get_node("TrainCamera") as TrainCamera


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_depot"):
		if is_in_depot():
			exit_depot()
		else:
			enter_depot()
		get_viewport().set_input_as_handled()


func is_in_depot() -> bool:
	return _depot != null


func enter_depot() -> void:
	if _depot != null:
		return
	# Игровая сцена остаётся в дереве (состояние систем сохраняется), но не
	# обрабатывает ввод/физику и не отображается, пока открыто депо.
	_gameplay.process_mode = Node.PROCESS_MODE_DISABLED
	_gameplay.visible = false
	_hud.visible = false
	_world_env.environment = null
	_depot = DEPOT_SCENE.instantiate() as Depot
	_depot.name = "Depot"
	_depot.bind_session(_gameplay.get_node("Economy") as EconomyManager,
		_gameplay.get_node("Inventory") as ResourceInventory,
		_gameplay.get_node("UpgradeManager") as UpgradeManager)
	_depot.exit_requested.connect(exit_depot)
	add_child(_depot)


func exit_depot() -> void:
	if _depot == null:
		return
	var depot := _depot
	_depot = null
	remove_child(depot)
	depot.queue_free()
	_gameplay.visible = true
	_hud.visible = true
	_world_env.environment = _saved_environment
	_gameplay.process_mode = Node.PROCESS_MODE_INHERIT
	if _train_camera != null:
		var camera := _train_camera.get_node_or_null("Camera3D") as Camera3D
		if camera != null:
			camera.make_current()
		_train_camera.capture_mouse()
