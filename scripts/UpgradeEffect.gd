class_name UpgradeEffect
extends Resource
## Один эффект улучшения: как меняется характеристика локомотива за уровень.

enum Mode {
	## Прибавка к значению в единицах характеристики.
	ADD,
	## Прибавка долей от базового значения (0.08 = +8% базы за уровень).
	ADD_PERCENT,
}

## Ключ характеристики в LocomotiveStats.
@export var stat: StringName
## Изменение за один уровень (единицы или доля базы для ADD_PERCENT).
@export var per_level := 0.0
## Способ применения изменения.
@export var mode: Mode = Mode.ADD
