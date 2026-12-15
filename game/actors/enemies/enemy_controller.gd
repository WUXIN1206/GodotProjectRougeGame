extends CharacterBody2D

signal state_changed(state: int)

enum State { IDLE, CHASE, WINDUP, ACTIVE, RECOVERY, DEAD }

const Definition = preload("res://game/actors/enemies/enemy_definition.gd")
const EnemyAttack = preload("res://game/actors/enemies/enemy_attack_controller.gd")
const Health = preload("res://game/actors/components/health_component.gd")
const ContactDamage = preload("res://game/actors/components/contact_damage_component.gd")
const DamageResult = preload("res://game/combat/damage/damage_result.gd")
const DamageResolver = preload("res://game/combat/damage/damage_resolver.gd")
const ENEMY_GROUP: StringName = &"enemies"
const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")
const DEAD_COLOR := Color("a2a3a5")

@export var definition: Definition
@export var show_debug_ranges: bool = false:
	set(value):
		show_debug_ranges = value
		queue_redraw()

var combat_time: Clock:
	set(value):
		if combat_time != null and combat_time.freeze_changed.is_connected(_freeze_death):
			combat_time.freeze_changed.disconnect(_freeze_death)
		combat_time = value
		if combat_time != null:
			combat_time.freeze_changed.connect(_freeze_death)
		if is_node_ready():
			_bind_clock()
var state: State = State.IDLE
var aggro: bool = false
var target_distance: float = -1.0
var attack_id: int:
	get:
		return _attack.attack_id if _attack != null else 0
var attack_direction: Vector2:
	get:
		return _attack.attack_direction if _attack != null else Vector2.RIGHT
var phase_remaining: float:
	get:
		return _attack.phase_remaining if _attack != null and _attack.is_attacking() else 0.0
var cooldown_remaining: float:
	get:
		return _attack.phase_remaining if _attack != null and _attack.phase == EnemyAttack.Phase.COOLDOWN else 0.0

var _target: Node2D
var _target_health: Health
var _resolver: DamageResolver
var _configuration_valid: bool = false
var _combat_enabled: bool = false

@onready var health: Health = $HealthComponent
@onready var _body_shape: CollisionShape2D = $CollisionShape2D
@onready var _hurtbox_shape: CollisionShape2D = $Hurtbox/CollisionShape2D
@onready var _attack: EnemyAttack = $AttackController
@onready var _contact: ContactDamage = $ContactDamage
@onready var _body_visual: Polygon2D = $Visuals/BodyVisual
@onready var _body_color: Color = _body_visual.color
@onready var _flash: Timer = $HitFlash
@onready var _death_timer: Timer = $DeathTimer
@onready var _health_bar: ProgressBar = $DebugDisplay/HealthBar


func _ready() -> void:
	set_physics_process(false)
	_configuration_valid = definition != null and definition.is_valid()
	if not _configuration_valid:
		push_error("Melee enemy requires a valid EnemyDefinition and stationary on-windup attack.")
		queue_free()
		return

	var body_circle := CircleShape2D.new()
	body_circle.radius = definition.body_radius
	_body_shape.shape = body_circle
	_hurtbox_shape.shape = body_circle
	health.max_health = definition.max_health
	health.reset_health()
	health.health_changed.connect(_update_health_bar)
	health.damage_received.connect(_on_damage_received)
	health.died.connect(_on_died)
	_update_health_bar(health.current_health, health.max_health)
	_attack.configure(definition.attack_definition)
	_attack.phase_changed.connect(_on_attack_phase_changed)
	_flash.timeout.connect(_restore_body_color)
	_death_timer.timeout.connect(queue_free)
	_bind_clock()
	_start_combat()


func _bind_clock() -> void:
	_contact.combat_time = combat_time
	_freeze_death(combat_time != null and combat_time.is_hit_stopped)


func _freeze_death(frozen: bool) -> void:
	# Changing Timer.paused re-registers its callback one tick late on resume.
	_death_timer.process_mode = Node.PROCESS_MODE_DISABLED if frozen else Node.PROCESS_MODE_INHERIT


func configure(target: Node2D, resolver: DamageResolver) -> void:
	if is_node_ready():
		stop_combat()
	_target = target
	_resolver = resolver
	if is_node_ready():
		_start_combat()


func _start_combat() -> void:
	if not _configuration_valid or health.is_dead or not is_instance_valid(_target):
		return
	_target_health = _target.get_node_or_null(^"HealthComponent") as Health
	if not _has_live_target() or not is_instance_valid(_resolver):
		return
	_target_health.died.connect(_on_target_died)
	_target.tree_exiting.connect(stop_combat)
	_combat_enabled = true
	set_physics_process(true)
	if definition.contact_damage_enabled:
		_contact.configure(
			_target, _resolver, definition.contact_damage, definition.contact_damage_interval,
			definition.contact_radius, definition.contact_hit_flash_duration,
		)


