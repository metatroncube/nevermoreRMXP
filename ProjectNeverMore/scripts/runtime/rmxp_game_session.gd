extends Node
class_name NevermoreGameSession

const DataRepositoryScript = preload("res://scripts/runtime/rmxp_data_repository.gd")
const GameStateScript = preload("res://scripts/runtime/rmxp_game_state.gd")
const MapRuntimeScript = preload("res://scripts/runtime/rmxp_map_runtime.gd")
const EventRunnerScript = preload("res://scripts/events/rmxp_event_runner.gd")

signal dialogue_requested(lines: Array, source: Dictionary)
signal choice_requested(options: Array, cancel_type: int, source: Dictionary)
signal number_input_requested(variable_id: int, digits: int, source: Dictionary)
signal name_input_requested(actor_id: int, max_chars: int, source: Dictionary)
signal map_transfer_requested(target_map_id: int, target_x: int, target_y: int, direction: int, fade_type: int, source: Dictionary)
signal event_result(result: Dictionary)
signal map_loaded(map_id: int, map_data: Dictionary)

var repository
var game_state
var map_runtime
var event_runner
var _pending_transfer: Dictionary = {}


func initialize(start_map_id: int = 7, start_cell: Vector2i = Vector2i(12, 6)) -> Dictionary:
	repository = DataRepositoryScript.new()
	var load_result: Dictionary = repository.load_all()
	game_state = GameStateScript.new()
	map_runtime = MapRuntimeScript.new()
	map_runtime.configure(repository)
	event_runner = EventRunnerScript.new()
	event_runner.load_event_data(repository.get_event_data())
	event_runner.bind_game_state(game_state)
	var map_result := load_map(start_map_id, start_cell)
	return {"ok": bool(load_result.get("ok", false)) and bool(map_result.get("ok", false)), "data": load_result, "map": map_result}


