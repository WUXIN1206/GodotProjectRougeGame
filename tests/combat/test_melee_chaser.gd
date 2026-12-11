extends SceneTree

const ENEMY_SCENE = preload("res://game/actors/enemies/melee_chaser/melee_chaser.tscn")
const PLAYER_SCENE = preload("res://game/actors/player/player.tscn")
const DEFINITION = preload("res://content/enemies/prototype_melee_chaser/enemy_definition.tres")
const Enemy = preload("res://game/actors/enemies/enemy_controller.gd")
const Player = preload("res://game/actors/player/player.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")

var _view: SubViewport
var _player: Player
var _resolver: Resolver
var _phases: Array[Vector3i] = []
var _hits: Array[DamageRecord] = []
var _passes: int = 0
var _failures: int = 0


class DamageRecord:
	var frame: int
	var actor_id: int
	var attack_id: int
	var after: float


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_perception()
	await _test_attack_cycle()
	await _test_multienemy()
	await _test_separation()
	await _test_collisions()
	await _test_target_freed_in_windup()
	for phase in [Enemy.State.WINDUP, Enemy.State.ACTIVE, Enemy.State.RECOVERY]:
		await _test_lethal_phase(phase)
	print("M1-D chaser fixture: %d passed, %d failed" % [_passes, _failures])
	quit(0 if _failures == 0 else 1)


func _test_perception() -> void:
	_setup(Vector2(900, 500))
	var enemy := _spawn(Vector2(500, 500))
	await _ticks(3)
	_expect(enemy.state == Enemy.State.IDLE and not enemy.aggro and enemy.velocity.is_zero_approx(), "idle at 400 px")
	_player.position = Vector2(859, 500)
	await _ticks(3)
	_expect(enemy.aggro and enemy.state == Enemy.State.CHASE and is_equal_approx(enemy.get_real_velocity().length(), 180.0), "detection at 359 px with real 180 px/s chase")
	var previous := enemy.position.x
	_player.position = Vector2(1100, 500)
	await _ticks(4)
	_expect(enemy.aggro and enemy.target_distance > 360 and enemy.position.x > previous, "chase persists outside detection radius")
	_player.queue_free()
	await _ticks(4)
	_expect(not enemy.aggro and enemy.velocity.is_zero_approx(), "freed player stops the chase")
	await _dispose()
	_setup(Vector2(900, 500))
	enemy = _spawn(Vector2(500, 500))
	await _ticks(2)
	var result := _strike(enemy, 1, 20.0)
	_expect(result.applied_damage == 20.0 and enemy.aggro and enemy.health.current_health == 40.0, "valid damage activates an idle enemy")
	await _dispose()


func _test_attack_cycle() -> void:
	_setup(Vector2(568, 500))
	var enemy := _spawn(Vector2(500, 500))
	var entered := await _until(enemy, Enemy.State.WINDUP)
	_expect(entered and enemy.target_distance <= 68.0 and enemy.velocity.is_zero_approx(), "attack starts at <=68 px and stops")
	var locked := enemy.attack_direction
	var origin := enemy.position
	_player.position = Vector2(500, 600)
	await _ticks(4)
	var result := _strike(enemy, 1, 20.0)
	_expect(result.applied_damage == 20.0 and enemy.state == Enemy.State.WINDUP and locked == enemy.attack_direction, "windup lock and no interruption by ordinary damage")
	await _until(enemy, Enemy.State.ACTIVE)
	_expect(enemy.attack_direction == locked and _player.health.current_health == 100.0 and enemy.position == origin, "out of sector evades without cancelling attack")
	await _ticks(1)
	_player.position = Vector2(560, 500)
	await _ticks(3)
	_expect(_player.health.current_health == 85.0 and _hits.size() == 1, "entering during ACTIVE hits once")
	await _until(enemy, Enemy.State.RECOVERY)
	_expect(enemy.velocity.is_zero_approx() and enemy.position == origin, "attack phases remain stationary")
	await _until(enemy, Enemy.State.CHASE)
	await _ticks(7)
	_expect(enemy.state == Enemy.State.CHASE and enemy.cooldown_remaining > 0.0 and enemy.velocity.is_zero_approx(), "wait within trigger range while cooling down")
	await _until(enemy, Enemy.State.WINDUP)
	var starts: Array[int] = []
	for row in _phases:
		if row.x == Enemy.State.WINDUP:
			starts.append(row.y)
	var windup := _phase_delta(Enemy.State.WINDUP, Enemy.State.ACTIVE)
	var active := _phase_delta(Enemy.State.ACTIVE, Enemy.State.RECOVERY)
	var recovery := _phase_delta(Enemy.State.RECOVERY, Enemy.State.CHASE)
	var period := starts[1] - starts[0] if starts.size() >= 2 else -1
	print("Chaser physics ticks: windup=%d active=%d recovery=%d period=%d" % [windup, active, recovery, period])
	_expect(windup == 27 and active == 6 and recovery == 27 and period == 90, "27/6/27 plus 30 cooldown")
	await _until(enemy, Enemy.State.RECOVERY)
	_player.position = Vector2(710, 500)
	await _until(enemy, Enemy.State.CHASE)
	await _ticks(3)
	_expect(enemy.cooldown_remaining > 0.0 and enemy.get_real_velocity().length() > 170.0, "cooldown permits chase outside trigger")
	await _dispose()


