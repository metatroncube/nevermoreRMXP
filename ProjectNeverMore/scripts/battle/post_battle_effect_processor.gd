extends RefCounted
class_name PostBattleEffectProcessor

var _recipient: BattleUnit


func configure(
	event_bus: BattleEventBus,
	recipient: BattleUnit,
	effect_definition: Dictionary
) -> void:
	_recipient = recipient
	var event_name := str(effect_definition.get("event", ""))
	if event_name != "BattleEnded":
		push_error("Unsupported post-battle event: %s" % event_name)
		return
	event_bus.subscribe(
		event_name,
		Callable(self, "_on_battle_ended").bind(effect_definition)
	)


func _on_battle_ended(context: Dictionary, definition: Dictionary) -> void:
	if str(context.get("winner", "")) != str(definition.get("winner", "")):
		return
	var effect_type := str(definition.get("effect_type", ""))
	if effect_type != "heal":
		context["log"].append("尚未实现战后效果：%s" % effect_type)
		return
	var amount := int(definition.get("amount", 0))
	var restored := _recipient.apply_healing(amount)
	context["log"].append(
		"战后效果使 %s 恢复 %d 点生命" % [_recipient.display_name, restored]
	)
