class_name TestTrack
extends Node3D
## Тестовый прямой участок: строит рельсы, шпалы, балласт и землю вдоль
## Curve3D узла TrackPath. Предназначен только для проверки движения на этапе 1.

@export_group("Track")
## Ширина колеи между внутренними гранями рельсов, м.
@export var gauge := 1.435
@export var rail_width := 0.07
@export var rail_height := 0.15
@export var sleeper_spacing := 0.7
@export var sleeper_size := Vector3(2.6, 0.16, 0.26)

@export_group("Ground")
@export var ballast_width := 4.0
@export var ballast_height := 0.3
@export var ground_width := 300.0
@export var ground_extra_length := 400.0

@onready var _track_path: Path3D = $TrackPath


func _ready() -> void:
	_build_visuals()


func _build_visuals() -> void:
	var curve := _track_path.curve
	if curve == null:
		push_error("TestTrack: у TrackPath нет Curve3D.")
		return
	var length := curve.get_baked_length()
	var start := curve.get_point_position(0)
	var sleeper_top := -rail_height
	var sleeper_bottom := sleeper_top - sleeper_size.y
	var ballast_top := sleeper_bottom
	var ground_top := ballast_top - ballast_height

	var sleeper_material := _make_material(Color(0.27, 0.19, 0.13), 0.0, 0.95)
	var rail_material := _make_material(Color(0.42, 0.44, 0.47), 0.8, 0.35)
	var ballast_material := _make_material(Color(0.36, 0.34, 0.31), 0.0, 1.0)
	var ground_material := _make_material(Color(0.25, 0.38, 0.22), 0.0, 1.0)

	# Рельсы: прямые боксы вдоль -Z от начала кривой.
	var rail_offset := gauge * 0.5 + rail_width * 0.5
	for side in [-1.0, 1.0]:
		var rail := MeshInstance3D.new()
		rail.name = "RailLeft" if side < 0.0 else "RailRight"
		rail.mesh = _make_box(Vector3(rail_width, rail_height, length), rail_material)
		rail.position = start + Vector3(side * rail_offset, -rail_height * 0.5, -length * 0.5)
		add_child(rail)

	# Шпалы: один MultiMesh вместо тысяч узлов.
	var sleeper_count := int(floor(length / sleeper_spacing))
	var sleeper_multimesh := MultiMesh.new()
	sleeper_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	sleeper_multimesh.mesh = _make_box(sleeper_size, sleeper_material)
	sleeper_multimesh.instance_count = sleeper_count
	var sleeper_y := sleeper_top - sleeper_size.y * 0.5
	for i in sleeper_count:
		sleeper_multimesh.set_instance_transform(
			i, Transform3D(Basis.IDENTITY, start + Vector3(0.0, sleeper_y, -sleeper_spacing * (i + 0.5)))
		)
	var sleepers := MultiMeshInstance3D.new()
	sleepers.name = "Sleepers"
	sleepers.multimesh = sleeper_multimesh
	add_child(sleepers)

	_add_box("Ballast", Vector3(ballast_width, ballast_height, length), start + Vector3(0.0, ballast_top - ballast_height * 0.5, -length * 0.5), ballast_material)

	var ground_thickness := 1.0
	var ground_length := length + ground_extra_length
	_add_box("Ground", Vector3(ground_width, ground_thickness, ground_length), start + Vector3(0.0, ground_top - ground_thickness * 0.5, -length * 0.5), ground_material)


func _add_box(node_name: String, size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = _make_box(size, material)
	instance.position = position
	add_child(instance)
	return instance


func _make_box(size: Vector3, material: Material) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	return mesh


func _make_material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material
