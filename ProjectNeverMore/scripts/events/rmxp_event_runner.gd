extends RefCounted
class_name RMXPEventRunner

const MAX_STEPS := 20000
const MAX_CALL_DEPTH := 64
const CommandRegistryScript = preload("res://scripts/events/rmxp_command_registry.gd")

var switches: Dictionary = {}
var variables: Dictionary = {}
var self_switches: Dictionary = {}
var inventory: Dictionary = {}
var weapons: Dictionary = {}
var armors: Dictionary = {}
var gold: int = 0
var _game_state: Object

var _data: Dictionary = {}
var _frames: Array[Dictionary] = []
var _warnings: Array[Dictionary] = []
var _waiting_kind: String = ""
var _pending_transfer: Dictionary = {}
var _pending_input: Dictionary = {}
var _command_registry


func _init() -> void:
	_command_registry = CommandRegistryScript.new()
	register_command_handler(108, Callable(self, "_command_comment"))
	register_command_handler(408, Callable(self, "_command_comment"))
	register_command_handler(121, Callable(self, "_command_switch"))
	register_command_handler(122, Callable(self, "_command_variable"))
	register_command_handler(123, Callable(self, "_command_self_switch"))
	register_command_handler(126, Callable(self, "_command_item"))
	register_command_handler(125, Callable(self, "_command_gold"))
	register_command_handler(127, Callable(self, "_command_weapon"))
	register_command_handler(128, Callable(self, "_command_armor"))
	register_command_handler(116, Callable(self, "_command_erase_event"))
	register_command_handler(355, Callable(self, "_command_ruby_audit"))
	register_command_handler(655, Callable(self, "_command_ruby_audit"))


func load_event_data(data: Dictionary) -> void:
	_data = data


func register_command_handler(command_code: int, handler: Callable, replace: bool = true) -> bool:
	return _command_registry.register(command_code, handler, replace)


func unregister_command_handler(command_code: int) -> void:
	_command_registry.unregister(command_code)


func bind_game_state(state: Object) -> void:
	if state == null:
		return
	_game_state = state
	var shared_switches: Variant = state.get("switches")
	var shared_variables: Variant = state.get("variables")
	var shared_self_switches: Variant = state.get("self_switches")
	var shared_inventory: Variant = state.get("inventory")
	if shared_switches is Dictionary:
		switches = shared_switches
	if shared_variables is Dictionary:
		variables = shared_variables
	if shared_self_switches is Dictionary:
		self_switches = shared_self_switches
	if shared_inventory is Dictionary:
		inventory = shared_inventory
	var shared_weapons: Variant = state.get("weapons")
	var shared_armors: Variant = state.get("armors")
	if shared_weapons is Dictionary:
		weapons = shared_weapons
	if shared_armors is Dictionary:
		armors = shared_armors
	gold = int(state.get("gold"))


func get_active_map_event_page(map_id: int, event_id: int) -> Dictionary:
	var events: Array = _data.get("maps", {}).get(str(map_id), [])
	for event: Dictionary in events:
		if int(event.get("event_id", -1)) != event_id:
			continue
		var selected_page: Dictionary = {}
		for page: Dictionary in event.get("pages", []):
			if _page_conditions_met(map_id, event_id, page.get("conditions", {})):
				selected_page = page
		return selected_page
	return {}


func start_map_event(map_id: int, event_id: int, expected_trigger: int = -1) -> Dictionary:
	_reset_execution()
	var events: Array = _data.get("maps", {}).get(str(map_id), [])
	var event: Dictionary = {}
	for candidate: Dictionary in events:
		if int(candidate.get("event_id", -1)) == event_id:
			event = candidate
			break
	if event.is_empty():
		_warn({}, "Map event was not present in the loaded slice.")
		return _result("not_found")

	var selected_page := get_active_map_event_page(map_id, event_id)
	if selected_page.is_empty():
		return _result("no_active_page")
	if expected_trigger >= 0 and int(selected_page.get("trigger", -1)) != expected_trigger:
		return _result("trigger_mismatch", {"active_trigger": int(selected_page.get("trigger", -1))})

	_push_frame(
		selected_page.get("commands", []),
		{
			"source_type": "map_event",
			"map_id": map_id,
			"event_id": event_id,
			"event_name": str(event.get("event_name", "")),
			"event_position": event.get("position", []),
			"page": int(selected_page.get("page", 0)),
			"trigger": int(selected_page.get("trigger", -1)),
		}
	)
	return _advance()


