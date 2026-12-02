extends RefCounted
class_name RMXPCommandRegistry

var _handlers: Dictionary = {}


func register(command_code: int, handler: Callable, replace: bool = true) -> bool:
	if not handler.is_valid():
		return false
	if _handlers.has(command_code) and not replace:
		return false
	_handlers[command_code] = handler
	return true


func unregister(command_code: int) -> void:
	_handlers.erase(command_code)


func has_handler(command_code: int) -> bool:
	return _handlers.has(command_code)


func dispatch(command: Dictionary, context: Dictionary = {}) -> Dictionary:
	var command_code := int(command.get("code", -1))
	if not _handlers.has(command_code):
		return {"handled": false}
	var handler: Callable = _handlers[command_code]
	return {"handled": true, "result": handler.call(command, context)}
