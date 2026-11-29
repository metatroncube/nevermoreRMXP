extends RefCounted
class_name BattleEventBus

var _listeners: Dictionary = {}


func subscribe(event_name: String, listener: Callable) -> void:
	var listeners: Array = _listeners.get(event_name, [])
	listeners.append(listener)
	_listeners[event_name] = listeners


func dispatch_event(event_name: String, context: Dictionary = {}) -> void:
	for listener: Callable in _listeners.get(event_name, []):
		if listener.is_valid():
			listener.call(context)
