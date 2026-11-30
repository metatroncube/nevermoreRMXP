extends SceneTree

const BattleUnitScript = preload("res://scripts/battle/battle_unit.gd")
const EffectRegistryScript = preload("res://scripts/battle/effect_registry.gd")
const BattleEventBusScript = preload("res://scripts/battle/battle_event_bus.gd")
const BattleResolverScript = preload("res://scripts/battle/battle_resolver.gd")
const StatusEffectProcessorScript = preload("res://scripts/battle/status_effect_processor.gd")
const MultiTargetEffectProcessorScript = preload("res://scripts/battle/multi_target_effect_processor.gd")
const PassiveEffectProcessorScript = preload("res://scripts/battle/passive_effect_processor.gd")
const PostBattleEffectProcessorScript = preload("res://scripts/battle/post_battle_effect_processor.gd")

var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var file := FileAccess.open("res://data/battle_effect_examples.json", FileAccess.READ)
	if file == null:
		push_error("Missing battle effect example data.")
		quit(1)
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary:
		push_error("Battle effect example data is not a JSON object.")
		quit(1)
		return

	var bus: BattleEventBus = BattleEventBusScript.new()
	var registry: EffectRegistry = EffectRegistryScript.new()
	registry.register("damage", Callable(self, "_apply_damage"))
	var status_processor: StatusEffectProcessor = StatusEffectProcessorScript.new()
	status_processor.register(registry, bus)
	var multi_target_processor: MultiTargetEffectProcessor = MultiTargetEffectProcessorScript.new()
	multi_target_processor.register(registry)

	var player: BattleUnit = _make_unit("player", 10, 5, 0)
	player.hp = 5
	var first_target: BattleUnit = _make_unit("first target", 10, 0, 0)
	var second_target: BattleUnit = _make_unit("second target", 10, 0, 0)
	var targets: Array[BattleUnit] = [first_target, second_target]
	var passives: Array[Dictionary] = []
	for passive: Dictionary in data.get("passives", []):
		passives.append(passive)
	var passive_processor: PassiveEffectProcessor = PassiveEffectProcessorScript.new()
	passive_processor.configure(bus, player, passives)
	var post_battle_processor: PostBattleEffectProcessor = PostBattleEffectProcessorScript.new()
	var post_battle: Dictionary = data.get("post_battle", {})
	post_battle_processor.configure(bus, player, post_battle)
	var resolver: BattleResolver = BattleResolverScript.new(registry, bus)

	var effects: Array = data.get("effects", [])
	resolver.resolve_effects([effects[0]], player, first_target)
	_expect(first_target.has_status_effect("burning"), "Status effect was not applied.")
	_expect(
		int(first_target.status_effects[0]["remaining_turns"]) == 2,
		"Status duration did not begin at two turns."
	)

	resolver.resolve_action([effects[1]], player, targets)
	_expect(first_target.hp == 5 and second_target.hp == 5, "All-target damage missed a target.")
	_expect(player.hp == 7, "ActionResolved passive did not trigger for both actions.")

	resolver.end_turn([first_target, second_target])
	_expect(
		int(first_target.status_effects[0]["remaining_turns"]) == 1,
		"Status did not lose one turn at TurnEnded."
	)
	_expect(first_target.hp == 4, "Status did not apply configured turn-end damage.")
	resolver.end_turn([first_target, second_target])
	_expect(not first_target.has_status_effect("burning"), "Expired status remained active.")
	_expect(first_target.hp == 3, "Status damage did not persist for its second turn.")

	player.hp = 4
	bus.dispatch_event("BattleEnded", {"winner": "enemy", "log": []})
	_expect(player.hp == 4, "Victory-only callback ran for an enemy victory.")
	bus.dispatch_event("BattleEnded", {"winner": "player", "log": []})
	_expect(player.hp == 9, "Configured post-battle callback did not heal the winner.")

	if failures > 0:
		quit(1)
	else:
		print("Battle effect examples passed.")
		quit(0)


func _make_unit(unit_name: String, hp: int, attack: int, defense: int) -> BattleUnit:
	var unit: BattleUnit = BattleUnitScript.new()
	unit.configure({
		"name": unit_name,
		"hp": hp,
		"attack": attack,
		"defense": defense,
	})
	return unit


func _apply_damage(effect: Dictionary, context: Dictionary) -> void:
	var source: BattleUnit = context["source"]
	var target: BattleUnit = context["target"]
	var amount := maxi(1, int(effect.get("power", 0)) + source.attack - target.defense)
	var dealt := target.apply_damage(amount)
	context["log"].append("%s took %d damage." % [target.display_name, dealt])


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error(message)
