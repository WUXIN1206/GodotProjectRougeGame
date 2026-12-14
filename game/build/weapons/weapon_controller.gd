extends Node2D

signal phase_changed(attack_id: int, phase: int)
signal hit_confirmed(attack_id: int, source: Node2D, target: Node2D, direction: Vector2)

enum State { READY, WINDUP, ACTIVE, RECOVERY, COOLDOWN }

const AttackConfig = preload("res://game/combat/attacks/attack_definition.gd")
const HitDetector = preload("res://game/combat/hitboxes/melee_hit_detector.gd")
const ATTACK_ACTION: StringName = &"attack_primary"
const TIME_EPSILON: float = 0.000001

@export var attack_definition: AttackConfig
@export var attack_origin: Node2D

var state: State = State.READY
var state_remaining: float = 0.0
var attack_id: int = 0
var attacks_started: int = 0
var attack_direction: Vector2 = Vector2.RIGHT
var attack_held: bool = false
var attack_buffered: bool = false
var hit_count: int:
	get:
		return _hit_targets.size()

var _start_requested: bool = false
var _attack_input_enabled: bool = true
var _new_hold: bool = false
var _dashing: bool = false
var _cancelled_this_step: bool = false
var _resuming_this_step: bool = false
var _sector_points: PackedVector2Array
var _sector_shape: ConvexPolygonShape2D
var _hit_targets: Dictionary[int, bool] = {}

@onready var _source: Node2D = get_parent() as Node2D


func _ready() -> void:
	if attack_definition == null or not attack_definition.is_valid() or attack_origin == null or _source == null:
		push_error("WeaponController requires a valid attack definition, a source and an origin.")
		return
	_sector_points = HitDetector.build_sector(attack_definition.attack_range, attack_definition.attack_angle)
	_sector_shape = ConvexPolygonShape2D.new()
	_sector_shape.points = _sector_points


func _input(event: InputEvent) -> void:
	# Observe releases before control nodes can consume them.
	if event.is_action_released(ATTACK_ACTION):
		attack_held = false


func _unhandled_input(event: InputEvent) -> void:
	if _dashing or not _attack_input_enabled or _sector_shape == null or not event.is_action_pressed(ATTACK_ACTION):
		return
	if not attack_held:
		_new_hold = true
	attack_held = true
	match state:
		State.READY:
			_start_requested = true
		State.RECOVERY:
			attack_buffered = attack_definition.input_buffer_capacity > 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_PAUSED:
		_clear_attack_input()


func _exit_tree() -> void:
	_clear_attack_input()


func set_attack_input_enabled(enabled: bool) -> void:
	_attack_input_enabled = enabled
	if not enabled:
		_clear_attack_input()


func cancel_attack() -> void:
	set_attack_input_enabled(false)
	_dashing = false
	_cancelled_this_step = false
	_resuming_this_step = false
	_hit_targets.clear()
	if state != State.READY:
		_enter_state(State.READY, 0.0)
	queue_redraw()


func can_start_dash() -> bool:
	if _dashing:
		return false
	match state:
		State.WINDUP:
			return attack_definition.can_dash_cancel_windup
		State.ACTIVE:
			return attack_definition.can_dash_cancel_active
		State.RECOVERY:
			return attack_definition.can_dash_cancel_recovery
	return true


func begin_dash() -> String:
	if not can_start_dash():
		return ""
	_dashing = true
	# A press from this same input batch loses to the dash, in either event order.
	if _new_hold:
		attack_held = false
	_start_requested = false
	attack_buffered = false
	if state == State.READY or state == State.COOLDOWN:
		return ""
	var cancelled_phase := get_state_name()
	_cancelled_this_step = true
	_hit_targets.clear()
	var cooldown := attack_definition.cooldown_duration
	_enter_state(State.COOLDOWN if cooldown > 0.0 else State.READY, cooldown)
	queue_redraw()
	return cancelled_phase


func end_dash() -> void:
	_resuming_this_step = _dashing
	_dashing = false


func get_movement_multiplier() -> float:
	if state == State.WINDUP or state == State.ACTIVE or state == State.RECOVERY:
		return attack_definition.movement_multiplier
	return 1.0


