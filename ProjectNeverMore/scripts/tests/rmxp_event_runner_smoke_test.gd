extends SceneTree

const RunnerScript = preload("res://scripts/events/rmxp_event_runner.gd")

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var runner: RMXPEventRunner = RunnerScript.new()
	runner.load_event_data(_fixture_data())
	runner.switches[5] = true
	runner.variables[7] = 2
	runner.self_switches["7:1:B"] = true

	var result: Dictionary = runner.start_map_event(7, 1)
	_expect(result.get("status") == "waiting_dialogue", "Expected dialogue after nested common events.")
	_expect(result.get("action", {}).get("source", {}).get("page") == 1, "Wrong event page was selected.")
	_expect(
		result.get("action", {}).get("lines", []).size() == 2,
		"Dialogue continuation lines were not grouped."
	)
	_expect(bool(runner.switches.get(2, false)), "Nested common event did not set its switch.")
	_expect(bool(runner.switches.get(3, false)), "Outer common event did not set its switch.")
	_expect(
		bool(runner.self_switches.get("7:1:A", false)),
		"Nested common event lost its calling map-event context."
	)
	_expect(int(runner.variables.get(2, 0)) == 5, "Nested common-event variable write failed.")

	result = runner.continue_dialogue()
	_expect(result.get("status") == "waiting_choice", "Dialogue acknowledgement did not advance to choice.")
	result = runner.submit_choice(1)
	_expect(result.get("status") == "waiting_transfer", "Choice continuation did not reach transfer.")
	_expect(int(runner.inventory.get(14, 0)) == 2, "Chosen item branch did not update inventory.")
	_expect(int(runner.variables.get(4, 0)) == 0, "Unchosen branch was executed.")
	_expect(int(runner.variables.get(6, 0)) == 0, "Ruby script condition body was guessed.")
	_expect(int(runner.variables.get(8, 0)) == 8, "Execution did not continue after a skipped script condition.")
	_expect(int(result.get("action", {}).get("target_map_id", 0)) == 9, "Fixed transfer target was altered.")

	result = runner.resolve_transfer(false)
	_expect(result.get("status") == "done", "Transfer acknowledgement did not finish the event.")
	_expect(bool(runner.switches.get(1, false)), "Map event switch write was not applied.")
	_expect(int(runner.variables.get(3, 0)) == 9, "Map event variable write was not applied.")
	_expect(int(runner.variables.get(9, 0)) == 1, "True switch condition did not execute its branch.")
	_expect(int(runner.variables.get(10, 0)) == 2, "False variable condition did not enter its else branch.")

	var saw_script_warning := false
	var saw_unknown_warning := false
	var saw_condition_warning := false
	for warning: Dictionary in result.get("warnings", []):
		var code := int(warning.get("code", -1))
		if code == 355:
			saw_script_warning = warning.get("common_event_id") == 1
		elif code == 509:
			saw_unknown_warning = warning.get("common_event_id") == 1
		elif code == 111:
			saw_condition_warning = warning.get("common_event_id") == 1
	_expect(saw_script_warning, "Ruby script skip was not source-located.")
	_expect(saw_unknown_warning, "Unknown command skip was not source-located.")
	_expect(saw_condition_warning, "Unsupported condition skip was not source-located.")

	runner.variables[168] = 10
	runner.variables[169] = 20
	runner.variables[170] = 30
	result = runner.start_map_event(7, 2)
	var transfer: Dictionary = result.get("action", {})
	_expect(result.get("status") == "waiting_transfer", "Variable transfer did not yield a transfer request.")
	_expect(
		int(transfer.get("target_map_id", 0)) == 10
		and int(transfer.get("target_x", 0)) == 20
		and int(transfer.get("target_y", 0)) == 30,
		"Variable transfer did not resolve map, X, and Y operands."
	)
	result = runner.resolve_transfer(true)
	_expect(result.get("status") == "done", "Handled variable transfer did not finish.")

	if failures > 0:
		quit(1)
	else:
		print("RMXP event runner smoke test passed.")
		quit(0)


