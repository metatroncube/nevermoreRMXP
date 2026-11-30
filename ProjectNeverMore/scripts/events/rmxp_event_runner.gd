extends RefCounted
class_name RMXPEventRunner

const MAX_STEPS := 20000
const MAX_CALL_DEPTH := 64

var switches: Dictionary = {}
var variables: Dictionary = {}
var self_switches: Dictionary = {}
var inventory: Dictionary = {}

var _data: Dictionary = {}
var _frames: Array[Dictionary] = []
var _warnings: Array[Dictionary] = []
var _waiting_kind: String = ""
var _pending_transfer: Dictionary = {}


func load_event_data(data: Dictionary) -> void:
	_data = data


func start_map_event(map_id: int, event_id: int) -> Dictionary:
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

	var selected_page: Dictionary = {}
	for page: Dictionary in event.get("pages", []):
		if _page_conditions_met(map_id, event_id, page.get("conditions", {})):
			selected_page = page
	if selected_page.is_empty():
		return _result("no_active_page")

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
	_waiting_kind = ""
	return _advance()


func _reset_execution() -> void:
	_frames.clear()
	_warnings.clear()
	_waiting_kind = ""
	_pending_transfer.clear()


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
			111:
				var condition := _evaluate_condition(params)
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
			121:
				_apply_switch_command(params, source)
			122:
				_apply_variable_command(params, source)
			123:
				_apply_self_switch_command(params, source)
			126:
				_apply_item_command(params, source)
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
				var loop_end := _find_loop_end(commands, pc, int(command.get("indent", 0)))
				_warn(source, "Loop semantics are not implemented; the entire loop body was skipped.")
				frame["pc"] = loop_end + 1
			113, 413:
				_warn(source, "Orphaned loop-control command was skipped.")
			108, 408:
				pass
			355, 655:
				_warn(source, "Ruby script text is preserved but never executed.")
			_:
				_warn(source, "Unsupported RMXP command %d was skipped." % code)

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


func _evaluate_condition(params: Array) -> Dictionary:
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
	if first_id < 0 or last_id < first_id or operation not in [0, 1, 2]:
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
