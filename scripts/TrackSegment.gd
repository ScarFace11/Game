class_name TrackSegment
extends Path3D
## Самостоятельный сегмент железнодорожного пути: Curve3D, идентификатор и
## список следующих сегментов. Начало/конец сегмента лежат на уровне верха
## рельсов; визуал (рельсы, шпалы, балласт) строится TrackBuilder.

## Уникальный идентификатор сегмента в сети.
@export var segment_id: StringName
## Отображаемое имя: используется в HUD развилки и отладочном виде.
@export var display_name := ""
## Следующие сегменты (NodePath относительно этого узла). Если их больше
## одного, сегмент является развилкой, и порядок задаёт варианты выбора.
@export var next_segment_paths: Array[NodePath] = []

var _length := 0.0


func _ready() -> void:
	if curve != null and curve.point_count >= 2:
		# Верх пути всегда мировой (без крена): у 3D-кривой Godot по умолчанию
		# переносит up-вектор вдоль кривой, что даёт крен на поворотах и скачок на стыке.
		curve.up_vector_enabled = false
		_length = curve.get_baked_length()


## Длина сегмента вдоль кривой, м.
func get_length() -> float:
	return _length


## Локальный (относительно сегмента) кадр пути на расстоянии distance, м.
## -Z кадра направлен вперёд по ходу движения, +Y — вверх.
func get_frame(distance: float) -> Transform3D:
	if curve == null:
		return Transform3D.IDENTITY
	return curve.sample_baked_with_rotation(clampf(distance, 0.0, _length), false, true)


func get_start_frame() -> Transform3D:
	return get_frame(0.0)


func get_end_frame() -> Transform3D:
	return get_frame(_length)


func get_start_global_frame() -> Transform3D:
	return global_transform * get_start_frame()


func get_end_global_frame() -> Transform3D:
	return global_transform * get_end_frame()


func get_start_point() -> Vector3:
	return get_start_global_frame().origin


func get_end_point() -> Vector3:
	return get_end_global_frame().origin


## Единичное направление движения в начале сегмента (в мировых координатах).
func get_start_forward() -> Vector3:
	return (-(global_transform.basis * get_start_frame().basis.z)).normalized()


## Единичное направление движения в конце сегмента (в мировых координатах).
func get_end_forward() -> Vector3:
	return (-(global_transform.basis * get_end_frame().basis.z)).normalized()


func get_display_name() -> String:
	return display_name if not display_name.is_empty() else String(segment_id)
