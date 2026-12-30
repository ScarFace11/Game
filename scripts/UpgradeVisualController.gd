class_name UpgradeVisualController
extends Node3D
## Визуальные улучшения локомотива: применяет уровни UpgradeManager к общей
## модели (поездка и депо используют один и тот же контроллер).
## Не хранит прогресс и не покупает улучшения: только читает уровни и строит
## детали компонентов; при смене уровня компонент пересобирается без дублей.

const UPGRADE_IDS: Array[StringName] = [
	&"engine_power", &"boiler", &"fuel_tank", &"fuel_saving", &"brakes", &"wheels", &"top_speed",
]
const TANK_Z := -1.2
const AXLE_Z: Array[float] = [1.7, 0.0, -1.7]
const ROT_AXIS_Z := Vector3(PI * 0.5, 0.0, 0.0)
const ROT_AXIS_X := Vector3(0.0, 0.0, PI * 0.5)

var _upgrades: UpgradeManager
var _applied: Dictionary = {}
var _roots: Dictionary = {}
var _wheel_extras: Array[Node3D] = []
var _materials: Dictionary = {}
var _meshes: Dictionary = {}


## Подключает менеджер улучшений и сразу применяет текущие уровни.
func bind_upgrades(manager: UpgradeManager) -> void:
	if _upgrades == manager:
		refresh()
		return
	if _upgrades != null and is_instance_valid(_upgrades) and _upgrades.changed.is_connected(refresh):
		_upgrades.changed.disconnect(refresh)
	_upgrades = manager
	if _upgrades != null and not _upgrades.changed.is_connected(refresh):
		_upgrades.changed.connect(refresh)
	refresh()


## Применяет изменившиеся уровни; неизменившиеся компоненты не трогает.
func refresh() -> void:
	for id in UPGRADE_IDS:
		var level: int = _upgrades.get_level(id) if _upgrades != null else 0
		if _applied.has(id) and int(_applied[id]) == level:
			continue
		_applied[id] = level
		_apply_component(id, level)


## Уровень, который сейчас показан у компонента.
func get_applied_level(id: StringName) -> int:
	return int(_applied.get(id, 0))


## Контейнер сгенерированных деталей компонента (null, если ещё не применялся).
func get_component_root(id: StringName) -> Node3D:
	return _roots.get(id) as Node3D


func _apply_component(id: StringName, level: int) -> void:
	_ensure_materials()
	var root := _get_root(id)
	if id == &"wheels":
		_clear_wheel_extras()
	for child in root.get_children():
		root.remove_child(child)
		child.queue_free()
	if level <= 0:
		return
	match id:
		&"engine_power":
			_build_engine_power(root, level)
		&"boiler":
			_build_boiler(root, level)
		&"fuel_tank":
			_build_fuel_tank(root, level)
		&"fuel_saving":
			_build_fuel_saving(root, level)
		&"brakes":
			_build_brakes(root, level)
		&"wheels":
			_build_wheels(root, level)
		&"top_speed":
			_build_top_speed(root, level)


func _get_root(id: StringName) -> Node3D:
	var root := _roots.get(id) as Node3D
	if root != null and is_instance_valid(root):
		return root
	root = Node3D.new()
	root.name = "Visual_" + String(id)
	add_child(root)
	_roots[id] = root
	return root


func _ensure_materials() -> void:
	if not _materials.is_empty():
		return
	_materials[&"brass"] = _make_material(Color(0.85, 0.64, 0.22, 1.0), 0.7, 0.3)
	_materials[&"steel"] = _make_material(Color(0.6, 0.62, 0.65, 1.0), 0.75, 0.35)
	_materials[&"dark"] = _make_material(Color(0.07, 0.075, 0.08, 1.0), 0.2, 0.6)
	_materials[&"iron"] = _make_material(Color(0.14, 0.145, 0.155, 1.0), 0.1, 0.8)
	_materials[&"green"] = _make_material(Color(0.1, 0.29, 0.23, 1.0), 0.15, 0.5)


func _make_material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


