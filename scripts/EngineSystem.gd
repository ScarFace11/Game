class_name EngineSystem
extends Node
## Температура и эффективность парового двигателя. Нагревается при работе
## (мощность > 0), остывает при снижении нагрузки; выше порога перегрева
## эффективность линейно падает до min_efficiency. Поломок и износа нет.

signal overheat_changed(overheated: bool)

## Базовая (температура покоя) температура, °C.
@export var ambient_temperature := 20.0
## Порог перегрева: выше него эффективность снижается, °C.
@export var overheat_temperature := 90.0
## Максимальная температура, °C (при ней эффективность = min_efficiency).
@export var max_temperature := 120.0
## Скорость нагрева при полной мощности, °C/с.
@export var heating_rate := 1.6
## Скорость охлаждения при нулевой мощности, °C/с.
@export var cooling_rate := 1.2
## Минимальная эффективность при максимальной температуре, 0..1.
@export var min_efficiency := 0.5

var _temperature := 0.0
var _overheated := false
var _train: TrainController

## Текущая температура, °C.
var temperature: float:
	get:
		return _temperature

## Эффективность двигателя, 0..1: 1.0 до порога перегрева, затем линейно вниз.
var efficiency: float:
	get:
		if _temperature <= overheat_temperature:
			return 1.0
		var span := max_temperature - overheat_temperature
		if span <= 0.0:
			return min_efficiency
		var t := clampf((_temperature - overheat_temperature) / span, 0.0, 1.0)
		return lerpf(1.0, min_efficiency, t)


func _ready() -> void:
	_train = get_parent() as TrainController
	_temperature = ambient_temperature
	if max_temperature <= overheat_temperature:
		push_error("EngineSystem: max_temperature должна быть больше overheat_temperature.")


func is_overheated() -> bool:
	return _temperature > overheat_temperature


## Сброс к состоянию покоя (например, после стоянки).
func reset() -> void:
	_temperature = ambient_temperature
	var now := is_overheated()
	if now != _overheated:
		_overheated = now
		overheat_changed.emit(_overheated)


func _physics_process(delta: float) -> void:
	# Нагрузка — положение регулятора (без топлива двигатель не работает).
	var load := 0.0
	if _train != null and (_train.fuel == null or not _train.fuel.is_empty()):
		load = clampf(_train.throttle, 0.0, 1.0)
	var net := heating_rate * load - cooling_rate * (1.0 - load)
	_temperature = clampf(_temperature + net * delta, ambient_temperature, max_temperature)
	var now := is_overheated()
	if now != _overheated:
		_overheated = now
		overheat_changed.emit(_overheated)
