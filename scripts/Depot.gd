class_name Depot
extends Node3D
## Сцена депо: осмотр текущего локомотива, сводка состояния сессии и
## модернизация. Игровые системы на время осмотра остаются в основной сцене
## и не теряют состояние; депо показывает данные сессии и сообщает о возврате.

## Игрок запросил возврат к игровой сцене (кнопка интерфейса).
signal exit_requested

## Профиль пути депо: геометрия рельсов, шпал и балласта.
@export var track_profile: TrackProfile

@onready var camera: DepotCamera = $DepotCamera
@onready var _train_model: Node3D = $TrainModel
@onready var _ui: DepotUI = $DepotUI/Root
@onready var _exit_button: Button = %ExitButton

var _economy: EconomyManager
var _inventory: ResourceInventory
var _upgrades: UpgradeManager


## Передаёт ссылки на состояние текущей сессии до добавления сцены в дерево.
func bind_session(economy: EconomyManager, inventory: ResourceInventory, upgrades: UpgradeManager = null) -> void:
	_economy = economy
	_inventory = inventory
	_upgrades = upgrades
	if is_node_ready():
		_ui.bind_session(_economy, _inventory, _upgrades)
		_apply_upgrades()


func _ready() -> void:
	var segment := $Track/TrackSegment as TrackSegment
	if track_profile != null and segment != null:
		$Track.add_child(TrackBuilder.build_segment(segment, track_profile))
	_exit_button.pressed.connect(_on_exit_pressed)
	_ui.bind_session(_economy, _inventory, _upgrades)
	_apply_upgrades()


func _apply_upgrades() -> void:
	var visuals := _train_model.get_node_or_null("UpgradeVisuals") as UpgradeVisualController
	if visuals != null:
		visuals.bind_upgrades(_upgrades)


func _on_exit_pressed() -> void:
	exit_requested.emit()