func _box(size: Vector3, mat_key: StringName) -> BoxMesh:
	var key := "box:%.3f:%.3f:%.3f:%s" % [size.x, size.y, size.z, mat_key]
	var cached := _meshes.get(key) as BoxMesh
	if cached != null:
		return cached
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _materials[mat_key]
	_meshes[key] = mesh
	return mesh


func _cylinder(top_radius: float, bottom_radius: float, height: float, mat_key: StringName, segments: int = 14) -> CylinderMesh:
	var key := "cyl:%.3f:%.3f:%.3f:%d:%s" % [top_radius, bottom_radius, height, segments, mat_key]
	var cached := _meshes.get(key) as CylinderMesh
	if cached != null:
		return cached
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	mesh.material = _materials[mat_key]
	_meshes[key] = mesh
	return mesh


func _torus(inner_radius: float, outer_radius: float, mat_key: StringName) -> TorusMesh:
	var key := "torus:%.3f:%.3f:%s" % [inner_radius, outer_radius, mat_key]
	var cached := _meshes.get(key) as TorusMesh
	if cached != null:
		return cached
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner_radius
	mesh.outer_radius = outer_radius
	mesh.rings = 16
	mesh.ring_segments = 8
	mesh.material = _materials[mat_key]
	_meshes[key] = mesh
	return mesh