func start_common_event(common_event_id: int) -> Dictionary:
	_reset_execution()
	var common_events: Dictionary = _data.get("common_events", {})
	var event: Dictionary = common_events.get(str(common_event_id), {})
	if event.is_empty():
		_warn(
			{"source_type": "common_event", "common_event_id": common_event_id},
			"Common event was not present in the loaded slice."
		)
		return _result("not_found")
	_push_frame(
		event.get("commands", []),
		{"source_type": "common_event", "common_event_id": common_event_id}
	)
	return _advance()


func continue_dialogue() -> Dictionary:
	if _waiting_kind != "dialogue":
		return _invalid_resume("There is no dialogue waiting to be acknowledged.")
	_waiting_kind = ""
	return _advance()


func continue_wait() -> Dictionary:
	if _waiting_kind != "wait":
		return _invalid_resume("There is no wait command pending.")
	_waiting_kind = ""
	return _advance()


func submit_number_input(value: int) -> Dictionary:
	if _waiting_kind != "number_input":
		return _invalid_resume("There is no number input pending.")
	var variable_id := int(_pending_input.get("variable_id", 0))
	var digits := int(_pending_input.get("digits", 1))
	if value < 0 or str(value).length() > digits:
		return _invalid_resume("Number input exceeds its configured digit count.")
	variables[variable_id] = value
	_pending_input.clear()
	_waiting_kind = ""
	return _advance()


func submit_name_input(name: String) -> Dictionary:
	if _waiting_kind != "name_input":
		return _invalid_resume("There is no actor name input pending.")
	var actor_id := int(_pending_input.get("actor_id", 0))
	var max_chars := int(_pending_input.get("max_chars", 1))
	if actor_id <= 0 or name.length() > max_chars:
		return _invalid_resume("Actor name input is invalid or too long.")
	if _game_state != null:
		var names: Dictionary = _game_state.get("actor_name_overrides")
		names[actor_id] = name
	_pending_input.clear()
	_waiting_kind = ""
	return _advance()


func submit_choice(choice_index: int) -> Dictionary:
	if _waiting_kind != "choice":
		return _invalid_resume("There is no choice waiting for a selection.")
	var frame: Dictionary = _frames.back()
	var choice: Dictionary = frame.get("pending_choice", {})
	var choices: Array = choice.get("options", [])
	var cancel_type := int(choice.get("cancel_type", -1))
	if choice_index < 0 or (choice_index >= choices.size() and choice_index != cancel_type):
		return _invalid_resume("Choice index is outside the offered options.")
	frame["choice_selection"] = choice_index
	frame["choice_indent"] = int(choice.get("indent", 0))
	frame["choice_cancel_type"] = int(choice.get("cancel_type", -1))
	frame["choice_branch_taken"] = false
	frame.erase("pending_choice")
	_waiting_kind = ""
	return _advance()


func resolve_transfer(handled: bool) -> Dictionary:
	if _waiting_kind != "transfer":
		return _invalid_resume("There is no transfer waiting for a result.")
	if not handled:
		_warn(_pending_transfer, "Transfer target was not applied by the host.")
	_pending_transfer.clear()
	_pending_input.clear()
	_waiting_kind = ""
	return _advance()


func _reset_execution() -> void:
	_frames.clear()
	_warnings.clear()
	_waiting_kind = ""
	_pending_transfer.clear()
	_pending_input.clear()


func _push_frame(commands: Array, source: Dictionary) -> void:
	_frames.append({
		"commands": commands,
		"source": source,
		"pc": 0,
		"branch_stack": [],
	})


