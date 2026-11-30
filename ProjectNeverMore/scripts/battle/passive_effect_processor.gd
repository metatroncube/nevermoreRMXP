extends RefCounted
class_name PassiveEffectProcessor

var _owner: BattleUnit


func configure(
	event_bus: BattleEventBus,
	owner: BattleUnit,
	passive_definitions: Array[Dictionary]
) -> void:
	_owner = owner
	for definition: Dictionary in passive_definitions:
		var event_name := str(definition.get("event", ""))
		if event_name != "ActionResolved":
			push_error("Unsupported passive event: %s" % event_name)
			continue
		event_bus.subscribe(
			event_name,
			Callable(self, "_on_action_resolved").bind(definition)
		)


func _on_action_resolved(context: Dictionary, definition: Dictionary) -> void:
	if context.get("source") != _owner:
		return
	var effect_type := str(definition.get("effect_type", ""))
	if effect_type != "heal_after_action":
		context["log"].append("尚未实现被动效果：%s" % effect_type)
		return
	var amount := int(definition.get("amount", 0))
	var restored := _owner.apply_healing(amount)
	context["log"].append(
		"%s 的被动效果恢复 %d 点生命" % [_owner.display_name, restored]
	)
