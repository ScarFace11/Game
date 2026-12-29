class_name TrackBuilder
extends RefCounted
## Процедурное построение визуала пути вдоль Curve3D сегмента:
## рельсы, балласт и обочина — меши-ленты, шпалы — MultiMesh.
## Все элементы следуют изгибу и уклону кривой.


## Создаёт узел Visual с рельсами, шпалами, балластом и обочиной сегмента.
static func build_segment(segment: TrackSegment, profile: TrackProfile) -> Node3D:
	var visual := Node3D.new()
	visual.name = "Visual"
	var length := segment.get_length()
	if length <= 0.0 or profile == null:
		return visual

	var frames := _sample_frames(segment, profile.mesh_step)
	_add_mesh(visual, "Rails", _build_lanes_mesh(frames, _rail_lanes(profile)), _material(profile.rail_color, 0.8, 0.35))
	_add_mesh(visual, "Ballast", _build_lanes_mesh(frames, _ballast_lanes(profile)), _material(profile.ballast_color, 0.0, 1.0))
	_add_mesh(visual, "Shoulder", _build_lanes_mesh(frames, _shoulder_lanes(profile)), _material(profile.shoulder_color, 0.0, 1.0))
	_add_sleepers(visual, segment, profile, length)
	return visual


## Кадры вдоль кривой с шагом не больше step; крайние кадры — точно начало и конец.
static func _sample_frames(segment: TrackSegment, step: float) -> Array[Transform3D]:
	var length := segment.get_length()
	var steps := maxi(1, ceili(length / maxf(step, 0.1)))
	var frames: Array[Transform3D] = []
	for i in steps + 1:
		frames.append(segment.get_frame(length * float(i) / float(steps)))
	return frames


## Поперечные сечения рельсов: верхняя, наружная и внутренняя грани.
## Формат полосы: [точка A (x — поперёк, y — вверх), точка B, нормаль].
static func _rail_lanes(profile: TrackProfile) -> Array:
	var lanes: Array = []
	var half_gauge := profile.gauge * 0.5
	var half_width := profile.rail_width * 0.5
	var height := profile.rail_height
	for side: float in [-1.0, 1.0]:
		# Центр головки рельса сдвинут наружу от внутренней грани колеи.
		var center := side * (half_gauge + half_width)
		lanes.append([Vector2(center - half_width, 0.0), Vector2(center + half_width, 0.0), Vector3.UP])
		lanes.append([Vector2(center + side * half_width, 0.0), Vector2(center + side * half_width, -height), Vector3(side, 0.0, 0.0)])
		lanes.append([Vector2(center - side * half_width, 0.0), Vector2(center - side * half_width, -height), Vector3(-side, 0.0, 0.0)])
	return lanes


static func _ballast_top_y(profile: TrackProfile) -> float:
	return -(profile.rail_height + profile.sleeper_size.y)


## Верх балласта и два откоса.
static func _ballast_lanes(profile: TrackProfile) -> Array:
	var top := _ballast_top_y(profile)
	var bottom := top - profile.ballast_height
	var half := profile.ballast_width * 0.5
	return [
		[Vector2(-half, top), Vector2(half, top), Vector3.UP],
		[Vector2(-half, top), Vector2(-half, bottom), Vector3.LEFT],
		[Vector2(half, top), Vector2(half, bottom), Vector3.RIGHT],
	]


## Полоса земли вдоль пути на уровне подошвы балласта.
static func _shoulder_lanes(profile: TrackProfile) -> Array:
	var y := _ballast_top_y(profile) - profile.ballast_height
	var half := profile.shoulder_width * 0.5
	return [[Vector2(-half, y), Vector2(half, y), Vector3.UP]]


static func _build_lanes_mesh(frames: Array[Transform3D], lanes: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in frames.size() - 1:
		var f0 := frames[i]
		var f1 := frames[i + 1]
		for lane: Array in lanes:
			var a: Vector2 = lane[0]
			var b: Vector2 = lane[1]
			var normal: Vector3 = lane[2]
			var p00 := f0 * Vector3(a.x, a.y, 0.0)
			var p01 := f0 * Vector3(b.x, b.y, 0.0)
			var p10 := f1 * Vector3(a.x, a.y, 0.0)
			var p11 := f1 * Vector3(b.x, b.y, 0.0)
			var n0 := (f0.basis * normal).normalized()
			var n1 := (f1.basis * normal).normalized()
			# Материал двусторонний, поэтому важна только согласованность нормалей.
			_add_vertex(st, p00, n0)
			_add_vertex(st, p01, n0)
			_add_vertex(st, p11, n1)
			_add_vertex(st, p00, n0)
			_add_vertex(st, p11, n1)
			_add_vertex(st, p10, n1)
	return st.commit()


static func _add_vertex(st: SurfaceTool, position: Vector3, normal: Vector3) -> void:
	st.set_normal(normal)
	st.add_vertex(position)


static func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh, material: Material) -> void:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	parent.add_child(instance)


## Шпалы: один MultiMesh на сегмент, шаг вдоль кривой постоянный.
static func _add_sleepers(parent: Node3D, segment: TrackSegment, profile: TrackProfile, length: float) -> void:
	if profile.sleeper_spacing <= 0.0 or profile.sleeper_size.x <= 0.0 or profile.sleeper_size.z <= 0.0:
		return
	var count := int(floor(length / profile.sleeper_spacing))
	if count <= 0:
		return
	var box := BoxMesh.new()
	box.size = profile.sleeper_size
	box.material = _material(profile.sleeper_color, 0.0, 0.95)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = box
	multimesh.instance_count = count
	# Верх шпалы примыкает к подошве рельса (y = -rail_height).
	var drop := Transform3D(Basis.IDENTITY, Vector3(0.0, -(profile.rail_height + profile.sleeper_size.y * 0.5), 0.0))
	for i in count:
		var distance := (float(i) + 0.5) * profile.sleeper_spacing
		multimesh.set_instance_transform(i, segment.get_frame(distance) * drop)
	var instance := MultiMeshInstance3D.new()
	instance.name = "Sleepers"
	instance.multimesh = multimesh
	parent.add_child(instance)


static func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
