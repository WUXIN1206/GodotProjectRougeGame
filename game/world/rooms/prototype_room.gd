extends Node2D

const PlayerController = preload("res://game/actors/player/player.gd")
const WeaponController = preload("res://game/build/weapons/weapon_controller.gd")
const TargetDummy = preload("res://tests/combat/target_dummy.gd")
const WALL_THICKNESS: float = 24.0
const GRID_SPACING: int = 96
const ATTACK_TRACE_LIMIT: int = 64

@export var room_size: Vector2i = Vector2i(1920, 1080)

var attack_trace: Array[Dictionary] = []

@onready var _player: PlayerController = $Player
@onready var _weapon: WeaponController = $Player/WeaponController
@onready var _spawn: Marker2D = $PlayerSpawn
@onready var _walls: StaticBody2D = $Walls
@onready var _camera: Camera2D = $Player/FollowCamera
@onready var _debug_readout: Label = %DebugReadout


func _ready() -> void:
	_weapon.phase_changed.connect(_on_attack_phase_changed)
	_weapon.hit_confirmed.connect(_on_hit_confirmed)
	for bounds in _wall_rectangles():
		var wall_shape := RectangleShape2D.new()
		wall_shape.size = bounds.size
		var collider := CollisionShape2D.new()
		collider.shape = wall_shape
		collider.position = bounds.get_center()
		_walls.add_child(collider)
	_player.position = _spawn.position
	_update_camera_limits()
	_camera.make_current()
	_camera.reset_smoothing()
	_camera.force_update_scroll()
	get_viewport().size_changed.connect(_update_camera_limits)


func _process(_delta: float) -> void:
	var foot := _player.position
	var movement := _player.move_direction
	var speed := _player.get_real_velocity().length()
	var aim := rad_to_deg(_player.aim_direction.angle())
	var center := _camera.get_screen_center_position()
	var view := get_viewport_rect().size
	_debug_readout.text = (
		"Position   (%.1f, %.1f)\nMove       (%.2f, %.2f)\nSpeed      %.1f px/s\n"
		+ "Aim        %.1f°\nCamera     (%.1f, %.1f)\nView       %.0f × %.0f\n\n"
		+ "%s  #%d  Starts %d\nRemaining %.3f s  Move ×%.2f\nAttack %.1f°  Hits %d\nHeld %s  Buffer %s"
	) % [
		foot.x, foot.y, movement.x, movement.y, speed, aim, center.x, center.y, view.x, view.y,
		_weapon.get_state_name(), _weapon.attack_id, _weapon.attacks_started,
		_weapon.state_remaining, _weapon.get_movement_multiplier(),
		rad_to_deg(_weapon.attack_direction.angle()), _weapon.hit_count,
		"yes" if _weapon.attack_held else "no", "yes" if _weapon.attack_buffered else "no",
	]


func _on_attack_phase_changed(id: int, _phase: int) -> void:
	_append_attack_trace({
		"attack_id": id,
		"phase": _weapon.get_state_name(),
		"aim_deg": rad_to_deg(_player.aim_direction.angle()),
		"attack_deg": rad_to_deg(_weapon.attack_direction.angle()),
		"movement_multiplier": _weapon.get_movement_multiplier(),
	})


func _on_hit_confirmed(id: int, _source: Node2D, target: Node2D, direction: Vector2) -> void:
	if target is TargetDummy:
		target.record_hit(id)
	_append_attack_trace({"attack_id": id, "target": str(target.name), "attack_deg": rad_to_deg(direction.angle())})


func _append_attack_trace(entry: Dictionary) -> void:
	if attack_trace.size() >= ATTACK_TRACE_LIMIT:
		attack_trace.pop_front()
	entry["physics_frame"] = Engine.get_physics_frames()
	entry["time_usec"] = Time.get_ticks_usec()
	attack_trace.append(entry)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(room_size)), Color("1b3037"))
	for x in range(GRID_SPACING, room_size.x, GRID_SPACING):
		draw_line(Vector2(x, 0), Vector2(x, room_size.y), Color("294249"))
	for y in range(GRID_SPACING, room_size.y, GRID_SPACING):
		draw_line(Vector2(0, y), Vector2(room_size.x, y), Color("294249"))
	for bounds in _wall_rectangles():
		draw_rect(bounds, Color("526f77"))


func _wall_rectangles() -> Array[Rect2]:
	var width := float(room_size.x)
	var height := float(room_size.y)
	return [
		Rect2(0.0, 0.0, width, WALL_THICKNESS),
		Rect2(0.0, height - WALL_THICKNESS, width, WALL_THICKNESS),
		Rect2(0.0, WALL_THICKNESS, WALL_THICKNESS, height - 2.0 * WALL_THICKNESS),
		Rect2(width - WALL_THICKNESS, WALL_THICKNESS, WALL_THICKNESS, height - 2.0 * WALL_THICKNESS),
	]


func _update_camera_limits() -> void:
	var visible_world := get_viewport_rect().size / _camera.zoom
	# Leave equal space outside the room on axes where the viewport cannot fit inside it.
	var padding := ((visible_world - Vector2(room_size)) * 0.5).max(Vector2.ZERO).ceil()
	_camera.limit_left = -int(padding.x)
	_camera.limit_top = -int(padding.y)
	_camera.limit_right = room_size.x + int(padding.x)
	_camera.limit_bottom = room_size.y + int(padding.y)
