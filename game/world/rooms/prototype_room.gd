extends Node2D

signal restart_requested
signal menu_requested

const PlayerController = preload("res://game/actors/player/player.gd")
const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")
const Feedback = preload("res://game/combat/feedback/combat_feedback_controller.gd")
const WeaponController = preload("res://game/build/weapons/weapon_controller.gd")
const TargetDummy = preload("res://tests/combat/target_dummy.gd")
const DamageableDummy = preload("res://tests/combat/damageable_dummy.gd")
const DamageZone = preload("res://tests/combat/damage_zone.gd")
const DamageContext = preload("res://game/combat/damage/damage_context.gd")
const DamageResult = preload("res://game/combat/damage/damage_result.gd")
const DamageResolver = preload("res://game/combat/damage/damage_resolver.gd")
const Enemy = preload("res://game/actors/enemies/enemy_controller.gd")
const EnemyDefinition = preload("res://game/actors/enemies/enemy_definition.gd")
const MELEE_CHASER = preload("res://game/actors/enemies/melee_chaser/melee_chaser.tscn")
const STANDARD_ENEMY = preload("res://content/enemies/prototype_melee_chaser/enemy_definition.tres")
const CONTACT_ENEMY = preload("res://content/enemies/prototype_melee_chaser/contact_variant.tres")
const WALL_THICKNESS: float = 24.0
const GRID_SPACING: int = 96
const ATTACK_TRACE_LIMIT: int = 64

@export var room_size: Vector2i = Vector2i(1920, 1080)

var attack_trace: Array[Dictionary] = []
var damage_trace: Array[Dictionary] = []
var damage_dealt: float = 0.0
var defeated_targets: int = 0
var player_deaths: int = 0
var last_damage_received: float = 0.0
var last_damage_source: String = "—"
var enemy_kills: int = 0
var enemy_trace: Array[Dictionary] = []
var dash_trace: Array[Dictionary] = []
var blocked_trace: Array[Dictionary] = []
var blocked_count: int = 0
var last_blocked: String = "—"

@onready var _player: PlayerController = $Player
@onready var combat_time: Clock = $CombatTimeController
@onready var feedback: Feedback = $CombatFeedbackController
@onready var _weapon: WeaponController = $Player/WeaponController
@onready var _spawn: Marker2D = $PlayerSpawn
@onready var _walls: StaticBody2D = $Walls
@onready var _camera: Camera2D = $Player/FollowCamera
@onready var _debug_readout: Label = %DebugReadout
@onready var _resolver: DamageResolver = $DamageResolver
@onready var _reset_button: Button = %ResetTargets
@onready var _death_panel: Control = $Interface/DeathPanel
@onready var _restart_button: Button = _death_panel.get_node("%RestartPrototype") as Button
@onready var _health_label: Label = %PlayerHealthLabel
@onready var _health_bar: ProgressBar = %PlayerHealthBar
@onready var _enemies: Node2D = $Enemies
@onready var _enemy_debug: Label = %EnemyDebug
@onready var _show_enemy_ranges: CheckButton = %ShowEnemyRanges
@onready var _dash_heading: Label = %DashHeading
@onready var _charge_bar: ProgressBar = %DashCharge
@onready var _dash_readout: Label = %DashReadout


