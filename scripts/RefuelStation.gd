class_name RefuelStation
extends Node3D
## Платная точка заправки углём у пути. Пока поезд в радиусе действия,
## игрок нажимает «взаимодействие» (F) и покупает до refuel_step единиц угля
## по price_per_unit монет за единицу (не выше max_coal).

signal refueled(amount: int, cost: int)
signal refuel_failed(message: String)

## Сеть, в которой стоит заправка.
@export var network: TrackNetwork
## Сегмент, у которого расположена заправка.
@export var segment_id: StringName
## Расстояние от начала сегмента, м.
@export var distance_along := 12.0
## Смещение вбок от оси пути, м.
@export var lateral_offset := 6.0

@export_group("Fuel")
## Бункер локомотива, который заправляется.
@export var fuel: FuelSystem
## Экономика: заправка платная.
@export var economy: EconomyManager

@export_group("Price")
## Сколько угля продаётся за одно нажатие (не больше, чем поместится и по средствам).
@export var refuel_step := 25
## Цена за единицу угля, монет.
@export var price_per_unit := 0.6

@export_group("Interaction")
## Радиус, в котором доступна заправка, м.
@export var interaction_radius := 18.0
## Локомотив (цель для проверки расстояния).
@export var target: Node3D


func _ready() -> void:
	_place()
	_build_visual()


func _place() -> void:
	if network == null:
		return
	var segment := network.get_segment(segment_id)
	if segment == null:
		push_error("RefuelStation: сегмент '%s' не найден." % segment_id)
		return
	var frame := segment.global_transform * segment.get_frame(distance_along)
	global_position = frame.origin + frame.basis.x * lateral_offset


func _build_visual() -> void:
	# Простая бункерная башня: бетонное основание, тёмный бункер, оранжевая крыша.
	var base := MeshInstance3D.new()
	base.name = "Base"
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(3.2, 0.4, 3.2)
	base_mesh.material = _material(Color(0.42, 0.42, 0.4))
	base.mesh = base_mesh
	base.position = Vector3(0.0, 0.0, 0.0)
	add_child(base)

	var bunker := MeshInstance3D.new()
	bunker.name = "Bunker"
	var bunker_mesh := CylinderMesh.new()
	bunker_mesh.top_radius = 1.25
	bunker_mesh.bottom_radius = 1.05
	bunker_mesh.height = 3.2
	bunker_mesh.material = _material(Color(0.16, 0.15, 0.14))
	bunker.mesh = bunker_mesh
	bunker.position = Vector3(0.0, 1.8, 0.0)
	add_child(bunker)

	var roof := MeshInstance3D.new()
	roof.name = "Roof"
	var roof_mesh := CylinderMesh.new()
	roof_mesh.top_radius = 0.05
	roof_mesh.bottom_radius = 1.6
	roof_mesh.height = 0.9
	roof_mesh.material = _material(Color(0.95, 0.55, 0.16))
	roof.mesh = roof_mesh
	roof.position = Vector3(0.0, 3.85, 0.0)
	add_child(roof)

	var chute := MeshInstance3D.new()
	chute.name = "Chute"
	var chute_mesh := BoxMesh.new()
	chute_mesh.size = Vector3(1.2, 0.35, 2.6)
	chute_mesh.material = _material(Color(0.28, 0.27, 0.26))
	chute.mesh = chute_mesh
	chute.position = Vector3(0.0, 2.2, 1.6)
	add_child(chute)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.7
	return material


func is_train_in_range() -> bool:
	if target == null:
		return false
	return target.global_position.distance_to(global_position) <= interaction_radius


## Что произойдёт при нажатии F: {"status": &"ok"/&"full"/&"no_coins"/&"out_of_range", "units": int, "cost": int}.
func get_offer() -> Dictionary:
	if not is_train_in_range():
		return {"status": &"out_of_range", "units": 0, "cost": 0}
	if fuel == null or fuel.is_full():
		return {"status": &"full", "units": 0, "cost": 0}
	var space := fuel.max_coal - fuel.fuel()
	var coins := economy.coins if economy != null else 0
	var units := mini(refuel_step, space)
	if economy != null and price_per_unit > 0.0:
		# Небольшой запас компенсирует двоичную погрешность (15 / 0.6 = 25).
		units = mini(units, int(floor((float(coins) + 0.000001) / price_per_unit)))
	# Цена округляется вверх: при малой цене units может не поместиться в coins.
	while units > 0 and economy != null and _cost_for(units) > coins:
		units -= 1
	if units <= 0:
		return {"status": &"no_coins", "units": 0, "cost": 0}
	var cost := _cost_for(units) if economy != null else 0
	return {"status": &"ok", "units": units, "cost": cost}


func _cost_for(units: int) -> int:
	if units <= 0 or price_per_unit <= 0.0:
		return 0
	return maxi(1, ceili(float(units) * price_per_unit - 0.000001))


## Текст подсказки для HUD (пустая строка вне радиуса действия).
func get_prompt() -> String:
	var offer := get_offer()
	match offer["status"]:
		&"ok":
			return "F — заправить %d ед. угля за %d монет" % [offer["units"], offer["cost"]]
		&"full":
			return "Бак полон"
		&"no_coins":
			return "Недостаточно монет (нужно %d)" % _cost_for(mini(refuel_step, maxi(fuel.max_coal - fuel.fuel(), 0)))
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and is_train_in_range():
		try_refuel()


## Пытается заправить бункер. Возвращает статус из get_offer().
func try_refuel() -> StringName:
	var offer := get_offer()
	var status: StringName = offer["status"]
	match status:
		&"ok":
			var units: int = offer["units"]
			var cost: int = offer["cost"]
			if economy != null and cost > 0 and not economy.spend(cost):
				refuel_failed.emit("Недостаточно монет для заправки")
				return &"no_coins"
			var added := fuel.refuel(units, &"refuel")
			if added <= 0:
				if economy != null and cost > 0:
					economy.add_coins(cost, &"refund")
				return &"full"
			refueled.emit(added, cost)
		&"full":
			refuel_failed.emit("Бак полон")
		&"no_coins":
			refuel_failed.emit("Недостаточно монет для заправки")
		_:
			refuel_failed.emit("Заправка недоступна: поезд далеко")
	return status
