extends RefCounted
class_name BattleUnit

var legacy_id: int = 0
var display_name: String = ""
var max_hp: int = 1
var hp: int = 1
var attack: int = 1
var defense: int = 0


func configure(definition: Dictionary) -> void:
	legacy_id = int(definition.get("enemy_id", definition.get("legacy_id", 0)))
	display_name = str(definition.get("name", "Unknown"))
	max_hp = maxi(1, int(definition.get("hp", 1)))
	hp = clampi(int(definition.get("current_hp", max_hp)), 0, max_hp)
	attack = maxi(0, int(definition.get("attack", 0)))
	defense = maxi(0, int(definition.get("defense", 0)))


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
