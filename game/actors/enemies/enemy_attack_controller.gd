extends Node2D

signal phase_changed(phase: int)

enum Phase { READY, WINDUP, ACTIVE, RECOVERY, COOLDOWN }

const AttackConfig = preload("res://game/combat/attacks/attack_definition.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const HitDetector = preload("res://game/combat/hitboxes/melee_hit_detector.gd")
const Hurtbox = preload("res://game/actors/components/hurtbox_component.gd")
const TIME_EPSILON: float = 0.000001

var phase: Phase = Phase.READY
var phase_remaining: float = 0.0
var windup_progress: float:
	get:
		if phase != Phase.WINDUP or _config.windup_duration <= 0.0:
			return 0.0
		return clampf(1.0 - phase_remaining / _config.windup_duration, 0.0, 1.0)
var attack_direction: Vector2 = Vector2.RIGHT
var attack_id: int = 0
var _config: AttackConfig
var _points: PackedVector2Array
var _outline: PackedVector2Array
var _shape: ConvexPolygonShape2D
var _hit_player: bool = false

@onready var _source: Node2D = get_parent() as Node2D


func configure(config: AttackConfig) -> void:
	z_index = 3
	_config = config
	_points = HitDetector.build_sector(config.attack_range, config.attack_angle)
	_outline = _points.duplicate()
	_outline.append(_points[0])
	_shape = ConvexPolygonShape2D.new()
	_shape.points = _points


func is_attacking() -> bool:
	return phase == Phase.WINDUP or phase == Phase.ACTIVE or phase == Phase.RECOVERY


func start_attack(direction: Vector2, target: Node2D, resolver: Resolver) -> void:
	if phase != Phase.READY or _config == null:
		return
	attack_id += 1
	if not direction.is_zero_approx():
		attack_direction = direction.normalized()
	_hit_player = false
	_enter_phase(Phase.WINDUP, _config.windup_duration)
	advance(0.0, target, resolver)


func advance(delta: float, target: Node2D, resolver: Resolver) -> void:
	var elapsed := delta
	var sampled_active_entry := false
	while phase != Phase.READY and phase_remaining <= elapsed + TIME_EPSILON:
		elapsed = maxf(0.0, elapsed - phase_remaining)
		match phase:
			Phase.WINDUP:
				_enter_phase(Phase.ACTIVE, _config.active_duration)
				# Even an active interval shorter than a physics step gets its entry sample.
				_check_active_hit(target, resolver)
				sampled_active_entry = true
			Phase.ACTIVE:
				_enter_phase(Phase.RECOVERY, _config.recovery_duration)
			Phase.RECOVERY:
				_enter_phase(Phase.COOLDOWN, _config.cooldown_duration)
			Phase.COOLDOWN:
				_enter_phase(Phase.READY, 0.0)
	if phase != Phase.READY:
		phase_remaining -= elapsed
	if phase == Phase.WINDUP:
		queue_redraw()
	if not sampled_active_entry:
		_check_active_hit(target, resolver)


func cancel() -> void:
	_hit_player = false
	_enter_phase(Phase.READY, 0.0)


func _check_active_hit(target: Node2D, resolver: Resolver) -> void:
	if phase != Phase.ACTIVE or _hit_player or not is_instance_valid(target) or not is_instance_valid(resolver):
		return
	var hits := HitDetector.query_targets(
		get_world_2d().direct_space_state, _shape, _attack_transform(), Hurtbox.Kind.PLAYER,
	)
	if not hits.has(target):
		return
	_hit_player = true
	var context := Context.new()
	context.source = _source
	context.source_id = _source.get_instance_id()
	context.target = target
	context.attack_id = attack_id
	context.attack_direction = attack_direction
	context.base_damage = _config.base_damage
	context.damage_type = _config.damage_type
	context.hit_flash_duration = _config.hit_flash_duration
	resolver.resolve(context)


func _enter_phase(next_phase: Phase, duration: float) -> void:
	var changed := phase != next_phase
	phase = next_phase
	phase_remaining = duration
	queue_redraw()
	if changed:
		phase_changed.emit(phase)


func _attack_transform() -> Transform2D:
	return Transform2D(attack_direction.angle(), global_position)


func _draw() -> void:
	if phase != Phase.WINDUP and phase != Phase.ACTIVE:
		return
	draw_set_transform_matrix(global_transform.affine_inverse() * _attack_transform())
	var danger := Color("dc694b")
	var charging := phase == Phase.WINDUP
	draw_colored_polygon(_points, Color(danger, 0.13 if charging else 0.36))
	if charging and windup_progress > 0.001:
		var filled := _points.duplicate()
		for i in filled.size():
			filled[i] *= windup_progress
		draw_colored_polygon(filled, Color(danger, 0.33))
		draw_polyline(filled.slice(1), Color("ffab77"), 1.5, true)
	draw_polyline(_outline, Color("ff805c") if charging else Color("ffdfaf"), 2.5, true)