func _test_multienemy() -> void:
	_setup(Vector2(500, 500))
	var a := _spawn(Vector2(440, 450))
	var b := _spawn(Vector2(440, 550))
	var c := _spawn(Vector2(590, 500))
	await _ticks(70)
	var source_ids: Dictionary[int, bool] = {}
	for hit in _hits:
		if hit.attack_id == 1:
			source_ids[hit.actor_id] = true
	_expect(source_ids.size() == 3 and _player.health.current_health == 55.0, "three enemies with local ID 1 deal three independent hits")
	_expect(a.attack_direction != b.attack_direction and a.definition == b.definition, "different locked directions share static resource")
	var b_id: int = b.attack_id
	_strike(a, 1, 20.0)
	_expect(a.health.current_health == 40.0 and b.health.current_health == 60.0 and b.attack_id == b_id and c.health.current_health == 60.0, "shared definition keeps HP and attack state independent")
	var earliest := _hits[0].frame if not _hits.is_empty() else 0
	var simultaneous := false
	for hit in _hits:
		for other in _hits:
			if hit.actor_id != other.actor_id and hit.frame == other.frame:
				simultaneous = true
	print("Three attackers: first physics frame %d, player HP %.1f, simultaneous=%s" % [earliest, _player.health.current_health, simultaneous])
	_expect(simultaneous, "two enemies can hit in the same physics frame")
	await _dispose()


func _test_separation() -> void:
	_setup(Vector2(850, 500))
	var left := _spawn(Vector2(550, 462))
	var middle := _spawn(Vector2(550, 500))
	var right := _spawn(Vector2(550, 538))
	var direct_y := left.position.direction_to(_player.position).y
	await _ticks(1)
	var adjusted_y := left.get_real_velocity().normalized().y
	print("Separation at 38 px: direct Y %.4f, actual Y %.4f" % [direct_y, adjusted_y])
	_expect(left.state == Enemy.State.CHASE and adjusted_y < direct_y - 0.03, "close neighbor steers chase away from direct pursuit")
	var peak_speed := 0.0
	for i in 45:
		await _ticks(1)
		for enemy: Enemy in [left, middle, right]:
			peak_speed = maxf(peak_speed, enemy.get_real_velocity().length())
	_expect(peak_speed > 179.0 and peak_speed <= DEFINITION.move_speed + 0.1, "three separated chasers stay within the 180 px/s speed limit")
	await _dispose()

	_setup(Vector2(625, 500))
	left = _spawn(Vector2(496, 500))
	middle = _spawn(Vector2(534, 500))
	right = _spawn(Vector2(572, 500))
	var minimum_gap := INF
	for i in 60:
		await _ticks(1)
		minimum_gap = minf(minimum_gap, left.position.distance_to(middle.position))
		minimum_gap = minf(minimum_gap, middle.position.distance_to(right.position))
	print("Three-body pursuit: peak speed %.3f px/s, minimum enemy gap %.3f px" % [peak_speed, minimum_gap])
	_expect(minimum_gap >= 31.9 and minimum_gap < 32.4 and left.position.x > 498.0 and middle.position.x > 536.0, "three moving enemies reach contact without passing through each other")
	await _dispose()


func _test_collisions() -> void:
	_setup(Vector2(760, 500))
	var wall := StaticBody2D.new()
	wall.position = Vector2(660, 500)
	var collider := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(24, 400)
	collider.shape = rectangle
	wall.add_child(collider)
	_view.add_child(wall)
	var enemy := _spawn(Vector2(550, 500))
	await _ticks(70)
	_expect(enemy.position.x <= 632.1 and enemy.position.x > 631.0 and _player.health.current_health == 100.0, "enemy body stops at wall")
	await _dispose()
	_setup(Vector2(566, 500))
	enemy = _spawn(Vector2(500, 500))
	await _until(enemy, Enemy.State.WINDUP)
	_send_key(KEY_A, true)
	await _ticks(20)
	_send_key(KEY_A, false)
	await _ticks(2)
	var gap := _player.position.distance_to(enemy.position)
	print("Player-to-enemy minimum body gap %.3f px" % gap)
	_expect(gap >= 31.9 and gap < 32.4 and enemy.velocity.is_zero_approx(), "player body does not pass a stationary enemy")
	await _dispose()


