extends Node

signal dash_started
signal dash_ended(cancelled: bool)

const Definition = preload("res://game/actors/player/abilities/dash_definition.gd")
const Immunity = preload("res://game/actors/components/damage_immunity_component.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const SOURCE: StringName = &"dash"
const TYPES: Array[int] = [
	Context.DamageType.MELEE, Context.DamageType.CONTACT, Context.DamageType.AREA_TICK,
]
const EPSILON: float = 1.0e-9

@export var definition: Definition

var is_dashing: bool = false
var dash_instance_id: int = 0
var dash_direction: Vector2 = Vector2.ZERO
var dash_elapsed: float = 0.0
var dash_remaining: float:
	get:
		return maxf(0.0, definition.duration - dash_elapsed) if is_dashing else 0.0
var dash_speed: float:
	get:
		return definition.distance / definition.duration if _valid else 0.0
var immunity_remaining: float:
	get:
		return _immunity.remaining_for(SOURCE)
var movement_blocked: bool = false
var current_charges: int = 0
var recharge_remaining: float = 0.0
var distance_moved: float = 0.0
var last_distance: float = 0.0
var last_rejection: String = ""
var _valid: bool = false
var _origin: Vector2
@onready var _immunity: Immunity = $"../DamageImmunityComponent"


func _ready() -> void:
	_valid = definition != null and definition.is_valid()
	if not _valid:
		push_error("Invalid DashDefinition. Check distance, timing, charges and collision policy.")
		return
	current_charges = definition.max_charges


func try_start(direction: Vector2, origin: Vector2, attack_allows_dash: bool) -> void:
	if not _valid:
		last_rejection = "config"
	elif is_dashing:
		last_rejection = "in dash"
	elif current_charges <= 0:
		last_rejection = "charging"
	elif not attack_allows_dash:
		last_rejection = "attack"
	elif not direction.is_finite() or direction.is_zero_approx():
		last_rejection = "direction"
	else:
		dash_instance_id += 1
		is_dashing = true
		current_charges -= 1
		dash_elapsed = 0.0
		dash_direction = direction.normalized()
		movement_blocked = false
		_origin = origin
		distance_moved = 0.0
		_sync_immunity()
		dash_started.emit()


# Player advances the previous time slice before any combat source samples this tick.
func advance(delta: float) -> void:
	_advance_recharge(delta)
	if not is_dashing:
		return
	dash_elapsed += delta
	if dash_elapsed + EPSILON < definition.duration:
		_sync_immunity()
		return
	var excess := maxf(0.0, dash_elapsed - definition.duration)
	dash_elapsed = definition.duration
	_start_recharge(excess)
	_finish(false)


func motion_for_step(delta: float) -> Vector2:
	if movement_blocked or not is_dashing:
		return Vector2.ZERO
	return dash_direction * dash_speed * minf(delta, dash_remaining)


func record_motion(at: Vector2, collided: bool) -> void:
	distance_moved = _origin.distance_to(at)
	movement_blocked = movement_blocked or collided


func cancel(stop_recharge: bool) -> void:
	if stop_recharge:
		recharge_remaining = 0.0
	elif is_dashing:
		_start_recharge(0.0)
	if is_dashing:
		_finish(true)


func _finish(cancelled: bool) -> void:
	is_dashing = false
	_immunity.remove_source(SOURCE)
	last_distance = distance_moved
	if cancelled:
		dash_direction = Vector2.ZERO
	dash_ended.emit(cancelled)


func _sync_immunity() -> void:
	var start := definition.invulnerability_start
	var remaining := start + definition.invulnerability_duration - dash_elapsed
	if dash_elapsed + EPSILON >= start and remaining > EPSILON:
		_immunity.set_source(SOURCE, TYPES, remaining)
	else:
		_immunity.remove_source(SOURCE)


func _start_recharge(excess: float) -> void:
	if recharge_remaining > 0.0 or current_charges >= definition.max_charges:
		return
	if definition.recharge_duration == 0.0:
		current_charges = definition.max_charges
		return
	recharge_remaining = definition.recharge_duration
	_advance_recharge(excess)


func _advance_recharge(delta: float) -> void:
	if recharge_remaining <= 0.0:
		return
	recharge_remaining -= delta
	# Carry the remainder through successive charges without resetting a running timer.
	while recharge_remaining <= EPSILON:
		current_charges += 1
		if current_charges >= definition.max_charges:
			recharge_remaining = 0.0
			return
		recharge_remaining += definition.recharge_duration
