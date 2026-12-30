class_name ChallengeProgress
extends RefCounted
## Состояние одного запущенного испытания: прогресс, таймер, нарушения,
## итог и данные для награды. Логику прогресса ведёт ChallengeManager.

enum State { AVAILABLE, ACTIVE, COMPLETED, FAILED }

var definition: ChallengeDefinition
var state: State = State.AVAILABLE
## Нормированный прогресс 0..1.
var progress := 0.0
## Время с момента старта, с.
var elapsed := 0.0
## Число нарушений (выход из диапазона/превышение скорости и т.п.).
var violations := 0
## true, пока нарушений не было.
var flawless := true
## Выполнено ли дополнительное условие (начисляется бонус).
var extra_achieved := false
## Награда уже выдана (защита от повтора на уровне прогресса).
var rewarded := false
## Ключ награды в RewardSystem (уникален и для временных испытаний).
var reward_key: StringName = &""
## Короткая строка текущего состояния для HUD («3.2 / 8.0 с» и т.п.).
var detail := ""
## Причина провала для HUD.
var fail_reason := ""
## Текст выданной награды для уведомления.
var reward_summary := ""
## Запущено ли испытание событием (не входит в постоянный список).
var is_temporary := false
## Внутренние данные обработчика конкретного типа.
var runtime: Dictionary = {}


func is_active() -> bool:
	return state == State.ACTIVE


## Оставшееся время, с; -1 — без ограничения.
func time_left() -> float:
	if definition == null or definition.time_limit <= 0.0:
		return -1.0
	return maxf(definition.time_limit - elapsed, 0.0)


## Засчитать нарушение: испытание лишается бонуса «без нарушений».
func add_violation() -> void:
	violations += 1
	flawless = false