func stop_combat() -> void:
	_combat_enabled = false
	aggro = false
	target_distance = -1.0
	velocity = Vector2.ZERO
	set_physics_process(false)
	if is_instance_valid(_target_health) and _target_health.died.is_connected(_on_target_died):
		_target_health.died.disconnect(_on_target_died)
	if is_instance_valid(_target) and _target.tree_exiting.is_connected(stop_combat):
		_target.tree_exiting.disconnect(stop_combat)
	_target_health = null
	_target = null
	_resolver = null
	if _attack != null:
		_attack.cancel()
	if _contact != null:
		_contact.stop_damage()
	if health != null and not health.is_dead:
		_set_state(State.IDLE)


func get_state_name() -> String:
	return str(State.keys()[state])


func _physics_process(delta: float) -> void:
	if combat_time != null and combat_time.is_hit_stopped:
		return
	if not _has_live_target() or not is_instance_valid(_resolver):
		stop_combat()
		return

	var to_target := _target.global_position - global_position
	target_distance = to_target.length()
	if not aggro:
		if target_distance > definition.detection_range:
			return
		_activate_aggro()

	_attack.advance(delta, _target, _resolver)
	if not _combat_enabled or _attack.is_attacking():
		return

	if target_distance <= definition.attack_trigger_range:
		velocity = Vector2.ZERO
		_attack.start_attack(to_target, _target, _resolver)
		return

	var direction := to_target.normalized()
	if definition.separation_enabled:
		direction = (direction + _get_separation() * definition.separation_strength).limit_length()
	velocity = direction * definition.move_speed
	move_and_slide()
	target_distance = global_position.distance_to(_target.global_position)


func _get_separation() -> Vector2:
	var combined := Vector2.ZERO
	var radius := definition.separation_radius
	for node in get_tree().get_nodes_in_group(ENEMY_GROUP):
		var neighbor := node as CharacterBody2D
		if neighbor == null or neighbor == self or neighbor.is_queued_for_deletion():
			continue
		var away := global_position - neighbor.global_position
		var distance := away.length()
		if distance >= radius:
			continue
		var neighbor_health := neighbor.get_node_or_null(^"HealthComponent") as Health
		if neighbor_health == null or neighbor_health.is_dead:
			continue
		if distance <= 0.001:
			away = Vector2.LEFT if get_instance_id() < neighbor.get_instance_id() else Vector2.RIGHT
		combined += away.normalized() * (1.0 - distance / radius)
	return combined.limit_length()


func _has_live_target() -> bool:
	return (
		is_instance_valid(_target) and _target.is_inside_tree() and not _target.is_queued_for_deletion()
		and is_instance_valid(_target_health) and not _target_health.is_dead
	)


func _activate_aggro() -> void:
	aggro = true
	_set_state(State.CHASE)


func _set_state(next_state: State) -> void:
	if state != next_state:
		state = next_state
		state_changed.emit(state)


func _on_attack_phase_changed(phase: int) -> void:
	if not _combat_enabled:
		return
	match phase:
		EnemyAttack.Phase.WINDUP:
			velocity = Vector2.ZERO
			_set_state(State.WINDUP)
		EnemyAttack.Phase.ACTIVE:
			_set_state(State.ACTIVE)
		EnemyAttack.Phase.RECOVERY:
			_set_state(State.RECOVERY)
		EnemyAttack.Phase.COOLDOWN, EnemyAttack.Phase.READY:
			_set_state(State.CHASE)


func _on_damage_received(result: DamageResult) -> void:
	if health.is_dead:
		return
	if _combat_enabled and not aggro and result.context != null and result.context.source == _target:
		_activate_aggro()
	if result.context != null and result.context.hit_flash_duration > 0.0:
		_body_visual.color = Color.WHITE
		_flash.start(result.context.hit_flash_duration)


func _process(_delta: float) -> void:
	if health.is_dead:
		var left := _death_timer.time_left / _death_timer.wait_time
		$Visuals.modulate.a = left
		$Visuals.scale = Vector2.ONE * lerpf(0.85, 1.0, left)
	elif not _flash.is_stopped():
		_body_visual.color = _body_color.lerp(Color.WHITE, _flash.time_left / _flash.wait_time)


func _restore_body_color() -> void:
	_body_visual.color = DEAD_COLOR if health.is_dead else _body_color


func _on_died(_result: DamageResult) -> void:
	stop_combat()
	_body_shape.set_deferred(&"disabled", true)
	set_deferred(&"collision_layer", 0)
	set_deferred(&"collision_mask", 0)
	_flash.stop()
	_restore_body_color()
	_health_bar.hide()
	queue_redraw()
	_set_state(State.DEAD)
	if definition.death_visual_duration == 0.0:
		queue_free()
	else:
		_death_timer.start(definition.death_visual_duration)


func _on_target_died(_result: DamageResult) -> void:
	stop_combat()


func _update_health_bar(current: float, maximum: float) -> void:
	_health_bar.value = current / maximum


func _draw() -> void:
	if not show_debug_ranges or not _configuration_valid or state == State.DEAD:
		return
	draw_arc(Vector2.ZERO, definition.detection_range, 0.0, TAU, 64, Color(0.85, 0.56, 0.44, 0.34), 1.0, true)
	draw_arc(Vector2.ZERO, definition.attack_trigger_range, 0.0, TAU, 32, Color(1.0, 0.59, 0.34, 0.64), 1.0, true)