func _advance() -> Dictionary:
	var steps := 0
	while not _frames.is_empty():
		steps += 1
		if steps > MAX_STEPS:
			_warn(_current_source({}), "Command budget exceeded; execution stopped.")
			_frames.clear()
			return _result("step_limit")

		var frame: Dictionary = _frames.back()
		var commands: Array = frame["commands"]
		var pc := int(frame["pc"])
		if pc >= commands.size():
			_frames.pop_back()
			continue

		var command: Dictionary = commands[pc]
		frame["pc"] = pc + 1
		var code := int(command.get("code", -1))
		var params: Array = command.get("params", [])
		var source := _current_source(command)

		match code:
			0:
				_frames.pop_back()
			101:
				var lines: Array[String] = []
				var next_pc := int(frame["pc"])
				while next_pc < commands.size() and int(commands[next_pc].get("code", -1)) == 401:
					var line_params: Array = commands[next_pc].get("params", [])
					lines.append(str(line_params[0]) if not line_params.is_empty() else "")
					next_pc += 1
				frame["pc"] = next_pc
				_waiting_kind = "dialogue"
				return _result("waiting_dialogue", {
					"type": "dialogue",
					"source": source,
					"window": params.duplicate(true),
					"lines": lines,
				})
			102:
				var options: Array = params[0] if not params.is_empty() and params[0] is Array else []
				var cancel_type := int(params[1]) if params.size() > 1 else -1
				frame["pending_choice"] = {
					"options": options.duplicate(true),
					"cancel_type": cancel_type,
					"indent": int(command.get("indent", 0)),
				}
				_waiting_kind = "choice"
				return _result("waiting_choice", {
					"type": "choice",
					"source": source,
					"options": options.duplicate(true),
					"cancel_type": cancel_type,
				})
			103:
				if params.size() < 2:
					_warn(source, "Number input command has incomplete parameters.")
					continue
				_pending_input = {"variable_id": int(params[0]), "digits": int(params[1])}
				_waiting_kind = "number_input"
				return _result("waiting_number_input", {"type": "number_input", "source": source, "variable_id": int(params[0]), "digits": int(params[1])})
			104:
				if params.size() < 2:
					_warn(source, "Name input command has incomplete parameters.")
					continue
				_pending_input = {"actor_id": int(params[0]), "max_chars": int(params[1])}
				_waiting_kind = "name_input"
				return _result("waiting_name_input", {"type": "name_input", "source": source, "actor_id": int(params[0]), "max_chars": int(params[1])})
			106:
				var frames := int(params[0]) if not params.is_empty() else 0
				_waiting_kind = "wait"
				return _result("waiting_wait", {"type": "wait", "source": source, "frames": maxi(0, frames)})
			116:
				_frames.clear()
				return _result("event_erased", {"source": source})
			111:
				var condition := _evaluate_condition(params, source)
				var markers := _find_branch_markers(commands, pc, int(command.get("indent", 0)))
				if not bool(condition.get("known", false)):
					_warn(source, str(condition.get("reason", "Unsupported conditional branch.")))
					frame["pc"] = int(markers.get("end", commands.size() - 1)) + 1
				elif bool(condition.get("value", false)):
					_push_branch_state(frame, int(command.get("indent", 0)), true)
				elif int(markers.get("else", -1)) >= 0:
					_push_branch_state(frame, int(command.get("indent", 0)), false)
					frame["pc"] = int(markers["else"]) + 1
				else:
					frame["pc"] = int(markers.get("end", commands.size() - 1)) + 1
			117:
				if params.is_empty():
					_warn(source, "Common-event call has no ID.")
					continue
				var common_id := int(params[0])
				var common_events: Dictionary = _data.get("common_events", {})
				var common: Dictionary = common_events.get(str(common_id), {})
				if common.is_empty():
					_warn(source, "Referenced common event %d is missing." % common_id)
					continue
				if _frames.size() >= MAX_CALL_DEPTH:
					_warn(source, "Common-event call depth limit exceeded.")
					continue
				var caller_source: Dictionary = frame.get("source", {})
				var common_source := {
					"source_type": "common_event",
					"common_event_id": common_id,
				}
				for key in ["map_id", "event_id", "event_name", "page", "trigger"]:
					if caller_source.has(key):
						common_source[key] = caller_source[key]
				_push_frame(
					common.get("commands", []),
					common_source
				)
			115:
				_frames.clear()
				return _result("aborted")
			201:
				var transfer := _resolve_transfer(params, source)
				if transfer.is_empty():
					continue
				_pending_transfer = transfer
				_waiting_kind = "transfer"
				return _result("waiting_transfer", {
					"type": "transfer",
					"source": source,
					"target_map_id": int(transfer["target_map_id"]),
					"target_x": int(transfer["target_x"]),
					"target_y": int(transfer["target_y"]),
					"direction": int(transfer["direction"]),
					"fade_type": int(transfer["fade_type"]),
				})
			401:
				_waiting_kind = "dialogue"
				return _result("waiting_dialogue", {
					"type": "dialogue",
					"source": source,
					"lines": [str(params[0]) if not params.is_empty() else ""],
				})
			402, 403:
				_handle_choice_branch(frame, command, pc)
			404:
				_clear_choice_state(frame)
			411:
				_handle_else(frame, commands, pc, command)
			412:
				_pop_branch_state(frame, int(command.get("indent", 0)))
			112:
				pass
			113:
				var loop_end := _find_loop_end(commands, pc, int(command.get("indent", 0)))
				if loop_end < commands.size() - 1:
					frame["pc"] = loop_end + 1
				else:
					_warn(source, "Loop break has no matching loop end.")
			413:
				var loop_start := _find_loop_start(commands, pc, int(command.get("indent", 0)))
				if loop_start >= 0:
					frame["pc"] = loop_start + 1
				else:
					_warn(source, "Loop end has no matching loop start.")
			118:
				pass
			119:
				var label_name := str(params[0]) if not params.is_empty() else ""
				var label_index := _find_label(commands, label_name)
				if label_index >= 0:
					frame["pc"] = label_index + 1
				else:
					_warn(source, "Jump target label '%s' was not found." % label_name)
			_:
				var dispatch_result: Dictionary = _command_registry.dispatch(command, {"source": source, "runner": self})
				if not bool(dispatch_result.get("handled", false)):
					_warn(source, "Unsupported RMXP command %d was skipped." % code)
					continue
				var handler_result: Variant = dispatch_result.get("result")
				if handler_result is Dictionary and handler_result.has("status"):
					var status := str(handler_result.get("status", "continue"))
					if status != "continue":
						if status.begins_with("waiting_"):
							_waiting_kind = status.trim_prefix("waiting_")
						return _result(status, handler_result.get("action", {}))

	return _result("done")


