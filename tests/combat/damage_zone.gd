extends Area2D

const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")

const Hurtbox = preload("res://game/actors/components/hurtbox_component.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")

@export var damage_per_tick: float = 10.0
@export var damage_interval: float = 0.50
@export var zone_radius: float = 80.0
@export var hit_flash_duration: float = 0.10
@export var zone_color: Color = Color("c87455")

var combat_time: Clock
var _resolver: Resolver
var _clock: float = 0.0
var _tick_id: int = 0
var _next_tick: Dictionary[int, Dictionary] = {}


func _ready() -> void:
	set_physics_process(false)
	if not _has_valid_config():
		push_error("DamageZone has an invalid radius, interval, damage, or flash duration.")
		return
	var circle := CircleShape2D.new()
	circle.radius = zone_radius
	$CollisionShape2D.shape = circle
	$ZoneName.text = str(name)
	queue_redraw()


func configure(resolver: Resolver) -> void:
	_resolver = resolver
	set_physics_process(_has_valid_config())


func stop_damage() -> void:
	set_physics_process(false)
	_next_tick.clear()


func _physics_process(delta: float) -> void:
	if combat_time != null and combat_time.is_hit_stopped:
		return
	_clock += delta
	for id: int in _next_tick.keys():
		var entry := _next_tick[id]
		var target_ref: WeakRef = entry["target"]
		if target_ref.get_ref() == null or float(entry["due"]) <= _clock + 0.000001:
			_next_tick.erase(id)
	for area in get_overlapping_areas():
		if not is_physics_processing():
			break
		var hurtbox := area as Hurtbox
		if hurtbox == null or hurtbox.kind != Hurtbox.Kind.PLAYER or not hurtbox.can_receive_hit():
			continue
		var target := hurtbox.get_target()
		var id := target.get_instance_id()
		if _next_tick.has(id):
			continue
		# Schedule from this tick. A hitch never replays missed damage ticks.
		_next_tick[id] = {"due": _clock + damage_interval, "target": weakref(target)}
		_tick_id += 1
		var context := Context.new()
		context.source = self
		context.source_id = get_instance_id()
		context.target = target
		context.attack_id = _tick_id
		context.base_damage = damage_per_tick
		context.damage_type = Context.DamageType.AREA_TICK
		context.hit_flash_duration = hit_flash_duration
		_resolver.resolve(context)


func _has_valid_config() -> bool:
	return is_finite(damage_per_tick) and damage_per_tick >= 0.0 \
		and is_finite(damage_interval) and damage_interval > 0.0 \
		and is_finite(zone_radius) and zone_radius > 0.0 \
		and is_finite(hit_flash_duration) and hit_flash_duration >= 0.0


func _draw() -> void:
	if not _has_valid_config():
		return
	draw_circle(Vector2.ZERO, zone_radius, Color(zone_color, 0.22))
	draw_arc(Vector2.ZERO, zone_radius, 0.0, TAU, 64, zone_color, 2.0, true)
