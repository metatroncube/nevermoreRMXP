extends RefCounted
class_name PassiveEffectProcessor

var _owner: BattleUnit
var _effect_registry := EffectRegistry.new()


func configure(
	event_bus: BattleEventBus,
	owner: BattleUnit,
	passive_definitions: Array[Dictionary]
) -> void:
	_owner = owner
	_effect_registry.register("heal_after_action", Callable(self, "_heal_after_action"))
	for definition: Dictionary in passive_definitions:
		var event_name := str(definition.get("event", ""))
		if event_name.is_empty():
			push_error("Passive definition is missing an event name.")
			continue
		event_bus.subscribe(
			event_name,
			Callable(self, "_on_passive_event").bind(definition)
		)


func register_effect(effect_type: String, handler: Callable) -> void:
	_effect_registry.register(effect_type, handler)


func _on_passive_event(context: Dictionary, definition: Dictionary) -> void:
	var owner_role := str(definition.get("owner_role", "source"))
	if owner_role == "source" and context.get("source") != _owner:
		return
	if owner_role == "target" and context.get("target") != _owner:
		return
	if owner_role not in ["source", "target", "any"]:
		context["log"].append("未知被动归属角色：%s" % owner_role)
		return
	var effect := definition.duplicate(true)
	effect["type"] = str(definition.get("effect_type", ""))
	context["recipient"] = _owner
	_effect_registry.resolve(effect, context)


func _heal_after_action(effect: Dictionary, context: Dictionary) -> void:
	var amount := int(effect.get("amount", 0))
	var recipient: BattleUnit = context.get("recipient", _owner)
	var restored := recipient.apply_healing(amount)
	context["log"].append("%s 的被动效果恢复 %d 点生命" % [recipient.display_name, restored])