func _ready() -> void:
	_player.combat_time = combat_time
	feedback.bind_room(_player, _resolver, combat_time, _camera)
	$Interface/FeedbackSettings.bind_feedback(feedback)
	_player.dash.dash_started.connect(_record_dash.bind("start"))
	_player.dash.dash_ended.connect(_on_dash_ended)
	_resolver.damage_blocked.connect(_on_damage_blocked)
	_weapon.phase_changed.connect(_on_attack_phase_changed)
	_weapon.hit_confirmed.connect(_on_hit_confirmed)
	_resolver.damage_dealt.connect(_on_damage_dealt)
	_resolver.kill_confirmed.connect(_on_kill_confirmed)
	_player.health.health_changed.connect(_update_health_hud)
	_player.health.died.connect(_on_player_died)
	_update_health_hud(_player.health.current_health, _player.health.max_health)
	for zone: DamageZone in $DamageZones.get_children():
		zone.combat_time = combat_time
		zone.configure(_resolver)
	_reset_button.pressed.connect(_reset_targets)
	(%BackToMenu as Button).pressed.connect(menu_requested.emit)
	_restart_button.pressed.connect(restart_requested.emit)
	(_death_panel.get_node("%DeathBackToMenu") as Button).pressed.connect(menu_requested.emit)
	(%SpawnSingleEnemy as Button).pressed.connect(_spawn_single_enemy)
	(%SpawnEnemyGroup as Button).pressed.connect(_spawn_enemy_group)
	(%SpawnContactEnemy as Button).pressed.connect(_spawn_contact_enemy)
	(%ClearEnemies as Button).pressed.connect(_clear_enemies)
	_show_enemy_ranges.toggled.connect(_toggle_enemy_ranges)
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
	var speed := _player.actual_speed
	var aim := rad_to_deg(_player.aim_direction.angle())
	var center := _camera.get_screen_center_position()
	var view := get_viewport_rect().size
	_debug_readout.text = (
		"Position   (%.1f, %.1f)\nMove       (%.2f, %.2f)\nSpeed      %.1f px/s\n"
		+ "Aim        %.1f°\nCamera     (%.1f, %.1f)\nView       %.0f × %.0f\n\n"
		+ "%s  #%d  Starts %d\nRemaining %.3f s  Move ×%.2f\nAttack %.1f°  Hits %d\nHeld %s  Buffer %s\n\n"
		+ "Received %.1f  ·  %s\nDealt %.1f  ·  Defeated %d"
	) % [
		foot.x, foot.y, movement.x, movement.y, speed, aim, center.x, center.y, view.x, view.y,
		_weapon.get_state_name(), _weapon.attack_id, _weapon.attacks_started,
		_weapon.state_remaining, _weapon.get_movement_multiplier(),
		rad_to_deg(_weapon.attack_direction.angle()), _weapon.hit_count,
		"yes" if _weapon.attack_held else "no", "yes" if _weapon.attack_buffered else "no",
		last_damage_received, last_damage_source, damage_dealt, defeated_targets,
	]
	_reset_button.disabled = _weapon.state != WeaponController.State.READY or _player.health.is_dead
	_update_enemy_debug()
	_update_dash_debug()


func _update_dash_debug() -> void:
	var dash := _player.dash
	var config := dash.definition
	if config == null or not config.is_valid():
		_dash_heading.text = "DASH  ·  Invalid configuration"
		_charge_bar.value = 0.0
		return
	var immune := dash.immunity_remaining > 0.0
	var status := "READY" if dash.current_charges > 0 else "RECHARGE"
	if _player.health.is_dead:
		status = "DEAD"
	elif dash.is_dashing:
		status = "IMMUNE" if immune else "EXPOSED"
	_dash_heading.text = "SHIFT   /   DASH    %s    %d/%d" % [status, dash.current_charges, config.max_charges]
	_dash_heading.modulate = Color("8beaff") if immune else Color("f8c372") if dash.is_dashing else Color.WHITE
	_charge_bar.value = 1.0 if dash.current_charges == config.max_charges else 0.0
	if dash.recharge_remaining > 0.0:
		_charge_bar.value = 1.0 - dash.recharge_remaining / config.recharge_duration
	_dash_readout.text = (
		"Recharge %.2f s    Action %.3f s\nDir (%.2f, %.2f)    %.0f px/s\n"
		+ "Travel %.1f    Last %.1f px\nBlocked %s    Immune %.3f s\n"
		+ "Reject %s    Cancel %s\nResist %d   %s"
	) % [
		dash.recharge_remaining, dash.dash_remaining, dash.dash_direction.x, dash.dash_direction.y, dash.dash_speed,
		dash.distance_moved if dash.is_dashing else 0.0, dash.last_distance,
		"yes" if dash.movement_blocked else "no", dash.immunity_remaining,
		"—" if dash.last_rejection.is_empty() else dash.last_rejection,
		"—" if _player.last_cancel_phase.is_empty() else _player.last_cancel_phase,
		blocked_count, last_blocked,
	]


func _physics_process(_delta: float) -> void:
	if not combat_time.is_hit_stopped and _player.dash.is_dashing:
		_record_dash("step")


func _on_dash_ended(cancelled: bool) -> void:
	_record_dash("cancel" if cancelled else "end")