func get_state_name() -> String:
	return str(State.keys()[state])


func advance(delta: float, aim_direction: Vector2) -> void:
	_new_hold = false
	if _sector_shape == null:
		return
	# Count pre-existing cooldowns, never age a fresh cancellation or backdate a resumed windup.
	var elapsed := 0.0 if _cancelled_this_step else delta
	if _resuming_this_step and state == State.COOLDOWN:
		elapsed = minf(elapsed, state_remaining)
	_cancelled_this_step = false
	_resuming_this_step = false
	if state == State.READY:
		if not _consume_attack_request():
			return
		_start_attack(aim_direction)
		elapsed = 0.0
	if state == State.WINDUP and attack_definition.aim_lock_policy == AttackConfig.AimLockPolicy.ON_ACTIVE:
		attack_direction = aim_direction
	while state != State.READY and state_remaining <= elapsed + TIME_EPSILON:
		elapsed = maxf(0.0, elapsed - state_remaining)
		_advance_phase(aim_direction)
	if state != State.READY:
		state_remaining -= elapsed
	queue_redraw()


func check_active_hits() -> void:
	if state != State.ACTIVE:
		return
	var targets := HitDetector.query_targets(get_world_2d().direct_space_state, _sector_shape, _attack_transform())
	for target in targets:
		if state != State.ACTIVE:
			break
		if not is_instance_valid(target) or target == _source or target.is_queued_for_deletion():
			continue
		var target_id := target.get_instance_id()
		if _hit_targets.has(target_id):
			continue
		_hit_targets[target_id] = true
		hit_confirmed.emit(attack_id, _source, target, attack_direction)


func _advance_phase(aim_direction: Vector2) -> void:
	match state:
		State.WINDUP:
			if attack_definition.aim_lock_policy == AttackConfig.AimLockPolicy.ON_ACTIVE:
				attack_direction = aim_direction
			_enter_state(State.ACTIVE, attack_definition.active_duration)
			# Sample the entry before movement, including attacks shorter than one physics tick.
			check_active_hits()
		State.ACTIVE:
			_enter_state(State.RECOVERY, attack_definition.recovery_duration)
		State.RECOVERY:
			if attack_definition.cooldown_duration > 0.0:
				_enter_state(State.COOLDOWN, attack_definition.cooldown_duration)
			else:
				_finish_cycle(aim_direction)
		State.COOLDOWN:
			_finish_cycle(aim_direction)


func _start_attack(aim_direction: Vector2) -> void:
	attack_id += 1
	attacks_started += 1
	attack_direction = aim_direction
	_hit_targets.clear()
	_enter_state(State.WINDUP, attack_definition.windup_duration)


func _finish_cycle(aim_direction: Vector2) -> void:
	if _consume_attack_request():
		_start_attack(aim_direction)
	else:
		_enter_state(State.READY, 0.0)


func _enter_state(next_state: State, duration: float) -> void:
	state = next_state
	state_remaining = duration
	phase_changed.emit(attack_id, state)


func _consume_attack_request() -> bool:
	if _dashing:
		return false
	var should_repeat := attack_held and attack_definition.input_mode == AttackConfig.InputMode.CLICK_AND_HOLD
	var requested := _attack_input_enabled and (_start_requested or attack_buffered or should_repeat)
	_start_requested = false
	attack_buffered = false
	return requested


func _clear_attack_input() -> void:
	_start_requested = false
	_new_hold = false
	attack_held = false
	attack_buffered = false


func _attack_transform() -> Transform2D:
	return Transform2D(attack_direction.angle(), attack_origin.global_position)


func _draw() -> void:
	if state != State.WINDUP and state != State.ACTIVE:
		return
	draw_set_transform_matrix(global_transform.affine_inverse() * _attack_transform())
	var fill := Color(1.0, 0.57, 0.25, 0.24) if state == State.WINDUP else Color(1.0, 0.72, 0.38, 0.72)
	draw_colored_polygon(_sector_points, fill)
	var outline := _sector_points.duplicate()
	outline.append(_sector_points[0])
	draw_polyline(outline, Color(1.0, 0.79, 0.49, 0.95), 2.0, true)
