extends Node

const DamageResult = preload("res://game/combat/damage/damage_result.gd")

signal health_changed(current: float, maximum: float)
signal damage_received(result: DamageResult)
signal died(result: DamageResult)

@export var max_health: float = 100.0:
	set(value):
		if not is_finite(value) or value <= 0.0 or _changing_health or max_health == value:
			return
		max_health = value
		if not is_node_ready():
			_current_health = value
			return
		_current_health = minf(_current_health, max_health)
		_publish_health_change()

var current_health: float:
	get:
		return _current_health
var is_dead: bool:
	get:
		return _current_health == 0.0

var _current_health: float = max_health
var _changing_health: bool = false


func is_processing_change() -> bool:
	return _changing_health


func apply_damage(amount: float, result: DamageResult = null) -> float:
	if _changing_health or is_dead or not is_finite(amount) or amount <= 0.0:
		return 0.0

	var before := _current_health
	var after := maxf(0.0, before - amount)
	var applied := before - after
	if applied <= 0.0:
		return 0.0

	_changing_health = true
	_current_health = after
	var killed := is_dead
	var event_result := result if result != null else DamageResult.new()
	event_result.accepted = true
	event_result.resolved_damage = amount
	event_result.applied_damage = applied
	event_result.overkill_damage = maxf(0.0, amount - applied)
	event_result.health_before = before
	event_result.health_after = after
	event_result.killed = killed
	health_changed.emit(_current_health, max_health)
	damage_received.emit(event_result)
	if killed:
		died.emit(event_result)
	_changing_health = false
	return applied


func heal(amount: float) -> float:
	if _changing_health or is_dead or not is_finite(amount) or amount <= 0.0:
		return 0.0
	var before := _current_health
	_current_health = minf(max_health, before + amount)
	var restored := _current_health - before
	if restored > 0.0:
		_publish_health_change()
	return restored


func reset_health() -> void:
	if _changing_health or _current_health == max_health:
		return
	_current_health = max_health
	_publish_health_change()


func _publish_health_change() -> void:
	_changing_health = true
	health_changed.emit(_current_health, max_health)
	_changing_health = false