func _record_dash(event: String) -> void:
	var dash := _player.dash
	if dash_trace.size() >= ATTACK_TRACE_LIMIT:
		dash_trace.pop_front()
	dash_trace.append({
		"event": event, "id": dash.dash_instance_id, "physics_frame": Engine.get_physics_frames(),
		"position": _player.position, "direction": dash.dash_direction, "aim": _player.aim_direction,
		"speed": _player.actual_speed, "distance": dash.distance_moved, "blocked": dash.movement_blocked,
		"elapsed": dash.dash_elapsed, "immune": dash.immunity_remaining,
		"charges": dash.current_charges, "recharge": dash.recharge_remaining,
		"phase": _weapon.get_state_name(), "held": _weapon.attack_held, "cancelled": _player.last_cancel_phase,
	})


func _on_damage_blocked(result: DamageResult) -> void:
	var context := result.context
	if context.target != _player:
		return
	blocked_count += 1
	last_blocked = "%s / %s" % [DamageContext.DamageType.keys()[context.damage_type], context.source.name]
	if blocked_trace.size() >= ATTACK_TRACE_LIMIT:
		blocked_trace.pop_front()
	blocked_trace.append({
		"physics_frame": Engine.get_physics_frames(), "elapsed": _player.dash.dash_elapsed,
		"id": context.attack_id, "source": str(context.source.name), "source_id": context.source_id,
		"type": context.damage_type, "before": result.health_before, "after": result.health_after,
		"applied": result.applied_damage, "overkill": result.overkill_damage, "reason": result.rejection_reason,
	})


func _on_attack_phase_changed(id: int, _phase: int) -> void:
	_append_attack_trace({
		"attack_id": id,
		"phase": _weapon.get_state_name(),
		"aim_deg": rad_to_deg(_player.aim_direction.angle()),
		"attack_deg": rad_to_deg(_weapon.attack_direction.angle()),
		"movement_multiplier": _weapon.get_movement_multiplier(),
	})


func _on_hit_confirmed(id: int, source: Node2D, target: Node2D, direction: Vector2) -> void:
	if target is TargetDummy:
		target.record_hit(id)
	else:
		var config := _weapon.attack_definition
		var context := DamageContext.new()
		context.source = source
		context.source_id = source.get_instance_id()
		context.target = target
		context.attack_id = id
		context.base_damage = config.base_damage
		context.damage_type = config.damage_type
		context.attack_direction = direction
		context.hit_flash_duration = config.hit_flash_duration
		_resolver.resolve(context)
	_append_attack_trace({"attack_id": id, "target": str(target.name), "attack_deg": rad_to_deg(direction.angle())})


func _on_damage_dealt(result: DamageResult) -> void:
	var context := result.context
	if context.target == _player:
		last_damage_received = result.applied_damage
		last_damage_source = str(context.source.name)
	if context.source == _player:
		damage_dealt += result.applied_damage
	if damage_trace.size() >= ATTACK_TRACE_LIMIT:
		damage_trace.pop_front()
	damage_trace.append({
		"id": context.attack_id, "source": str(context.source.name), "source_id": context.source_id,
		"target": str(context.target.name), "type": context.damage_type,
		"resolved": result.resolved_damage, "applied": result.applied_damage,
		"after": result.health_after, "killed": result.killed,
		"physics_frame": Engine.get_physics_frames(),
	})


func _on_kill_confirmed(result: DamageResult) -> void:
	if result.context.source == _player:
		defeated_targets += 1
		if result.context.target is Enemy:
			enemy_kills += 1


func _update_health_hud(current: float, maximum: float) -> void:
	_health_bar.value = current / maximum
	_health_label.text = "%s  %d / %d HP" % ["ALIVE" if current > 0.0 else "DEAD", ceili(current), ceili(maximum)]


func _on_player_died(_result: DamageResult) -> void:
	combat_time.finish()
	player_deaths += 1
	for zone: DamageZone in $DamageZones.get_children():
		zone.stop_damage()
	for enemy: Enemy in _enemies.get_children():
		enemy.stop_combat()
	_death_panel.show()
	_restart_button.grab_focus()


func _reset_targets() -> void:
	if _weapon.state != WeaponController.State.READY or _player.health.is_dead:
		return
	for target: DamageableDummy in $DamageableTargets.get_children():
		target.reset_target()


func _spawn_single_enemy() -> void:
	_replace_enemies([Vector2(525, 540)], STANDARD_ENEMY)


