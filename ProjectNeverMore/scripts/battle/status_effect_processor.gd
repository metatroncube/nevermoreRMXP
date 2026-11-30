extends RefCounted
class_name StatusEffectProcessor


func register(effect_registry: EffectRegistry, event_bus: BattleEventBus) -> void:
	effect_registry.register("status", Callable(self, "_apply_status"))
	event_bus.subscribe("TurnEnded", Callable(self, "_advance_statuses"))


func _apply_status(effect: Dictionary, context: Dictionary) -> void:
	var target: BattleUnit = context["target"]
	var status_id := str(effect.get("status_id", ""))
	var duration := int(effect.get("duration_turns", 0))
	var potency := int(effect.get("potency", 0))
	var turn_end_damage := int(effect.get("turn_end_damage", 0))
	if not target.add_status_effect(status_id, duration, potency, turn_end_damage):
		context["log"].append("无效状态效果已跳过：%s" % status_id)
		return
	context["log"].append(
		"%s 获得状态 %s（%d 回合）" % [target.display_name, status_id, duration]
	)


func _advance_statuses(context: Dictionary) -> void:
	var units: Array = context.get("units", [])
	for value: Variant in units:
		if not value is BattleUnit:
			context["log"].append("回合结束事件包含非 BattleUnit 目标，已跳过。")
			continue
		var unit: BattleUnit = value
		for status: Dictionary in unit.status_effects:
			var tick_damage := int(status.get("turn_end_damage", 0))
			if tick_damage <= 0:
				continue
			var dealt := unit.apply_damage(tick_damage)
			context["log"].append(
				"%s 受到状态 %s 的持续伤害 %d" % [
					unit.display_name,
					str(status.get("id", "")),
					dealt,
				]
			)
		for status: Dictionary in unit.advance_status_effects():
			context["log"].append(
				"%s 的状态 %s 结束。" % [unit.display_name, str(status.get("id", ""))]
			)
