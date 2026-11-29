extends RefCounted
class_name BattleResolver

var registry: EffectRegistry
var event_bus: BattleEventBus


func _init(effect_registry: EffectRegistry, bus: BattleEventBus) -> void:
	registry = effect_registry
	event_bus = bus


func resolve_effects(effects: Array, source: BattleUnit, target: BattleUnit, metadata: Dictionary = {}) -> Array[String]:
	var log: Array[String] = []
	var context := {
		"source": source,
		"target": target,
		"metadata": metadata,
		"log": log,
	}
	event_bus.dispatch_event("BeforeAction", context)
	for effect: Dictionary in effects:
		registry.resolve(effect, context)
	event_bus.dispatch_event("ActionResolved", context)
	return log
