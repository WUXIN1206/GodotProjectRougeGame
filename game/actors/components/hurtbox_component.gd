extends Area2D

const HealthComponent = preload("res://game/actors/components/health_component.gd")
const TARGET_LAYER_MASK: int = 1 << 1
const PLAYER_LAYER_MASK: int = 1 << 2

enum Kind { TARGET, PLAYER }

@export var kind: Kind = Kind.TARGET


func _ready() -> void:
	collision_layer = TARGET_LAYER_MASK if kind == Kind.TARGET else PLAYER_LAYER_MASK
	collision_mask = 0
	monitoring = false
	if kind == Kind.TARGET:
		add_to_group(&"attack_hurtbox")
	var health := get_health()
	if health != null:
		health.health_changed.connect(_on_health_changed)
	_set_collision_enabled(can_receive_hit())


func get_target() -> Node2D:
	return get_parent() as Node2D


func get_health() -> HealthComponent:
	var target := get_target()
	if target == null:
		return null
	return target.get_node_or_null(^"HealthComponent") as HealthComponent


func can_receive_hit() -> bool:
	var target := get_target()
	var health := get_health()
	return (
		is_inside_tree()
		and not is_queued_for_deletion()
		and target != null and not target.is_queued_for_deletion()
		and health != null and not health.is_queued_for_deletion() and not health.is_dead
	)


func _on_health_changed(_current: float, _maximum: float) -> void:
	_set_collision_enabled(can_receive_hit())


func _set_collision_enabled(enabled: bool) -> void:
	# Health rejects hits immediately while the physics changes wait for a safe flush.
	set_deferred(&"monitorable", enabled)
	for child in get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			child.set_deferred(&"disabled", not enabled)
