extends Node

# Each action supplies its own clock, so there is no second timer to drift from it.
var _sources: Dictionary[StringName, Dictionary] = {}


func set_source(source: StringName, damage_types: Array[int], remaining: float) -> void:
	if source.is_empty() or damage_types.is_empty() or not is_finite(remaining) or remaining <= 0.0:
		remove_source(source)
		return
	_sources[source] = {"types": damage_types.duplicate(), "remaining": remaining}


func remove_source(source: StringName) -> void:
	_sources.erase(source)


func remaining_for(source: StringName) -> float:
	return _sources[source]["remaining"] if _sources.has(source) else 0.0


func is_immune(damage_type: int) -> bool:
	for source: StringName in _sources:
		if damage_type in _sources[source]["types"]:
			return true
	return false


func clear() -> void:
	_sources.clear()


func _exit_tree() -> void:
	clear()
