extends RefCounted
class_name BattleUnit

var legacy_id: int = 0
var display_name: String = ""
var max_hp: int = 1
var hp: int = 1
var attack: int = 1
var defense: int = 0
var magic_defense: int = 0
var agility: int = 0
var speed: int = 0
var source_attributes: Dictionary = {}
var status_effects: Array[Dictionary] = []


func configure(definition: Dictionary) -> void:
	status_effects.clear()
	legacy_id = int(definition.get("enemy_id", definition.get("legacy_id", 0)))
	display_name = str(definition.get("name", "Unknown"))
	max_hp = maxi(1, int(definition.get("hp", 1)))
	hp = clampi(int(definition.get("current_hp", max_hp)), 0, max_hp)
	attack = maxi(0, int(definition.get("attack", 0)))
	defense = maxi(0, int(definition.get("defense", 0)))
	magic_defense = maxi(0, int(definition.get("magic_defense", 0)))
	agility = maxi(0, int(definition.get("agility", 0)))
	speed = maxi(0, int(definition.get("speed", agility)))
	source_attributes = definition.get("source_attributes", {}).duplicate(true)
	var rmxp_attributes: Variant = definition.get("attributes", {})
	if rmxp_attributes is Dictionary:
		max_hp = maxi(1, int(rmxp_attributes.get("hp", max_hp)))
		hp = clampi(int(definition.get("current_hp", max_hp)), 0, max_hp)
		attack = maxi(0, int(rmxp_attributes.get("attack", attack)))
		defense = maxi(0, int(rmxp_attributes.get("defense", defense)))
		magic_defense = maxi(0, int(rmxp_attributes.get("magic_defense", magic_defense)))
		agility = maxi(0, int(rmxp_attributes.get("agility", agility)))
		speed = maxi(0, int(rmxp_attributes.get("speed", speed)))
		source_attributes = rmxp_attributes.duplicate(true)


func apply_damage(amount: int) -> int:
	var previous := hp
	hp = maxi(0, hp - maxi(0, amount))
	return previous - hp


func apply_healing(amount: int) -> int:
	var previous := hp
	hp = mini(max_hp, hp + maxi(0, amount))
	return hp - previous


func is_defeated() -> bool:
	return hp <= 0


func add_status_effect(
	status_id: String,
	duration_turns: int,
	potency: int = 0,
	turn_end_damage: int = 0
) -> bool:
	if status_id.is_empty() or duration_turns <= 0:
		return false
	status_effects.append({
		"id": status_id,
		"remaining_turns": duration_turns,
		"potency": potency,
		"turn_end_damage": maxi(0, turn_end_damage),
	})
	return true


func advance_status_effects() -> Array[Dictionary]:
	var expired: Array[Dictionary] = []
	for index in range(status_effects.size() - 1, -1, -1):
		var status: Dictionary = status_effects[index]
		status["remaining_turns"] = maxi(0, int(status.get("remaining_turns", 0)) - 1)
		if int(status["remaining_turns"]) == 0:
			expired.append(status.duplicate(true))
			status_effects.remove_at(index)
	return expired


func has_status_effect(status_id: String) -> bool:
	for status: Dictionary in status_effects:
		if str(status.get("id", "")) == status_id:
			return true
	return false