func _page_conditions_met(map_id: int, event_id: int, conditions: Dictionary) -> bool:
	if bool(conditions.get("switch1_valid", false)):
		if not bool(switches.get(int(conditions.get("switch1_id", 0)), false)):
			return false
	if bool(conditions.get("switch2_valid", false)):
		if not bool(switches.get(int(conditions.get("switch2_id", 0)), false)):
			return false
	if bool(conditions.get("variable_valid", false)):
		var variable_id := int(conditions.get("variable_id", 0))
		if int(variables.get(variable_id, 0)) < int(conditions.get("variable_value", 0)):
			return false
	if bool(conditions.get("self_switch_valid", false)):
		var letter := str(conditions.get("self_switch_ch", ""))
		if not bool(self_switches.get(_self_switch_key(map_id, event_id, letter), false)):
			return false
	return true


func _evaluate_condition(params: Array, source: Dictionary = {}) -> Dictionary:
	if params.is_empty():
		return {"known": false, "reason": "Conditional branch has no condition type."}
	var condition_type := int(params[0])
	if condition_type == 0 and params.size() >= 3:
		var switch_id := int(params[1])
		var mode := int(params[2])
		if mode in [0, 1]:
			var is_on := bool(switches.get(switch_id, false))
			return {"known": true, "value": is_on if mode == 0 else not is_on}
	if condition_type == 1 and params.size() >= 5:
		var variable_id := int(params[1])
		var comparison := int(params[2])
		var operand_type := int(params[3])
		var operand: int
		if operand_type == 0:
			operand = int(params[4])
		elif operand_type == 1:
			operand = int(variables.get(int(params[4]), 0))
		else:
			return {"known": false, "reason": "Variable condition operand type %d is unsupported." % operand_type}
		var value := int(variables.get(variable_id, 0))
		match comparison:
			0: return {"known": true, "value": value == operand}
			1: return {"known": true, "value": value >= operand}
			2: return {"known": true, "value": value <= operand}
			3: return {"known": true, "value": value > operand}
			4: return {"known": true, "value": value < operand}
			5: return {"known": true, "value": value != operand}
	if condition_type == 2 and params.size() >= 3:
		var letter := str(params[1])
		if not source.has("map_id") or not source.has("event_id") or letter not in ["A", "B", "C", "D"]:
			return {"known": false, "reason": "Self-switch condition lacks valid map-event context."}
		var expected_on := int(params[2]) == 0
		var actual_on := bool(self_switches.get(_self_switch_key(int(source["map_id"]), int(source["event_id"]), letter), false))
		return {"known": true, "value": actual_on == expected_on}
	if condition_type == 12:
		return {"known": false, "reason": "Ruby script condition was not evaluated."}
	return {"known": false, "reason": "Conditional branch type %d is unsupported." % condition_type}