func _test_target_freed_in_windup() -> void:
	_setup(Vector2(560, 500))
	var enemy := _spawn(Vector2(500, 500))
	var entered := await _until(enemy, Enemy.State.WINDUP)
	var state_at_exit: Array[int] = []
	_player.tree_exiting.connect(func() -> void: state_at_exit.append(enemy.state))
	_player.queue_free()
	await _ticks(2)
	_expect(entered and state_at_exit == [Enemy.State.IDLE] and not enemy.aggro and enemy.phase_remaining == 0.0, "target tree exit cancels windup synchronously")
	await _ticks(32)
	var reached_active := _phases.any(func(snapshot: Vector3i) -> bool: return snapshot.x == Enemy.State.ACTIVE)
	_expect(not reached_active and enemy.velocity.is_zero_approx() and _hits.is_empty(), "freed target leaves no active attack or movement")
	await _dispose()


func _test_lethal_phase(phase: int) -> void:
	_setup(Vector2(560, 500))
	var enemy := _spawn(Vector2(500, 500))
	var entered := await _until(enemy, phase)
	var before := _player.health.current_health
	var struck_at := Engine.get_physics_frames()
	var release_ticks: Array[int] = []
	enemy.tree_exited.connect(func() -> void: release_ticks.append(Engine.get_physics_frames() - struck_at))
	var result := _strike(enemy, 1, 60.0)
	_expect(entered and result.killed and enemy.state == Enemy.State.DEAD and enemy.velocity.is_zero_approx(), "lethal hit cancels phase %d" % phase)
	await _ticks(2)
	_expect(is_instance_valid(enemy) and enemy.get_node(^"CollisionShape2D").get("disabled") and not enemy.get_node(^"Hurtbox").can_receive_hit(), "corpse disables body and hurtbox")
	await _ticks(20)
	_expect(not is_instance_valid(enemy) and _player.health.current_health == before, "corpse releases without later damage")
	print("Corpse release from %s: %s physics ticks" % [Enemy.State.keys()[phase], release_ticks])
	_expect(release_ticks.size() == 1 and release_ticks[0] >= 17 and release_ticks[0] <= 19, "corpse releases after 18 physics ticks with one-tick tolerance")
	await _dispose()


func _setup(at: Vector2) -> void:
	_phases.clear()
	_hits.clear()
	_view = SubViewport.new()
	_view.size = Vector2i(1200, 900)
	_view.world_2d = World2D.new()
	root.add_child(_view)
	_resolver = Resolver.new()
	_view.add_child(_resolver)
	_resolver.damage_dealt.connect(_on_damage)
	_player = PLAYER_SCENE.instantiate() as Player
	_player.position = at
	_view.add_child(_player)


func _spawn(at: Vector2) -> Enemy:
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	enemy.definition = DEFINITION
	enemy.position = at
	_view.add_child(enemy)
	enemy.state_changed.connect(_on_enemy_phase.bind(enemy))
	enemy.configure(_player, _resolver)
	return enemy


func _dispose() -> void:
	_view.queue_free()
	await process_frame
	await process_frame


func _strike(target: Enemy, id: int, amount: float) -> Result:
	var ctx := Context.new()
	ctx.source = _player
	ctx.source_id = _player.get_instance_id()
	ctx.target = target
	ctx.attack_id = id
	ctx.base_damage = amount
	return _resolver.resolve(ctx)


func _on_damage(result: Result) -> void:
	if result.context.target != _player:
		return
	var record := DamageRecord.new()
	record.frame = Engine.get_physics_frames()
	record.actor_id = result.context.source_id
	record.attack_id = result.context.attack_id
	record.after = result.health_after
	_hits.append(record)


func _on_enemy_phase(phase: int, enemy: Enemy) -> void:
	_phases.append(Vector3i(phase, Engine.get_physics_frames(), enemy.attack_id))


func _phase_delta(from: int, to: int) -> int:
	var start := -1
	for row in _phases:
		if row.x == from and start == -1:
			start = row.y
		elif row.x == to and start != -1:
			return row.y - start
	return -1


func _send_key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


func _until(enemy: Enemy, phase: int) -> bool:
	for i in 110:
		if enemy.state == phase:
			return true
		await _ticks(1)
	return false


func _expect(ok: bool, label: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures += 1
		push_error(label)
