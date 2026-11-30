extends RefCounted
class_name BattleResolver

var registry: EffectRegistry
var event_bus: BattleEventBus


func _init(effect_registry: EffectRegistry, bus: BattleEventBus) -> void:
	registry = effect_registry
	event_bus = bus


func resolve_effects(effects: Array, source: BattleUnit, target: BattleUnit, metadata: Dictionary = {}) -> Array[String]:
	var targets: Array[BattleUnit] = [target]
	return resolve_action(effects, source, targets, metadata)


func resolve_action(
	effects: Array,
	source: BattleUnit,
	targets: Array[BattleUnit],
	metadata: Dictionary = {}
) -> Array[String]:
	var log: Array[String] = []
	if targets.is_empty():
		log.append("无法解析没有目标的动作。")
		return log
	var context := {
		"source": source,
		"target": targets[0],
		"targets": targets,
		"metadata": metadata,
		"log": log,
	}
	event_bus.dispatch_event("BeforeAction", context)
	for effect: Dictionary in effects:
		var target_mode := str(effect.get("target_mode", "single"))
		if target_mode == "all":
			for target: BattleUnit in targets:
				context["target"] = target
				registry.resolve(effect, context)
		elif target_mode == "single":
			var target_index := int(effect.get("target_index", 0))
			if target_index < 0 or target_index >= targets.size():
				log.append("效果目标索引无效：%d" % target_index)
				continue
			context["target"] = targets[target_index]
			registry.resolve(effect, context)
		else:
			log.append("尚未实现目标范围：%s" % target_mode)
	event_bus.dispatch_event("ActionResolved", context)
	return log


func end_turn(units: Array[BattleUnit]) -> Array[String]:
	var log: Array[String] = []
	event_bus.dispatch_event("TurnEnded", {"units": units, "log": log})
	return log
