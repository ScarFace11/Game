class_name TrackDebugView
extends Node3D
## Отладочная визуализация сети: начало (зелёный) и конец (оранжевый) сегментов,
## направление движения (стрелки), идентификаторы и ветки развилок.
## Создаётся TrackNetwork только при включённом параметре debug_visuals.

const START_COLOR := Color(0.2, 0.9, 0.35)
const END_COLOR := Color(1.0, 0.45, 0.15)
const DIRECTION_COLOR := Color(1.0, 0.9, 0.25)
const BRANCH_CONFIRMED_COLOR := Color(0.2, 1.0, 0.4)
const BRANCH_SELECTED_COLOR := Color(1.0, 0.85, 0.2)
const BRANCH_IDLE_COLOR := Color(0.65, 0.68, 0.72)
## Стрелки веток развилки рисуются в нескольких метрах от начала ветки.
const BRANCH_ARROW_DISTANCE := 4.0
const ARROW_SCALE := 1.4
const LABEL_HEIGHT := 3.2

var _network: TrackNetwork
var _junction_arrows: Dictionary = {}
var _materials: Dictionary = {}


func build(network: TrackNetwork, segments: Array[TrackSegment], outgoing: Dictionary) -> void:
	_network = network
	for segment in segments:
		_build_segment_markers(segment)
		if not outgoing.has(segment):
			continue
		var branches: Array[TrackSegment] = outgoing[segment]
		if branches.size() < 2:
			continue
		var arrows: Array[Node3D] = []
		for branch in branches:
			var arrow := _make_arrow()
			add_child(arrow)
			var distance := minf(BRANCH_ARROW_DISTANCE, branch.get_length() * 0.5)
			var frame := branch.global_transform * branch.get_frame(distance)
			_place_arrow(arrow, frame.origin + Vector3(0.0, 2.4, 0.0), -frame.basis.z)
			arrows.append(arrow)
		_junction_arrows[segment] = arrows
	refresh_junctions()


## Перекрашивает стрелки развилок: подтверждённая ветка — зелёная,
## выбранная, но не подтверждённая — жёлтая, остальные — серые.
func refresh_junctions() -> void:
	if _network == null:
		return
	for segment: TrackSegment in _junction_arrows:
		var arrows: Array[Node3D] = _junction_arrows[segment]
		var selected := _network.get_selected_index(segment)
		var confirmed := _network.get_confirmed_index(segment)
		for i in arrows.size():
			var color := BRANCH_IDLE_COLOR
			if i == confirmed:
				color = BRANCH_CONFIRMED_COLOR
			elif i == selected:
				color = BRANCH_SELECTED_COLOR
			_set_arrow_color(arrows[i], color)


func _build_segment_markers(segment: TrackSegment) -> void:
	var start_frame := segment.get_start_global_frame()
	var end_frame := segment.get_end_global_frame()
	_add_sphere(start_frame.origin, START_COLOR)
	_add_sphere(end_frame.origin, END_COLOR)

	var mid_frame := segment.global_transform * segment.get_frame(segment.get_length() * 0.5)
	var arrow := _make_arrow()
	add_child(arrow)
	_place_arrow(arrow, mid_frame.origin + Vector3(0.0, 2.0, 0.0), -mid_frame.basis.z)
	_set_arrow_color(arrow, DIRECTION_COLOR)

	var label := Label3D.new()
	label.text = "%s\n[%s] %.1f м" % [segment.get_display_name(), segment.segment_id, segment.get_length()]
	label.font_size = 48
	label.pixel_size = 0.02
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.outline_size = 10
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	add_child(label)
	label.global_position = mid_frame.origin + Vector3(0.0, LABEL_HEIGHT, 0.0)


func _add_sphere(world_position: Vector3, color: Color) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.35
	mesh.height = 0.7
	mesh.radial_segments = 12
	mesh.rings = 6
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _unshaded(color)
	add_child(instance)
	instance.global_position = world_position


## Стрелка: стержень и наконечник вдоль локальной оси -Z.
func _make_arrow() -> Node3D:
	var arrow := Node3D.new()
	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.06
	shaft_mesh.bottom_radius = 0.06
	shaft_mesh.height = 1.1
	shaft_mesh.radial_segments = 8
	shaft_mesh.rings = 1
	var shaft := MeshInstance3D.new()
	shaft.mesh = shaft_mesh
	shaft.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	arrow.add_child(shaft)

	var head_mesh := CylinderMesh.new()
	head_mesh.top_radius = 0.0
	head_mesh.bottom_radius = 0.18
	head_mesh.height = 0.45
	head_mesh.radial_segments = 8
	head_mesh.rings = 1
	var head := MeshInstance3D.new()
	head.mesh = head_mesh
	head.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	# Ось +Y цилиндра после поворота смотрит в -Z, поэтому вершина конуса — впереди.
	head.position = Vector3(0.0, 0.0, -(1.1 * 0.5 + 0.45 * 0.5))
	arrow.add_child(head)
	return arrow


func _place_arrow(arrow: Node3D, world_position: Vector3, forward: Vector3) -> void:
	var direction := forward.normalized()
	if direction.length_squared() < 0.5:
		direction = Vector3.FORWARD
	var basis := Basis.looking_at(direction, Vector3.UP) * Basis.from_scale(Vector3.ONE * ARROW_SCALE)
	arrow.global_transform = Transform3D(basis, world_position)


func _set_arrow_color(arrow: Node3D, color: Color) -> void:
	var material := _unshaded(color)
	for child in arrow.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).material_override = material


func _unshaded(color: Color) -> StandardMaterial3D:
	if _materials.has(color):
		return _materials[color]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials[color] = material
	return material
