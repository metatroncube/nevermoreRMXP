extends RefCounted
class_name NevermoreDataRepository

const MAPS_PATH := "res://data/forest_slice.json"
const EVENTS_PATH := "res://data/rmxp_event_slice.json"
const DATABASE_PATH := "res://data/rmxp_runtime_database.json"
const VISUAL_MAPS_PATH := "res://data/rmxp_xp_autotile_demo.json"
const AUTOTILE_MAPPING_PATH := "res://data/rmxp_xp_autotile_mapping.json"
const ASSET_CATALOG_PATH := "res://data/rmxp_asset_preview_catalog.json"

var maps_by_id: Dictionary = {}
var event_data: Dictionary = {}
var database: Dictionary = {}
var visual_maps_by_id: Dictionary = {}
var autotile_mapping: Dictionary = {}
var asset_catalog: Dictionary = {}
var load_errors: Array[String] = []


func load_all() -> Dictionary:
	load_errors.clear()
	maps_by_id.clear()
	event_data.clear()
	database.clear()
	visual_maps_by_id.clear()
	autotile_mapping.clear()
	asset_catalog.clear()
	var map_payload := _read_json(MAPS_PATH)
	for map_record: Dictionary in map_payload.get("maps", []):
		var map_id := int(map_record.get("legacy_map_id", 0))
		if map_id > 0:
			maps_by_id[map_id] = map_record
	event_data = _read_json(EVENTS_PATH)
	database = _read_json(DATABASE_PATH)
	var visual_payload := _read_json(VISUAL_MAPS_PATH)
	for visual_map: Dictionary in visual_payload.get("maps", []):
		visual_maps_by_id[int(visual_map.get("legacy_map_id", 0))] = visual_map
	autotile_mapping = _read_json(AUTOTILE_MAPPING_PATH)
	asset_catalog = _read_json(ASSET_CATALOG_PATH)
	return {"ok": load_errors.is_empty(), "errors": load_errors.duplicate(), "map_count": maps_by_id.size(), "table_count": database.get("tables", {}).size()}


func get_map(map_id: int) -> Dictionary:
	return maps_by_id.get(map_id, {}).duplicate(true)


func get_visual_map(map_id: int) -> Dictionary:
	return visual_maps_by_id.get(map_id, {}).duplicate(true)


func get_autotile_shape_regions() -> Array:
	return autotile_mapping.get("shape_regions", []).duplicate(true)


func get_actor_asset_reference(actor_id: int) -> Dictionary:
	var player: Dictionary = asset_catalog.get("player", {})
	if int(player.get("legacy_actor_id", -1)) == actor_id:
		return player.duplicate(true)
	for actor: Dictionary in asset_catalog.get("actors", []):
		if int(actor.get("legacy_actor_id", -1)) == actor_id:
			return actor.duplicate(true)
	return {}


func has_map(map_id: int) -> bool:
	return maps_by_id.has(map_id)


func get_map_events(map_id: int) -> Array:
	var event_maps: Dictionary = event_data.get("maps", {})
	return event_maps.get(str(map_id), []).duplicate(true)


func get_map_event(map_id: int, event_id: int) -> Dictionary:
	for event: Dictionary in get_map_events(map_id):
		if int(event.get("event_id", -1)) == event_id:
			return event
	return {}


func get_common_event(common_event_id: int) -> Dictionary:
	var common_events: Dictionary = event_data.get("common_events", {})
	return common_events.get(str(common_event_id), {}).duplicate(true)


func get_event_data() -> Dictionary:
	return event_data.duplicate(true)


func get_table_status(table_name: String) -> String:
	var table: Dictionary = database.get("tables", {}).get(table_name.to_lower(), {})
	return str(table.get("status", "unknown_table"))


func get_database_record(table_name: String, legacy_id: int) -> Dictionary:
	var table: Dictionary = database.get("tables", {}).get(table_name.to_lower(), {})
	if table.is_empty() or str(table.get("status", "")) == "not_exported":
		return {}
	var records: Dictionary = table.get("records", {})
	return records.get(str(legacy_id), {}).duplicate(true)


func get_database_slot_status(table_name: String, legacy_id: int) -> String:
	var table: Dictionary = database.get("tables", {}).get(table_name.to_lower(), {})
	if table.is_empty():
		return "unknown_table"
	var status := str(table.get("status", "unknown"))
	if status == "not_exported":
		return status
	if table.get("records", {}).has(str(legacy_id)):
		return "record"
	for empty_id in table.get("empty_slot_ids", []):
		if int(empty_id) == legacy_id:
			return "empty_slot"
	return "id_not_present"


func get_actor(legacy_id: int) -> Dictionary:
	return get_database_record("actors", legacy_id)


func get_class_record(legacy_id: int) -> Dictionary:
	return get_database_record("classes", legacy_id)


func get_enemy(legacy_id: int) -> Dictionary:
	return get_database_record("enemies", legacy_id)


func get_item(legacy_id: int) -> Dictionary:
	return get_database_record("items", legacy_id)


func get_weapon(legacy_id: int) -> Dictionary:
	return get_database_record("weapons", legacy_id)


func get_armor(legacy_id: int) -> Dictionary:
	return get_database_record("armors", legacy_id)


func get_state(legacy_id: int) -> Dictionary:
	return get_database_record("states", legacy_id)


func get_troop(legacy_id: int) -> Dictionary:
	return get_database_record("troops", legacy_id)


func get_skill(legacy_id: int) -> Dictionary:
	return get_database_record("skills", legacy_id)


func get_animation(legacy_id: int) -> Dictionary:
	return get_database_record("animations", legacy_id)


func get_enemy_battle_definition(legacy_id: int) -> Dictionary:
	var record := get_enemy(legacy_id)
	if record.is_empty():
		return {}
	var attributes: Dictionary = record.get("attributes", {}).duplicate(true)
	return {
		"legacy_id": legacy_id,
		"name": record.get("name", ""),
		"attributes": attributes,
		"skills": record.get("skills", []).duplicate(true),
		"source_fields": record.get("source_fields", {}).duplicate(true),
		"attribute_source": record.get("attribute_source", ""),
	}


func get_singleton_record(table_name: String) -> Dictionary:
	var table: Dictionary = database.get("tables", {}).get(table_name.to_lower(), {})
	if table.is_empty() or str(table.get("status", "")) == "not_exported":
		return {}
	var records: Dictionary = table.get("records", {})
	return records.get("root", {}).duplicate(true)


func get_system() -> Dictionary:
	return get_singleton_record("system")


func _read_json(resource_path: String) -> Dictionary:
	var file := FileAccess.open(resource_path, FileAccess.READ)
	if file == null:
		load_errors.append("Could not read %s (error %d)." % [resource_path, FileAccess.get_open_error()])
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		load_errors.append("Invalid JSON object in %s." % resource_path)
		return {}
	return parsed
