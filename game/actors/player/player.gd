extends CharacterBody2D

const MIN_AIM_DISTANCE_SQUARED: float = 1.0
const WeaponController = preload("res://game/build/weapons/weapon_controller.gd")
const Health = preload("res://game/actors/components/health_component.gd")
const Damage = preload("res://game/combat/damage/damage_result.gd")
const DashController = preload("res://game/actors/player/abilities/dash_controller.gd")
const Immunity = preload("res://game/actors/components/damage_immunity_component.gd")
const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")
const IMMUNE_COLOR := Color("a1dfd7")
const DASH_COLOR := Color("f8c372")

@export_range(1.0, 2000.0, 1.0) var move_speed: float = 280.0

var combat_time: Clock
var move_direction: Vector2 = Vector2.ZERO
var aim_direction: Vector2 = Vector2.RIGHT
var actual_speed: float = 0.0
var last_cancel_phase: String = ""
var gameplay_input_enabled: bool = true
var _dash_requested: bool = false
var _focused: bool = true
var _previous_step: float = 0.0
var _pointer_in_viewport: Vector2

@onready var _aim_pivot: Node2D = $AimPivot
@onready var _weapon: WeaponController = $WeaponController
@onready var health: Health = $HealthComponent
@onready var dash: DashController = $DashController
@onready var immunity: Immunity = $DamageImmunityComponent
@onready var _body: Polygon2D = $Visuals/BodyVisual
@onready var _body_color: Color = _body.color
@onready var _normal_z: int = z_index
@onready var _hit_flash: Timer = $HitFlash


func _ready() -> void:
	dash.dash_started.connect(_on_dash_started)
	dash.dash_ended.connect(_on_dash_ended)
	health.damage_received.connect(_on_damage_received)
	health.died.connect(_on_died)
	_hit_flash.timeout.connect(_restore_body_color)
	_sync_pointer_position()
	get_viewport().size_changed.connect(_sync_pointer_position)


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer_in_viewport = event.position


func _unhandled_input(event: InputEvent) -> void:
	if gameplay_input_enabled and _focused and not health.is_dead and event.is_action_pressed(&"dash", false):
		if combat_time != null and combat_time.is_hit_stopped:
			# A rejected press must not become valid when the simulation resumes.
			if not _weapon.can_start_dash() or dash.current_charges == 0:
				return
		_dash_requested = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		_dash_requested = false
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
	elif what == NOTIFICATION_PAUSED:
		_dash_requested = false


func set_gameplay_input_enabled(enabled: bool) -> void:
	if enabled and health.is_dead:
		return
	gameplay_input_enabled = enabled
	if enabled:
		_weapon.set_attack_input_enabled(true)
	else:
		_stop_actions(health.is_dead)


func _stop_actions(stop_recharge: bool) -> void:
	_dash_requested = false
	velocity = Vector2.ZERO
	actual_speed = 0.0
	move_direction = Vector2.ZERO
	_weapon.cancel_attack()
	dash.cancel(stop_recharge)
	immunity.clear()
	_hit_flash.stop()
	_restore_body_color()
	queue_redraw()


func _exit_tree() -> void:
	if is_instance_valid(dash):
		_stop_actions(true)


func _physics_process(delta: float) -> void:
	if combat_time != null and combat_time.is_hit_stopped:
		return
	dash.advance(_previous_step)
	_previous_step = delta
	if not gameplay_input_enabled or health.is_dead:
		return
	_refresh_aim()
	move_direction = Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	if _dash_requested:
		_dash_requested = false
		var direction := aim_direction if move_direction.is_zero_approx() else move_direction
		dash.try_start(direction, global_position, _weapon.can_start_dash())
	_weapon.advance(delta, aim_direction)
	if health.is_dead or not gameplay_input_enabled:
		return
	if dash.is_dashing:
		_move_dash(delta)
		return
	velocity = move_direction * move_speed * _weapon.get_movement_multiplier()
	move_and_slide()
	actual_speed = get_real_velocity().length()
	_weapon.check_active_hits()


func _move_dash(delta: float) -> void:
	var before := global_position
	if not dash.movement_blocked:
		var collision := move_and_collide(dash.motion_for_step(delta))
		dash.record_motion(global_position, collision != null)
	velocity = (global_position - before) / delta
	actual_speed = velocity.length()
	_restore_body_color()
	queue_redraw()


func _on_dash_started() -> void:
	# Keep the immunity outline readable over overlapping enemy telegraphs.
	z_index = _normal_z + 1
	var cancelled := _weapon.begin_dash()
	if not cancelled.is_empty():
		last_cancel_phase = cancelled


func _on_dash_ended(_cancelled: bool) -> void:
	z_index = _normal_z
	_weapon.end_dash()
	_restore_body_color()
	queue_redraw()


func _process(_delta: float) -> void:
	_refresh_aim()
	if not _hit_flash.is_stopped():
		_restore_body_color()


func _refresh_aim() -> void:
	# Convert the viewport pointer again after the camera scrolls, even if the mouse stays still.
	var pointer_world := get_canvas_transform().affine_inverse() * _pointer_in_viewport
	var offset := pointer_world - _aim_pivot.global_position
	if offset.is_finite() and offset.length_squared() >= MIN_AIM_DISTANCE_SQUARED:
		aim_direction = offset.normalized()
		_aim_pivot.global_rotation = aim_direction.angle()


func _sync_pointer_position() -> void:
	_pointer_in_viewport = get_viewport().get_mouse_position()


func _on_damage_received(result: Damage) -> void:
	if not health.is_dead and result.context != null and result.context.hit_flash_duration > 0.0:
		_hit_flash.start(result.context.hit_flash_duration)
		_restore_body_color()


func _restore_body_color() -> void:
	if health.is_dead:
		_body.color = Color("75868a")
	elif dash.immunity_remaining > 0.0:
		_body.color = IMMUNE_COLOR
	else:
		var tint := DASH_COLOR if dash.is_dashing else _body_color
		_body.color = tint.lerp(Color.WHITE, _hit_flash.time_left / _hit_flash.wait_time)


func _draw() -> void:
	if not dash.is_dashing or health.is_dead:
		return
	var protected := dash.immunity_remaining > 0.0
	var tint := IMMUNE_COLOR if protected else DASH_COLOR
	var center := Vector2(0, -12)
	draw_arc(center, 21.0, 0.0, TAU, 40, tint, 3.0 if protected else 1.5, true)


func _on_died(_result: Damage) -> void:
	set_gameplay_input_enabled(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	set_physics_process(false)
	set_process(false)
