class_name TrackProfile
extends Resource
## Параметры геометрии и внешнего вида железнодорожного пути.
## Общий профиль для всех сегментов сети (колея, рельсы, шпалы, балласт).

@export_group("Rails")
## Ширина колеи между внутренними гранями рельсов, м.
@export var gauge := 1.435
@export var rail_width := 0.07
@export var rail_height := 0.15
@export var rail_color := Color(0.42, 0.44, 0.47)

@export_group("Sleepers")
@export var sleeper_spacing := 0.7
@export var sleeper_size := Vector3(2.6, 0.16, 0.26)
@export var sleeper_color := Color(0.27, 0.19, 0.13)

@export_group("Ballast")
@export var ballast_width := 4.0
@export var ballast_height := 0.3
@export var ballast_color := Color(0.36, 0.34, 0.31)
## Ширина полосы обочины (земли) вдоль пути, м.
@export var shoulder_width := 8.0
@export var shoulder_color := Color(0.25, 0.38, 0.22)

@export_group("Mesh")
## Шаг разбиения рельсовых лент вдоль кривой, м.
@export var mesh_step := 0.75
