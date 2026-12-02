extends RefCounted
class_name PostBattleEffectProcessor

var _recipient: BattleUnit
var _effect_registry := EffectRegistry.new()


func configure(
	event_bus: BattleEventBus,
	recipient: BattleUnit,
	effect_definition: Dictionary
) -> void:
	_recipient = recipient
	_effect_registry.register("heal", Callable(self, "_heal"))
	var event_name := str(effect_definition.get("event", ""))
	if event_name.is_empty():
		push_error("Post-battle definition is missing an event name.")
		return
	event_bus.subscribe(
		event_name,
		Callable(self, "_on_post_battle_event").bind(effect_definition)
	)


func register_effect(effect_type: String, handler: Callable) -> void:
	_effect_registry.register(effect_type, handler)


func _on_post_battle_event(context: Dictionary, definition: Dictionary) -> void:
	if str(context.get("winner", "")) != str(definition.get("winner", "")):
		return
	var effect := definition.duplicate(true)
	effect["type"] = str(definition.get("effect_type", ""))
	context["recipient"] = _recipient
	_effect_registry.resolve(effect, context)


func _heal(effect: Dictionary, context: Dictionary) -> void:
	var amount := int(effect.get("amount", 0))
	var restored := _recipient.apply_healing(amount)
	context["log"].append(
		"战后效果使 %s 恢复 %d 点生命" % [_recipient.display_name, restored]
	)
