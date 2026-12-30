class_name LocomotiveConfig
extends Resource
## Базовые характеристики локомотива до улучшений (.tres в resources/trains).
## Единицы: ускорение — м/с², скорость — км/ч, температуры — °C,
## расход угля — ед./с, сопротивление — 1/с и 1/м.

## Отображаемое название локомотива.
@export var display_name := "Паровоз"

@export_group("Engine")
## Ускорение при полной мощности, м/с².
@export var engine_power := 0.9
## Максимальная скорость двигателя, км/ч.
@export var max_speed_kmh := 60.0
## Множитель эффективности котла (ослабляет падение эффективности при перегреве).
@export var boiler_efficiency := 1.0
## Скорость нагрева при полной мощности, °C/с.
@export var heating_rate := 1.6
## Скорость охлаждения при нулевой мощности, °C/с.
@export var cooling_rate := 1.2
## Порог перегрева, °C.
@export var overheat_temperature := 90.0
## Максимальная температура, °C.
@export var max_temperature := 120.0
## Минимальная эффективность при максимальной температуре, 0..1.
@export var min_efficiency := 0.5
## Прибавка к порогу и максимуму температуры от улучшений, °C.
@export var overheat_resistance := 0.0

@export_group("Fuel")
## Вместимость бункера, ед. угля.
@export var max_coal := 100
## Расход на холостом ходу при работающем двигателе, ед./с.
@export var idle_burn_rate := 0.04
## Добавка к расходу при полной мощности, ед./с.
@export var full_power_burn_rate := 0.32
## Множитель эффективности топлива (больше — меньше расход).
@export var fuel_efficiency := 1.0

@export_group("Brakes")
## Множитель эффективности тормозов.
@export var braking_efficiency := 1.0
## Замедление при полном торможении, м/с².
@export var max_brake_deceleration := 1.8
## Скорость нарастания торможения, долей/с.
@export var brake_build_rate := 1.5

@export_group("Running gear")
## Множитель эффективности механизма колёс (больше — меньше сопротивление).
@export var wheel_efficiency := 1.0
## Линейный коэффициент сопротивления движению, 1/с.
@export var drag_linear := 0.02
## Квадратичный коэффициент сопротивления движению, 1/м.
@export var drag_quadratic := 0.0008
## Допустимая ходовой частью максимальная скорость, км/ч.
@export var allowed_max_speed_kmh := 60.0
