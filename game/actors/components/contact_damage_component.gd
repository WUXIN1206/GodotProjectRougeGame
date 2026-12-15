extends Area2D

const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")

const DamageContext = preload("res://game/combat/damage/damage_context.gd")
const DamageResolver = preload("res://game/combat/damage/damage_resolver.gd")
const HealthComponent = preload("res://game/actors/components/health_component.gd")
const Hurtbox = preload("res://game/actors/components/hurtbox_component.gd")
const TIME_EPSILON: float = 0.000001

var combat_time: Clock
var _enabled: bool = false
var _source: Node2D
var _target: Node2D
var _source_health: HealthComponent
var _target_health: HealthComponent
var _resolver: DamageResolver
var _damage: float
var _interval: float
var _radius: float
var _flash_duration: float
var _remaining: float = 0.0
var _attack_id: int = 0

@onready var _collision_shape: CollisionShape2D = get_node_or_null(^"CollisionShape2D") as CollisionShape2D


func _ready() -> void:
	collision_layer = 0
	collision_mask = Hurtbox.PLAYER_LAYER_MASK
	monitorable = false
	monitoring = false
	set_physics_process(false)
	if _enabled:
		_start_detection()


func configure(target: Node2D, resolver: DamageResolver, damage: float, interval: float,
		radius: float, flash_duration: float) -> void:
	stop_damage()
	if not _valid_config(damage, interval, radius, flash_duration):
		return
	_source = get_parent() as Node2D
	if not is_instance_valid(_source) or not is_instance_valid(target) or not is_instance_valid(resolver):
		stop_damage()
		return
	_source_health = _source.get_node_or_null(^"HealthComponent") as HealthComponent
	_target_health = target.get_node_or_null(^"HealthComponent") as HealthComponent
	if _source_health == null or _target_health == null:
		stop_damage()
		return
	_target = target
	_resolver = resolver
	_damage = damage
	_interval = interval
	_radius = radius
	_flash_duration = flash_duration
	_enabled = true
	if is_node_ready():
		_start_detection()


func stop_damage() -> void:
	_enabled = false
	_remaining = 0.0
	_source = null
	_target = null
	_source_health = null
	_target_health = null
	_resolver = null
	set_physics_process(false)
	if is_inside_tree():
		set_deferred(&"monitoring", false)


func _exit_tree() -> void:
	stop_damage()


func _start_detection() -> void:
	if _collision_shape == null:
		_collision_shape = CollisionShape2D.new()
		_collision_shape.name = &"CollisionShape2D"
		add_child(_collision_shape)
	var circle := CircleShape2D.new()
	circle.radius = _radius
	_collision_shape.shape = circle
	set_deferred(&"monitoring", true)
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	if combat_time != null and combat_time.is_hit_stopped:
		return
	if not _can_damage():
		stop_damage()
		return
	if not monitoring:
		return
	_remaining = maxf(0.0, _remaining - delta)
	if _remaining > TIME_EPSILON:
		return
	for area in get_overlapping_areas():
		if not (area is Hurtbox) or area.kind != Hurtbox.Kind.PLAYER:
			continue
		if area.get_target() != _target or not area.can_receive_hit():
			continue
		# Arm before resolving. Multiple hurtboxes still produce one tick per enemy.
		_remaining = _interval
		_attack_id += 1
		var context := DamageContext.new()
		context.source = _source
		context.source_id = _source.get_instance_id()
		context.target = _target
		context.attack_id = _attack_id
		context.base_damage = _damage
		context.damage_type = DamageContext.DamageType.CONTACT
		context.attack_direction = _source.global_position.direction_to(_target.global_position)
		context.hit_flash_duration = _flash_duration
		_resolver.resolve(context)
		return


func _can_damage() -> bool:
	return _enabled and _live_node(_source) and _live_node(_target) and _live_node(_resolver) \
		and _live_node(_source_health) and not _source_health.is_dead \
		and _live_node(_target_health) and not _target_health.is_dead


func _live_node(node: Variant) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


func _valid_config(damage: float, interval: float, radius: float, flash_duration: float) -> bool:
	return is_finite(damage) and damage >= 0.0 and is_finite(interval) and interval > 0.0 \
		and is_finite(radius) and radius > 0.0 and is_finite(flash_duration) and flash_duration >= 0.0
