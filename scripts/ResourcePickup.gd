class_name ResourcePickup
extends Node3D
## Собираемый предмет на карте: привязан к сегменту и расстоянию вдоль пути,
## собирается при приближении поезда на pickup_radius. После сбора исчезает
## и больше не собирается; ресурс добавляется в ResourceInventory.

signal collected(definition: ResourceDefinition, amount: int)

## Сеть, в которой лежит сегмент предмета.
@export var network: TrackNetwork
## Идентификатор сегмента.
@export var segment_id: StringName
## Расстояние от начала сегмента, м.
@export var distance_along := 0.0
## Смещение вбок от оси пути, м (+ вправо по ходу движения).
@export var lateral_offset := 3.8
## Высота маркера над уровнем рельсов, м.
@export var height := 0.9
## Что собирается.
@export var definition: ResourceDefinition
## Сколько единиц ресурса даёт предмет.
@export var amount := 1
## Инвентарь, куда добавляется ресурс.
@export var inventory: ResourceInventory
## Цель слежения (локомотив).
@export var target: Node3D
## Радиус сбора, м.
@export var pickup_radius := 7.0

var _collected := false
var _marker: MeshInstance3D


func _ready() -> void:
	_place()
	_build_marker()


func is_collected() -> bool:
	return _collected


func get_resource_id() -> StringName:
	return definition.id if definition != null else &""


func _place() -> void:
	if network == null:
		return
	var segment := network.get_segment(segment_id)
	if segment == null:
		push_error("ResourcePickup '%s': сегмент '%s' не найден." % [name, segment_id])
		return
	var frame := segment.global_transform * segment.get_frame(distance_along)
	global_position = frame.origin + frame.basis.x * lateral_offset + frame.basis.y * height


func _build_marker() -> void:
	_marker = MeshInstance3D.new()
	_marker.name = "Marker"
	var mesh := SphereMesh.new()
	mesh.radius = 0.45
	mesh.height = 0.9
	mesh.radial_segments = 12
	mesh.rings = 6
	var material := StandardMaterial3D.new()
	material.albedo_color = definition.color if definition != null else Color.WHITE
	material.emission_enabled = true
	material.emission = material.albedo_color
	material.emission_energy_multiplier = 0.6
	material.roughness = 0.4
	mesh.material = material
	_marker.mesh = mesh
	add_child(_marker)


func _process(delta: float) -> void:
	if _collected or _marker == null:
		return
	_marker.rotate_y(delta * 1.6)


func _physics_process(_delta: float) -> void:
	if _collected or target == null or inventory == null or definition == null:
		return
	if target.global_position.distance_to(global_position) > pickup_radius:
		return
	if inventory.get_space(definition.id) < amount:
		# Места на весь предмет нет — предмет остаётся на карте до освобождения места.
		return
	var added := inventory.add(definition.id, amount, &"pickup")
	if added <= 0:
		return
	_collected = true
	visible = false
	set_physics_process(false)
	set_process(false)
	collected.emit(definition, added)
