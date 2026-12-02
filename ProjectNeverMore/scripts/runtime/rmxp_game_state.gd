extends RefCounted
class_name NevermoreGameState

var switches: Dictionary = {}
var variables: Dictionary = {}
var self_switches: Dictionary = {}
var inventory: Dictionary = {}
var weapons: Dictionary = {}
var armors: Dictionary = {}
var actor_name_overrides: Dictionary = {}
var party_actor_ids: Array[int] = [1]
var current_map_id: int = 7
var player_cell: Vector2i = Vector2i(12, 6)
var gold: int = 0


func is_switch_on(switch_id: int) -> bool:
	return bool(switches.get(switch_id, false))


func set_switch(switch_id: int, is_on: bool) -> void:
	if switch_id > 0:
		switches[switch_id] = is_on


func get_variable(variable_id: int, default_value: int = 0) -> int:
	return int(variables.get(variable_id, default_value))


func set_variable(variable_id: int, value: int) -> void:
	if variable_id > 0:
		variables[variable_id] = value


func get_self_switch(map_id: int, event_id: int, letter: String) -> bool:
	return bool(self_switches.get(_self_switch_key(map_id, event_id, letter), false))


func set_self_switch(map_id: int, event_id: int, letter: String, is_on: bool) -> void:
	if map_id <= 0 or event_id <= 0 or letter not in ["A", "B", "C", "D"]:
		return
	self_switches[_self_switch_key(map_id, event_id, letter)] = is_on


func item_count(item_id: int) -> int:
	return int(inventory.get(item_id, 0))


func change_item_count(item_id: int, delta: int) -> int:
	if item_id <= 0:
		return 0
	var new_count := maxi(0, item_count(item_id) + delta)
	inventory[item_id] = new_count
	return new_count


func change_gold(delta: int) -> int:
	gold = maxi(0, gold + delta)
	return gold


func to_snapshot() -> Dictionary:
	var encoded_switches := _string_keyed(switches)
	var encoded_variables := _string_keyed(variables)
	var encoded_inventory := _string_keyed(inventory)
	var encoded_weapons := _string_keyed(weapons)
	var encoded_armors := _string_keyed(armors)
	var encoded_actor_names := _string_keyed(actor_name_overrides)
	return {
		"schema_version": 1,
		"switches": encoded_switches,
		"variables": encoded_variables,
		"self_switches": self_switches.duplicate(true),
		"inventory": encoded_inventory,
		"weapons": encoded_weapons,
		"armors": encoded_armors,
		"actor_name_overrides": encoded_actor_names,
		"party_actor_ids": party_actor_ids.duplicate(),
		"current_map_id": current_map_id,
		"player_cell": [player_cell.x, player_cell.y],
		"gold": gold,
	}


func load_snapshot(snapshot: Dictionary) -> void:
	_replace_dictionary(switches, _integer_keyed(snapshot.get("switches", {})))
	_replace_dictionary(variables, _integer_keyed(snapshot.get("variables", {})))
	_replace_dictionary(self_switches, snapshot.get("self_switches", {}))
	_replace_dictionary(inventory, _integer_keyed(snapshot.get("inventory", {})))
	_replace_dictionary(weapons, _integer_keyed(snapshot.get("weapons", {})))
	_replace_dictionary(armors, _integer_keyed(snapshot.get("armors", {})))
	_replace_dictionary(actor_name_overrides, _integer_keyed(snapshot.get("actor_name_overrides", {})))
	party_actor_ids.clear()
	for actor_id in snapshot.get("party_actor_ids", [1]):
		party_actor_ids.append(int(actor_id))
	current_map_id = int(snapshot.get("current_map_id", 7))
	var cell: Array = snapshot.get("player_cell", [12, 6])
	if cell.size() >= 2:
		player_cell = Vector2i(int(cell[0]), int(cell[1]))
	gold = int(snapshot.get("gold", 0))


func _self_switch_key(map_id: int, event_id: int, letter: String) -> String:
	return "%d:%d:%s" % [map_id, event_id, letter]


func _string_keyed(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in source:
		result[str(key)] = source[key]
	return result


func _integer_keyed(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in source:
		result[int(key)] = source[key]
	return result


func _replace_dictionary(target: Dictionary, source: Dictionary) -> void:
	target.clear()
	for key in source:
		target[key] = source[key]
