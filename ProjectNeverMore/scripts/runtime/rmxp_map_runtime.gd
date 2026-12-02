extends RefCounted
class_name NevermoreMapRuntime

var repository
var current_map_id: int = 0
var current_map: Dictionary = {}
var erased_event_ids: Dictionary = {}


func configure(data_repository) -> void:
	repository = data_repository


func load_map(map_id: int, spawn_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	if repository == null:
		return {"ok": false, "status": "not_configured"}
	var map_data: Dictionary = repository.get_map(map_id)
	if map_data.is_empty():
		return {"ok": false, "status": "map_not_found", "legacy_map_id": map_id}
	current_map_id = map_id
	current_map = map_data
	erased_event_ids.clear()
	var resolved_spawn := spawn_cell
	if spawn_cell.x < 0 or spawn_cell.y < 0:
		resolved_spawn = Vector2i(0, 0)
	else:
		var dimensions: Array = map_data.get("size_cells", [])
		var width := int(map_data.get("width", dimensions[0] if dimensions.size() > 0 else 20))
		var height := int(map_data.get("height", dimensions[1] if dimensions.size() > 1 else 15))
		width = maxi(1, width)
		height = maxi(1, height)
		resolved_spawn = Vector2i(clampi(spawn_cell.x, 0, width - 1), clampi(spawn_cell.y, 0, height - 1))
	return {"ok": true, "status": "loaded", "legacy_map_id": map_id, "map": current_map.duplicate(true), "spawn_cell": resolved_spawn}


func get_map_event(event_id: int) -> Dictionary:
	if erased_event_ids.has(event_id):
		return {}
	if repository == null or current_map_id <= 0:
		return {}
	return repository.get_map_event(current_map_id, event_id)


func erase_event(event_id: int) -> void:
	if event_id > 0:
		erased_event_ids[event_id] = true


func events_at_cell(cell: Vector2i, trigger: int = -1) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if repository == null or current_map_id <= 0:
		return result
	for event: Dictionary in repository.get_map_events(current_map_id):
		if erased_event_ids.has(int(event.get("event_id", 0))):
			continue
		var position: Array = event.get("position", [])
		if position.size() < 2 or Vector2i(int(position[0]), int(position[1])) != cell:
			continue
		if trigger >= 0 and not _event_has_trigger(event, trigger):
			continue
		result.append(event)
	return result


func events_with_trigger(trigger: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if repository == null or current_map_id <= 0:
		return result
	for event: Dictionary in repository.get_map_events(current_map_id):
		if erased_event_ids.has(int(event.get("event_id", 0))):
			continue
		if _event_has_trigger(event, trigger):
			result.append(event)
	return result


func _event_has_trigger(event: Dictionary, trigger: int) -> bool:
	for page: Dictionary in event.get("pages", []):
		if int(page.get("trigger", -1)) == trigger:
			return true
	return false