func _fixture_data() -> Dictionary:
	return {
		"maps": {
			"7": [
				{
					"event_id": 1,
					"event_name": "fixture",
					"position": [2, 3],
					"pages": [
						{
							"page": 1,
							"trigger": 0,
							"conditions": {
								"switch1_valid": true,
								"switch1_id": 5,
								"switch2_valid": false,
								"switch2_id": 0,
								"variable_valid": true,
								"variable_id": 7,
								"variable_value": 2,
								"self_switch_valid": true,
								"self_switch_ch": "B",
							},
							"commands": [
								{"source_index": 0, "indent": 0, "code": 117, "params": [1]},
								{"source_index": 1, "indent": 0, "code": 121, "params": [1, 1, 0]},
								{"source_index": 2, "indent": 0, "code": 111, "params": [0, 1, 0]},
								{"source_index": 3, "indent": 1, "code": 122, "params": [9, 9, 0, 0, 1]},
								{"source_index": 4, "indent": 0, "code": 412, "params": []},
								{"source_index": 5, "indent": 0, "code": 111, "params": [1, 10, 0, 0, 2]},
								{"source_index": 6, "indent": 1, "code": 122, "params": [10, 10, 0, 0, 1]},
								{"source_index": 7, "indent": 0, "code": 411, "params": []},
								{"source_index": 8, "indent": 1, "code": 122, "params": [10, 10, 0, 0, 2]},
								{"source_index": 9, "indent": 0, "code": 412, "params": []},
								{"source_index": 10, "indent": 0, "code": 122, "params": [3, 3, 0, 0, 9]},
								{"source_index": 11, "indent": 0, "code": 201, "params": [0, 9, 4, 5, 0, 0]},
								{"source_index": 12, "indent": 0, "code": 0, "params": []},
							],
						},
						{
							"page": 2,
							"trigger": 0,
							"conditions": {
								"switch1_valid": true,
								"switch1_id": 6,
							},
							"commands": [
								{"source_index": 0, "indent": 0, "code": 777, "params": []},
								{"source_index": 1, "indent": 0, "code": 0, "params": []},
							],
						},
					],
				},
				{
					"event_id": 2,
					"event_name": "variable transfer fixture",
					"position": [3, 4],
					"pages": [
						{
							"page": 1,
							"trigger": 0,
							"conditions": {},
							"commands": [
								{"source_index": 0, "indent": 0, "code": 201, "params": [1, 168, 169, 170, 0, 1]},
								{"source_index": 1, "indent": 0, "code": 0, "params": []},
							],
						},
					],
				},
			],
		},
		"common_events": {
			"1": {
				"common_event_id": 1,
				"commands": [
					{"source_index": 0, "indent": 0, "code": 117, "params": [2]},
					{"source_index": 1, "indent": 0, "code": 121, "params": [2, 2, 0]},
					{"source_index": 2, "indent": 0, "code": 101, "params": ["face", 0, 0, 2]},
					{"source_index": 3, "indent": 0, "code": 401, "params": ["first line"]},
					{"source_index": 4, "indent": 0, "code": 401, "params": ["second line"]},
					{"source_index": 5, "indent": 0, "code": 355, "params": ["unsafe Ruby"]},
					{"source_index": 6, "indent": 0, "code": 102, "params": [["left", "right"], -1]},
					{"source_index": 7, "indent": 0, "code": 402, "params": [0, "left"]},
					{"source_index": 8, "indent": 1, "code": 122, "params": [4, 4, 0, 0, 10]},
					{"source_index": 9, "indent": 0, "code": 402, "params": [1, "right"]},
					{"source_index": 10, "indent": 1, "code": 126, "params": [14, 0, 0, 2]},
					{"source_index": 11, "indent": 0, "code": 404, "params": []},
					{"source_index": 12, "indent": 0, "code": 509, "params": ["unknown"]},
					{"source_index": 13, "indent": 0, "code": 111, "params": [12, "unknown Ruby condition"]},
					{"source_index": 14, "indent": 1, "code": 122, "params": [6, 6, 0, 0, 1]},
					{"source_index": 15, "indent": 0, "code": 411, "params": []},
					{"source_index": 16, "indent": 1, "code": 122, "params": [6, 6, 0, 0, 2]},
					{"source_index": 17, "indent": 0, "code": 412, "params": []},
					{"source_index": 18, "indent": 0, "code": 122, "params": [8, 8, 0, 0, 8]},
					{"source_index": 19, "indent": 0, "code": 0, "params": []},
				],
			},
			"2": {
				"common_event_id": 2,
				"commands": [
					{"source_index": 0, "indent": 0, "code": 121, "params": [3, 3, 0]},
					{"source_index": 1, "indent": 0, "code": 123, "params": ["A", 0]},
					{"source_index": 2, "indent": 0, "code": 122, "params": [2, 2, 0, 0, 5]},
					{"source_index": 3, "indent": 0, "code": 0, "params": []},
				],
			},
		},
	}


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error(message)