func _add_part(parent: Node3D, part_name: String, mesh: Mesh, pos: Vector3, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = part_name
	part.mesh = mesh
	part.position = pos
	part.rotation = rot
	part.scale = scl
	parent.add_child(part)
	return part


func _side_name(side: float) -> String:
	return "L" if side < 0.0 else "R"


# --- Двигатель: форсировка (паропроводы по бокам котла) ---

func _build_engine_power(root: Node3D, level: int) -> void:
	var pipe_mesh := _cylinder(0.06, 0.06, 0.8, &"brass", 12)
	var z_positions: Array[float] = [-3.3, -2.3, -1.3, -0.3, 0.7]
	for i in level:
		for side in [-1.0, 1.0]:
			_add_part(root, "SteamPipe%d%s" % [i + 1, _side_name(side)], pipe_mesh,
				Vector3(0.75 * side, 2.6, z_positions[i]), ROT_AXIS_Z)


# --- Котёл: усиленные бандажи котла (по одному на уровень) ---

func _build_boiler(root: Node3D, level: int) -> void:
	var band_mesh := _cylinder(0.845, 0.845, 0.1, &"brass", 20)
	var z_positions: Array[float] = [-3.55, -2.35, -1.15, 0.35, 0.95]
	for i in level:
		_add_part(root, "BoilerBand%d" % (i + 1), band_mesh, Vector3(0.0, 2.15, z_positions[i]), ROT_AXIS_Z)


# --- Топливо: боковые баки растут по высоте и длине ---

func _build_fuel_tank(root: Node3D, level: int) -> void:
	var tank_mesh := _box(Vector3(0.42, 1.0, 1.0), &"green")
	var height := 0.30 + 0.09 * level
	var length := 0.9 + 0.45 * (level - 1)
	for side in [-1.0, 1.0]:
		_add_part(root, "SideTank" + _side_name(side), tank_mesh,
			Vector3(1.15 * side, 1.36 + height * 0.5, TANK_Z), Vector3.ZERO, Vector3(1.0, height, length))


# --- Экономия топлива: экономайзер-искрогаситель на дымовой трубе ---

func _build_fuel_saving(root: Node3D, level: int) -> void:
	var height := 0.14 * level
	var mesh := _cylinder(0.27, 0.38, 1.0, &"iron", 20)
	_add_part(root, "EconomizerStack", mesh, Vector3(0.0, 4.03 + height * 0.5, -3.0),
		Vector3.ZERO, Vector3(1.0, height, 1.0))


# --- Тормоза: башмаки (по осям), цилиндры, тяги ---

func _build_brakes(root: Node3D, level: int) -> void:
	var shoe_mesh := _box(Vector3(0.24, 0.28, 0.1), &"steel")
	for i in mini(level, 3):
		for side in [-1.0, 1.0]:
			_add_part(root, "BrakeShoe%d%s" % [i + 1, _side_name(side)], shoe_mesh,
				Vector3(0.7525 * side, 0.55, AXLE_Z[i] + 0.60))
	if level >= 4:
		var cyl_mesh := _cylinder(0.11, 0.11, 0.5, &"steel", 14)
		for side in [-1.0, 1.0]:
			_add_part(root, "BrakeCylinder" + _side_name(side), cyl_mesh,
				Vector3(1.18 * side, 1.02, 0.85), ROT_AXIS_Z)
	if level >= 5:
		var rod_mesh := _box(Vector3(0.05, 0.05, 3.9), &"steel")
		for side in [-1.0, 1.0]:
			_add_part(root, "BrakeRod" + _side_name(side), rod_mesh, Vector3(0.95 * side, 0.66, 0.55))


# --- Ходовая: бандажи, ступицы, противовесы, буксы, рессоры ---

func _build_wheels(root: Node3D, level: int) -> void:
	var wheels_root := get_parent().get_node_or_null("Wheels") as Node3D
	if wheels_root == null:
		return
	var wheels: Array[Node3D] = []
	for child in wheels_root.get_children():
		if child is Node3D:
			wheels.append(child as Node3D)
	if level >= 1:
		var rim_mesh := _torus(0.46, 0.55, &"steel")
		for wheel in wheels:
			var out := _wheel_out(wheel)
			_wheel_extras.append(_add_part(wheel, "Rim", rim_mesh, Vector3(out * 0.09, 0.0, 0.0), ROT_AXIS_X))
	if level >= 2:
		var cap_mesh := _cylinder(0.11, 0.11, 0.06, &"brass", 14)
		for wheel in wheels:
			var out := _wheel_out(wheel)
			_wheel_extras.append(_add_part(wheel, "HubCap", cap_mesh, Vector3(out * 0.105, 0.0, 0.0), ROT_AXIS_X))
	if level >= 3:
		var weight_mesh := _box(Vector3(0.08, 0.24, 0.34), &"iron")
		for wheel in wheels:
			var out := _wheel_out(wheel)
			_wheel_extras.append(_add_part(wheel, "Counterweight", weight_mesh, Vector3(out * 0.09, -0.28, 0.0)))
	if level >= 4:
		var box_mesh := _box(Vector3(0.14, 0.24, 0.28), &"iron")
		for i in AXLE_Z.size():
			for side in [-1.0, 1.0]:
				_add_part(root, "AxleBox%d%s" % [i + 1, _side_name(side)], box_mesh,
					Vector3(0.97 * side, 0.55, AXLE_Z[i]))
	if level >= 5:
		var spring_mesh := _box(Vector3(0.09, 0.12, 0.95), &"steel")
		for i in AXLE_Z.size():
			for side in [-1.0, 1.0]:
				_add_part(root, "LeafSpring%d%s" % [i + 1, _side_name(side)], spring_mesh,
					Vector3(1.16 * side, 1.06, AXLE_Z[i]))


func _wheel_out(wheel: Node3D) -> float:
	var out := signf(wheel.position.x)
	return out if out != 0.0 else 1.0


func _clear_wheel_extras() -> void:
	for extra in _wheel_extras:
		if not is_instance_valid(extra):
			continue
		var parent := extra.get_parent()
		if parent != null:
			parent.remove_child(extra)
		extra.queue_free()
	_wheel_extras.clear()


# --- Скоростной ход: дымоотбойники-обтекатели, растут с уровнем ---

func _build_top_speed(root: Node3D, level: int) -> void:
	var plate_mesh := _box(Vector3(1.0, 1.0, 1.0), &"steel")
	var height := 0.35 + 0.08 * level
	var length := 0.8 + 0.15 * level
	for side in [-1.0, 1.0]:
		_add_part(root, "Deflector" + _side_name(side), plate_mesh,
			Vector3(0.93 * side, 2.42, -3.1), Vector3.ZERO, Vector3(0.05, height, length))