func _spawn_enemy_group() -> void:
	_replace_enemies([Vector2(618, 430), Vector2(638, 540), Vector2(618, 650)], STANDARD_ENEMY)


func _spawn_contact_enemy() -> void:
	_replace_enemies([Vector2(646, 540)], CONTACT_ENEMY)


func _replace_enemies(anchors: Array[Vector2], definition: EnemyDefinition) -> void:
	if _player.health.is_dead:
		return
	_clear_enemies()
	var player_shape := _player.get_node(^"CollisionShape2D").get("shape") as CircleShape2D
	var player_clearance := player_shape.radius + definition.body_radius + 8.0
	for index in anchors.size():
		var point := _find_enemy_spawn(anchors[index], player_clearance, definition.body_radius)
		if not point.is_finite():
			push_warning("No clear test spawn is available for enemy %d." % (index + 1))
			continue
		var enemy := MELEE_CHASER.instantiate() as Enemy
		enemy.name = "MeleeChaser%d" % (index + 1)
		enemy.definition = definition
		enemy.combat_time = combat_time
		enemy.position = point
		enemy.show_debug_ranges = _show_enemy_ranges.button_pressed
		_enemies.add_child(enemy)
		feedback.bind_enemy(enemy)
		enemy.configure(_player, _resolver)
		enemy.state_changed.connect(_record_enemy_state.bind(enemy))
		_record_enemy_state(enemy.state, enemy)


func _find_enemy_spawn(anchor: Vector2, player_clearance: float, radius: float) -> Vector2:
	for offset: Vector2 in [Vector2.ZERO, Vector2(0, -96), Vector2(0, 96), Vector2(-96, 0), Vector2(-96, -96), Vector2(-96, 96)]:
		var point := anchor + offset
		if point.distance_to(_player.position) < player_clearance:
			continue
		var blocked := false
		for enemy: Enemy in _enemies.get_children():
			if point.distance_to(enemy.position) < radius + enemy.definition.body_radius + 8.0:
				blocked = true
				break
		if not blocked:
			return point
	return Vector2.INF


func _clear_enemies() -> void:
	for enemy: Enemy in _enemies.get_children():
		enemy.stop_combat()
		_enemies.remove_child(enemy)
		enemy.queue_free()


func _toggle_enemy_ranges(enabled: bool) -> void:
	for enemy: Enemy in _enemies.get_children():
		enemy.show_debug_ranges = enabled


func _record_enemy_state(state: int, enemy: Enemy) -> void:
	if enemy_trace.size() >= ATTACK_TRACE_LIMIT:
		enemy_trace.pop_front()
	enemy_trace.append({
		"name": str(enemy.name), "source_id": enemy.get_instance_id(), "state": state,
		"attack_id": enemy.attack_id, "direction": enemy.attack_direction,
		"distance": enemy.target_distance, "physics_frame": Engine.get_physics_frames(),
	})


func _update_enemy_debug() -> void:
	var alive := 0
	var first: Enemy
	for enemy: Enemy in _enemies.get_children():
		if not enemy.health.is_dead:
			alive += 1
			if first == null:
				first = enemy
	var summary := "Enemies %d  ·  Defeated %d" % [alive, enemy_kills]
	if first != null:
		var stats := first.definition
		summary += ("\n%s  %d / %d HP\nAggro %s  ·  Distance %.1f\nSense %.0f  ·  Trigger %.0f\nRange %.0f  ·  Aim %.0f°\nPhase %.2f  ·  Cooldown %.2f\nContact %s" % [
			first.get_state_name(), ceili(first.health.current_health), ceili(first.health.max_health),
			"on" if first.aggro else "off", first.target_distance, stats.detection_range,
			stats.attack_trigger_range, stats.attack_definition.attack_range, rad_to_deg(first.attack_direction.angle()),
			first.phase_remaining, first.cooldown_remaining, "on" if stats.contact_damage_enabled else "off",
		])
	_enemy_debug.text = summary


func _append_attack_trace(entry: Dictionary) -> void:
	if attack_trace.size() >= ATTACK_TRACE_LIMIT:
		attack_trace.pop_front()
	entry["physics_frame"] = Engine.get_physics_frames()
	entry["simulation_step"] = combat_time.simulation_step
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
