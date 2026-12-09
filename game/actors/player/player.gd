extends CharacterBody2D

const MIN_AIM_DISTANCE_SQUARED: float = 1.0
const WeaponController = preload("res://game/build/weapons/weapon_controller.gd")

@export_range(1.0, 2000.0, 1.0) var move_speed: float = 280.0

var move_direction: Vector2 = Vector2.ZERO
var aim_direction: Vector2 = Vector2.RIGHT
var _pointer_in_viewport: Vector2

@onready var _aim_pivot: Node2D = $AimPivot
@onready var _weapon: WeaponController = $WeaponController


func _ready() -> void:
	_sync_pointer_position()
	get_viewport().size_changed.connect(_sync_pointer_position)


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer_in_viewport = event.position


func _physics_process(delta: float) -> void:
	_refresh_aim()
	_weapon.advance(delta, aim_direction)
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
