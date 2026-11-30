extends RefCounted
class_name MultiTargetEffectProcessor

var _registry: EffectRegistry


func register(effect_registry: EffectRegistry) -> void:
	_registry = effect_registry
	effect_registry.register("for_each_target", Callable(self, "_apply_to_all_targets"))


func _apply_to_all_targets(effect: Dictionary, context: Dictionary) -> void:
	var nested_effect: Variant = effect.get("effect", {})
	if not nested_effect is Dictionary:
		context["log"].append("多目标效果缺少有效的内部效果。")
		return
	var effect_definition: Dictionary = nested_effect
	if effect_definition.is_empty():
		context["log"].append("多目标效果缺少有效的内部效果。")
		return
	var targets: Array = context.get("targets", [])
	for target: Variant in targets:
		if not target is BattleUnit:
			context["log"].append("多目标效果包含非 BattleUnit 目标，已跳过。")
			continue
		context["target"] = target
		_registry.resolve(effect_definition, context)