func _apply_switch_command(params: Array, source: Dictionary) -> void:
	if params.size() < 3:
		_warn(source, "Switch command has incomplete parameters.")
		return
	var first_id := int(params[0])
	var last_id := int(params[1])
	var operation := int(params[2])
	if first_id < 0 or last_id < first_id or operation not in [0, 1]:
		_warn(source, "Switch command parameters are outside the supported range.")
		return
	for switch_id in range(first_id, last_id + 1):
		switches[switch_id] = operation == 0


func _apply_variable_command(params: Array, source: Dictionary) -> void:
	if params.size() < 5:
		_warn(source, "Variable command has incomplete parameters.")
		return
	var first_id := int(params[0])
	var last_id := int(params[1])
	var operation := int(params[2])
	var operand_type := int(params[3])
	if first_id < 0 or last_id < first_id or operation not in [0, 1, 2, 3, 4, 5]:
		_warn(source, "Variable command parameters are outside the supported range.")
		return
	if operand_type not in [0, 1]:
		_warn(source, "Variable operand type %d is unsupported." % operand_type)
		return
	var operand_id_or_value := int(params[4])
	var operand := int(variables.get(operand_id_or_value, 0)) if operand_type == 1 else operand_id_or_value
	for variable_id in range(first_id, last_id + 1):
		var current := int(variables.get(variable_id, 0))
		match operation:
			0: current = operand
			1: current += operand
			2: current -= operand
			3: current *= operand
			4:
				if operand == 0:
					_warn(source, "Variable division by zero was skipped.")
					continue
				current = int(current / operand)
			5:
				if operand == 0:
					_warn(source, "Variable modulo by zero was skipped.")
					continue
				current = current % operand
		variables[variable_id] = current


func _apply_self_switch_command(params: Array, source: Dictionary) -> void:
	if params.size() < 2:
		_warn(source, "Self-switch command has incomplete parameters.")
		return
	if not source.has("map_id") or not source.has("event_id"):
		_warn(source, "Self-switch command has no map-event context.")
		return
	var letter := str(params[0])
	var operation := int(params[1])
	if letter not in ["A", "B", "C", "D"] or operation not in [0, 1]:
		_warn(source, "Self-switch letter or operation is unsupported.")
		return
	var key := _self_switch_key(
		int(source["map_id"]),
		int(source["event_id"]),
		letter
	)
	self_switches[key] = operation == 0


func _apply_item_command(params: Array, source: Dictionary) -> void:
	if params.size() < 4:
		_warn(source, "Item command has incomplete parameters.")
		return
	var item_id := int(params[0])
	var operation := int(params[1])
	var operand_type := int(params[2])
	if operation not in [0, 1] or operand_type not in [0, 1]:
		_warn(source, "Item operation or operand type is unsupported.")
		return
	var amount := int(params[3])
	if operand_type == 1:
		amount = int(variables.get(amount, 0))
	if amount < 0:
		_warn(source, "Negative item amount is invalid.")
		return
	var current := int(inventory.get(item_id, 0))
	inventory[item_id] = maxi(0, current + amount if operation == 0 else current - amount)


func _apply_gold_command(params: Array, source: Dictionary) -> void:
	if params.size() < 3:
		_warn(source, "Gold command has incomplete parameters.")
		return
	var amount := int(params[2])
	if int(params[1]) == 0:
		gold = maxi(0, gold + amount if int(params[0]) == 0 else gold - amount)
	elif int(params[1]) == 1:
		var variable_amount := int(variables.get(amount, 0))
		gold = maxi(0, gold + variable_amount if int(params[0]) == 0 else gold - variable_amount)
	else:
		_warn(source, "Gold operand type is unsupported.")
		return
	if _game_state != null:
		_game_state.set("gold", gold)


