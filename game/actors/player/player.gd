extends CharacterBody2D

const MIN_AIM_DISTANCE_SQUARED: float = 1.0
const WeaponController = preload("res://game/build/weapons/weapon_controller.gd")
const Health = preload("res://game/actors/components/health_component.gd")
const Damage = preload("res://game/combat/damage/damage_result.gd")

@export_range(1.0, 2000.0, 1.0) var move_speed: float = 280.0

var move_direction: Vector2 = Vector2.ZERO
var aim_direction: Vector2 = Vector2.RIGHT
var _pointer_in_viewport: Vector2

@onready var _aim_pivot: Node2D = $AimPivot
@onready var _weapon: WeaponController = $WeaponController
@onready var health: Health = $HealthComponent
@onready var _body: Polygon2D = $Visuals/BodyVisual
@onready var _body_color: Color = _body.color
@onready var _hit_flash: Timer = $HitFlash


func _ready() -> void:
	health.damage_received.connect(_on_damage_received)
	health.died.connect(_on_died)
	_hit_flash.timeout.connect(_restore_body_color)
	_sync_pointer_position()
	get_viewport().size_changed.connect(_sync_pointer_position)


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer_in_viewport = event.position


func _physics_process(delta: float) -> void:
	_refresh_aim()
	_weapon.advance(delta, aim_direction)
	if health.is_dead:
		return
	move_direction = Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	velocity = move_direction * move_speed * _weapon.get_movement_multiplier()
	move_and_slide()
	_weapon.check_active_hits()


func _process(_delta: float) -> void:
	_refresh_aim()


func _refresh_aim() -> void:
	# Convert the viewport pointer again after the camera scrolls, even if the mouse stays still.
	var pointer_world := get_canvas_transform().affine_inverse() * _pointer_in_viewport
	var offset := pointer_world - _aim_pivot.global_position
	if offset.length_squared() >= MIN_AIM_DISTANCE_SQUARED:
		aim_direction = offset.normalized()
		_aim_pivot.global_rotation = aim_direction.angle()


func _sync_pointer_position() -> void:
	_pointer_in_viewport = get_viewport().get_mouse_position()


func _on_damage_received(result: Damage) -> void:
	if not health.is_dead and result.context != null and result.context.hit_flash_duration > 0.0:
		_body.color = Color("ffd8ad")
		_hit_flash.start(result.context.hit_flash_duration)


func _restore_body_color() -> void:
	_body.color = Color("75868a") if health.is_dead else _body_color


func _on_died(_result: Damage) -> void:
	velocity = Vector2.ZERO
	move_direction = Vector2.ZERO
	_weapon.cancel_attack()
	_hit_flash.stop()
	_restore_body_color()
	set_process_input(false)
	set_physics_process(false)
	set_process(false)