func load_map(map_id: int, spawn_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	if map_runtime == null or game_state == null:
		return {"ok": false, "status": "session_not_initialized"}
	var result: Dictionary = map_runtime.load_map(map_id, spawn_cell)
	if bool(result.get("ok", false)):
		game_state.current_map_id = map_id
		game_state.player_cell = result.get("spawn_cell", Vector2i.ZERO)
		map_loaded.emit(map_id, result.get("map", {}).duplicate(true))
	return result


func interact_at_cell(cell: Vector2i) -> Dictionary:
	if map_runtime == null or event_runner == null:
		return {"status": "session_not_initialized"}
	for event: Dictionary in map_runtime.events_at_cell(cell):
		var event_id := int(event.get("event_id", 0))
		var active_page: Dictionary = event_runner.get_active_map_event_page(game_state.current_map_id, event_id)
		if active_page.is_empty():
			continue
		var active_trigger := int(active_page.get("trigger", -1))
		# E interaction may activate both RMXP action-button events and touch pickups.
		if active_trigger not in [0, 1]:
			continue
		var result := start_map_event(event_id, active_trigger)
		if str(result.get("status", "")) not in ["no_active_page", "not_found", "trigger_mismatch"]:
			return result
	return {"status": "no_interactable_event", "legacy_map_id": game_state.current_map_id, "cell": [cell.x, cell.y]}


func interact_adjacent() -> Dictionary:
	if game_state == null:
		return {"status": "session_not_initialized"}
	for offset: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var result := interact_at_cell(game_state.player_cell + offset)
		if str(result.get("status", "")) != "no_interactable_event":
			return result
	return {"status": "no_interactable_event", "legacy_map_id": game_state.current_map_id}


func on_player_enter_cell(cell: Vector2i) -> Dictionary:
	if map_runtime == null:
		return {"status": "session_not_initialized"}
	game_state.player_cell = cell
	for event: Dictionary in map_runtime.events_at_cell(cell, 1):
		var result := start_map_event(int(event.get("event_id", 0)), 1)
		if str(result.get("status", "")) not in ["no_active_page", "not_found", "trigger_mismatch"]:
			return result
	return {"status": "no_player_touch_event", "legacy_map_id": game_state.current_map_id, "cell": [cell.x, cell.y]}


func run_autorun_event() -> Dictionary:
	if map_runtime == null:
		return {"status": "session_not_initialized"}
	for event: Dictionary in map_runtime.events_with_trigger(3):
		var result := start_map_event(int(event.get("event_id", 0)), 3)
		if str(result.get("status", "")) not in ["no_active_page", "not_found", "trigger_mismatch"]:
			return result
	return {"status": "no_autorun_event", "legacy_map_id": game_state.current_map_id}


func start_map_event(event_id: int, expected_trigger: int = -1) -> Dictionary:
	if event_runner == null or game_state == null:
		return {"status": "session_not_initialized"}
	return _publish_result(event_runner.start_map_event(game_state.current_map_id, event_id, expected_trigger))


func start_common_event(common_event_id: int) -> Dictionary:
	if event_runner == null:
		return {"status": "session_not_initialized"}
	return _publish_result(event_runner.start_common_event(common_event_id))


func continue_dialogue() -> Dictionary:
	if event_runner == null:
		return {"status": "session_not_initialized"}
	return _publish_result(event_runner.continue_dialogue())


func submit_choice(choice_index: int) -> Dictionary:
	if event_runner == null:
		return {"status": "session_not_initialized"}
	return _publish_result(event_runner.submit_choice(choice_index))


func submit_number_input(value: int) -> Dictionary:
	return _publish_result(event_runner.submit_number_input(value)) if event_runner != null else {"status": "session_not_initialized"}


func submit_name_input(actor_name: String) -> Dictionary:
	return _publish_result(event_runner.submit_name_input(actor_name)) if event_runner != null else {"status": "session_not_initialized"}


func continue_wait() -> Dictionary:
	return _publish_result(event_runner.continue_wait()) if event_runner != null else {"status": "session_not_initialized"}


func resolve_transfer(handled: bool = true) -> Dictionary:
	if event_runner == null:
		return {"status": "session_not_initialized"}
	var transfer_result := {"ok": true}
	if handled and not _pending_transfer.is_empty():
		var destination := Vector2i(int(_pending_transfer.get("target_x", 0)), int(_pending_transfer.get("target_y", 0)))
		transfer_result = load_map(int(_pending_transfer.get("target_map_id", 0)), destination)
		if not bool(transfer_result.get("ok", false)):
			handled = false
	_pending_transfer.clear()
	var result: Dictionary = event_runner.resolve_transfer(handled)
	if not transfer_result.get("ok", true):
		result["map_transfer_error"] = transfer_result
	return _publish_result(result)


func get_map_event(event_id: int) -> Dictionary:
	return map_runtime.get_map_event(event_id) if map_runtime != null else {}


func get_map(map_id: int) -> Dictionary:
	return repository.get_map(map_id) if repository != null else {}


func get_common_event(common_event_id: int) -> Dictionary:
	return repository.get_common_event(common_event_id) if repository != null else {}


func get_table_status(table_name: String) -> String:
	return repository.get_table_status(table_name) if repository != null else "session_not_initialized"


func get_database_record(table_name: String, legacy_id: int) -> Dictionary:
	return repository.get_database_record(table_name, legacy_id) if repository != null else {}


func get_database_slot_status(table_name: String, legacy_id: int) -> String:
	return repository.get_database_slot_status(table_name, legacy_id) if repository != null else "session_not_initialized"


func _publish_result(result: Dictionary) -> Dictionary:
	var status := str(result.get("status", ""))
	var action: Dictionary = result.get("action", {})
	match status:
		"waiting_dialogue":
			dialogue_requested.emit(action.get("lines", []), action.get("source", {}))
		"waiting_choice":
			choice_requested.emit(action.get("options", []), int(action.get("cancel_type", -1)), action.get("source", {}))
		"waiting_transfer":
			_pending_transfer = action.duplicate(true)
			map_transfer_requested.emit(
				int(action.get("target_map_id", 0)),
				int(action.get("target_x", 0)),
				int(action.get("target_y", 0)),
				int(action.get("direction", 0)),
				int(action.get("fade_type", 0)),
				action.get("source", {})
			)
		"waiting_number_input":
			number_input_requested.emit(int(action.get("variable_id", 0)), int(action.get("digits", 1)), action.get("source", {}))
		"waiting_name_input":
			name_input_requested.emit(int(action.get("actor_id", 0)), int(action.get("max_chars", 1)), action.get("source", {}))
		"waiting_wait":
			_continue_after_wait(int(action.get("frames", 0)))
		"event_erased":
			if map_runtime != null:
				map_runtime.erase_event(int(action.get("source", {}).get("event_id", 0)))
	event_result.emit(result.duplicate(true))
	return result


func _continue_after_wait(frames: int) -> void:
	if frames <= 0:
		continue_wait()
		return
	await get_tree().create_timer(float(frames) / 60.0).timeout
	if event_runner != null:
		_publish_result(event_runner.continue_wait())