func _apply_equipment_command(target: Dictionary, params: Array, source: Dictionary, kind: String) -> void:
	if params.size() < 4:
		_warn(source, "%s command has incomplete parameters." % kind)
		return
	var record_id := int(params[0])
	var amount := int(params[3])
	var operand_type := int(params[2])
	if operand_type == 1:
		amount = int(variables.get(amount, 0))
	elif operand_type != 0:
		_warn(source, "%s operand type is unsupported." % kind)
		return
	if record_id <= 0 or amount < 0 or int(params[1]) not in [0, 1]:
		_warn(source, "%s operation parameters are outside the supported range." % kind)
		return
	var count := int(target.get(record_id, 0))
	target[record_id] = maxi(0, count + amount if int(params[1]) == 0 else count - amount)


func _command_comment(_command: Dictionary, _context: Dictionary) -> void:
	pass


func _command_switch(command: Dictionary, _context: Dictionary) -> void:
	_apply_switch_command(command.get("params", []), _current_source(command))


func _command_variable(command: Dictionary, _context: Dictionary) -> void:
	_apply_variable_command(command.get("params", []), _current_source(command))


func _command_self_switch(command: Dictionary, _context: Dictionary) -> void:
	_apply_self_switch_command(command.get("params", []), _current_source(command))


func _command_item(command: Dictionary, _context: Dictionary) -> void:
	_apply_item_command(command.get("params", []), _current_source(command))


func _command_gold(command: Dictionary, _context: Dictionary) -> void:
	_apply_gold_command(command.get("params", []), _current_source(command))


func _command_weapon(command: Dictionary, _context: Dictionary) -> void:
	_apply_equipment_command(weapons, command.get("params", []), _current_source(command), "Weapon")


func _command_armor(command: Dictionary, _context: Dictionary) -> void:
	_apply_equipment_command(armors, command.get("params", []), _current_source(command), "Armor")


func _command_ruby_audit(command: Dictionary, _context: Dictionary) -> void:
	_warn(_current_source(command), "Ruby script text is preserved but never executed.")


func _resolve_transfer(params: Array, source: Dictionary) -> Dictionary:
	if params.size() < 6:
		_warn(source, "Transfer command has incomplete parameters.")
		return {}
	var designation := int(params[0])
	var map_id := int(params[1])
	var x := int(params[2])
	var y := int(params[3])
	if designation == 1:
		map_id = int(variables.get(map_id, 0))
		x = int(variables.get(x, 0))
		y = int(variables.get(y, 0))
	elif designation != 0:
		_warn(source, "Transfer designation %d is unsupported." % designation)
		return {}
	var result := source.duplicate(true)
	result["target_map_id"] = map_id
	result["target_x"] = x
	result["target_y"] = y
	result["direction"] = int(params[4])
	result["fade_type"] = int(params[5])
	return result


func _handle_choice_branch(frame: Dictionary, command: Dictionary, pc: int) -> void:
	if not frame.has("choice_selection"):
		_warn(_current_source(command), "Choice branch has no preceding selection.")
		return
	var indent := int(frame.get("choice_indent", 0))
	if bool(frame.get("choice_branch_taken", false)):
		frame["pc"] = _find_choice_end(frame["commands"], pc, indent) + 1
		_clear_choice_state(frame)
		return
	var params: Array = command.get("params", [])
	var selected := int(frame["choice_selection"])
	var matches := false
	if int(command.get("code", -1)) == 402 and not params.is_empty():
		matches = int(params[0]) == selected
	elif int(command.get("code", -1)) == 403:
		matches = selected == int(frame.get("choice_cancel_type", -1))
	if matches:
		frame["choice_branch_taken"] = true
	else:
		frame["pc"] = _find_next_choice_marker(frame["commands"], pc, indent)


func _handle_else(frame: Dictionary, commands: Array, pc: int, command: Dictionary) -> void:
	var indent := int(command.get("indent", 0))
	var branch_state := _find_branch_state(frame, indent)
	if branch_state.is_empty():
		_warn(_current_source(command), "Orphaned else marker was skipped.")
		return
	if bool(branch_state.get("condition_true", false)):
		var markers := _find_branch_markers(commands, pc, indent)
		frame["pc"] = int(markers.get("end", commands.size() - 1)) + 1
		_pop_branch_state(frame, indent)


