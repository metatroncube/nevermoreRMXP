extends RefCounted
class_name EffectRegistry

var _handlers: Dictionary = {}


func register(effect_type: String, handler: Callable) -> void:
	_handlers[effect_type] = handler


func resolve(effect: Dictionary, context: Dictionary) -> void:
	var effect_type := str(effect.get("type", ""))
	var handler: Callable = _handlers.get(effect_type, Callable())
	if handler.is_valid():
		handler.call(effect, context)
	else:
		context["log"].append("尚未实现效果：%s" % effect_type)