func _find_branch_markers(commands: Array, start: int, indent: int) -> Dictionary:
	var else_index := -1
	for index in range(start + 1, commands.size()):
		var candidate: Dictionary = commands[index]
		if int(candidate.get("indent", -1)) != indent:
			continue
		var code := int(candidate.get("code", -1))
		if code == 411 and else_index < 0:
			else_index = index
		elif code == 412:
			return {"else": else_index, "end": index}
	return {"else": else_index, "end": commands.size() - 1}


func _find_loop_end(commands: Array, start: int, indent: int) -> int:
	for index in range(start + 1, commands.size()):
		var candidate: Dictionary = commands[index]
		if int(candidate.get("indent", -1)) == indent and int(candidate.get("code", -1)) == 413:
			return index
	return commands.size() - 1


func _find_loop_start(commands: Array, end: int, indent: int) -> int:
	for index in range(end - 1, -1, -1):
		var candidate: Dictionary = commands[index]
		if int(candidate.get("indent", -1)) == indent and int(candidate.get("code", -1)) == 112:
			return index
	return -1


func _find_label(commands: Array, label_name: String) -> int:
	for index in range(commands.size()):
		var candidate: Dictionary = commands[index]
		if int(candidate.get("code", -1)) == 118:
			var params: Array = candidate.get("params", [])
			if not params.is_empty() and str(params[0]) == label_name:
				return index
	return -1


func _find_next_choice_marker(commands: Array, start: int, indent: int) -> int:
	for index in range(start + 1, commands.size()):
		var candidate: Dictionary = commands[index]
		if int(candidate.get("indent", -1)) != indent:
			continue
		if int(candidate.get("code", -1)) in [402, 403, 404]:
			return index
	return commands.size()


func _find_choice_end(commands: Array, start: int, indent: int) -> int:
	for index in range(start + 1, commands.size()):
		var candidate: Dictionary = commands[index]
		if int(candidate.get("indent", -1)) == indent and int(candidate.get("code", -1)) == 404:
			return index
	return commands.size() - 1


func _push_branch_state(frame: Dictionary, indent: int, condition_true: bool) -> void:
	var branch_stack: Array = frame.get("branch_stack", [])
	branch_stack.append({"indent": indent, "condition_true": condition_true})
	frame["branch_stack"] = branch_stack


func _find_branch_state(frame: Dictionary, indent: int) -> Dictionary:
	var branch_stack: Array = frame.get("branch_stack", [])
	for index in range(branch_stack.size() - 1, -1, -1):
		var state: Dictionary = branch_stack[index]
		if int(state.get("indent", -1)) == indent:
			return state
	return {}


func _pop_branch_state(frame: Dictionary, indent: int) -> void:
	var branch_stack: Array = frame.get("branch_stack", [])
	for index in range(branch_stack.size() - 1, -1, -1):
		if int(branch_stack[index].get("indent", -1)) == indent:
			branch_stack.remove_at(index)
			break
	frame["branch_stack"] = branch_stack


func _clear_choice_state(frame: Dictionary) -> void:
	frame.erase("choice_selection")
	frame.erase("choice_indent")
	frame.erase("choice_cancel_type")
	frame.erase("choice_branch_taken")


func _current_source(command: Dictionary) -> Dictionary:
	if _frames.is_empty():
		return {}
	var frame: Dictionary = _frames.back()
	var source: Dictionary = frame.get("source", {}).duplicate(true)
	source["source_index"] = int(command.get("source_index", -1))
	source["code"] = int(command.get("code", -1))
	for key in ["command_type", "params", "source_text"]:
		if command.has(key):
			var value: Variant = command[key]
			if value is Array or value is Dictionary:
				source[key] = value.duplicate(true)
			else:
				source[key] = value
	return source


func _self_switch_key(map_id: int, event_id: int, letter: String) -> String:
	return "%d:%d:%s" % [map_id, event_id, letter]


func _warn(source: Dictionary, reason: String) -> void:
	var warning := source.duplicate(true)
	warning["reason"] = reason
	_warnings.append(warning)


func _result(status: String, action: Dictionary = {}) -> Dictionary:
	var result := {"status": status, "warnings": _warnings.duplicate(true)}
	if not action.is_empty():
		result["action"] = action
	return result


func _invalid_resume(message: String) -> Dictionary:
	push_error(message)
	return _result("invalid_resume", {"error": message})
