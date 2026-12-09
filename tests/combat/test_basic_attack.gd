extends SceneTree

const PLAYER = preload("res://game/actors/player/player.tscn")
const DUMMY = preload("res://tests/combat/target_dummy.tscn")
const BASIC_ATTACK = preload("res://content/weapons/prototype_sword/basic_attack.tres")
const Weapon = preload("res://game/build/weapons/weapon_controller.gd")
const TargetDummy = preload("res://tests/combat/target_dummy.gd")
const SPAWN: Vector2 = Vector2(320, 240)
const AIM_POINT: Vector2 = Vector2(320, 229)

var _viewport: SubViewport
var _player: CharacterBody2D
var _weapon: Weapon
var _pointer: Vector2
var _phases: Array[Vector3i] = []
var _hits: Array[Dictionary] = []
var _failure_count: int = 0
var _ui_presses: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_tap_timing_and_direction()
	await _test_recovery_buffer_and_cooldown()
	await _test_hold_and_clear_input()
	await _test_overlap_and_query_capacity()
	await _test_moving_attack_origin()
	await _test_movement_and_ui()
	await _test_fractional_timing()
	_dispose_fixture()
	print("M1-B headless combat checks: %s (%d failed checks)" % [
		"PASS" if _failure_count == 0 else "FAIL", _failure_count,
	])
	quit(0 if _failure_count == 0 else 1)


func _test_tap_timing_and_direction() -> void:
	await _new_fixture()
	var near := _add_target(Vector2(56, -12))
	var wide := _add_target(Vector2(69, 31))
	var behind := _add_target(Vector2(-48, 0))
	var distant := _add_target(Vector2(150, 0))
	await _advance(2)
	_aim(Vector2.UP)
	_tap()
	await _until(Weapon.State.WINDUP)
	var attack := _weapon.attack_id
	_expect(_weapon.attack_direction.dot(Vector2.UP) > 0.999, "windup samples initial aim")
	_expect(near.hit_count == 0 and _weapon.get_movement_multiplier() == 0.6, "windup slows without hitting")
	_aim(Vector2.RIGHT)
	_tap()
	await _advance(2)
	_expect(_weapon.attack_direction.dot(Vector2.RIGHT) > 0.999, "windup follows aim changes")
	_expect(not _weapon.attack_buffered, "windup tap does not buffer")
	await _until(Weapon.State.ACTIVE)
	_expect(_weapon.hit_count == 2 and near.hit_count == 1 and wide.hit_count == 1, "active entry hits both overlapping targets")
	_expect(behind.hit_count == 0 and distant.hit_count == 0, "angle and range filters exclude targets")
	_expect(_weapon.get_movement_multiplier() == 0.6, "active slows movement")
	_aim(Vector2.LEFT)
	_tap()
	await _advance(2)
	_expect(not _weapon.attack_buffered, "active tap does not buffer")
	_expect(_weapon.attack_direction.dot(Vector2.RIGHT) > 0.999, "active attack retains its locked direction")
	await _until(Weapon.State.RECOVERY)
	_expect(_weapon.get_movement_multiplier() == 0.6, "recovery slows movement")
	_expect(near.hit_count == 1 and wide.hit_count == 1 and behind.hit_count == 0, "persistent contacts and post-lock aim add no hit")
	await _until(Weapon.State.READY)
	_expect(_weapon.attacks_started == 1 and _weapon.get_movement_multiplier() == 1.0, "one tap creates one attack and restores movement")
	_expect(not _contains_phase(Weapon.State.COOLDOWN), "zero cooldown skips its phase")
	_expect(_hits.size() == 2, "only two hit events are published")
	for hit in _hits:
		_expect(hit.id == attack and hit.source == _player and hit.phase == Weapon.State.ACTIVE, "hit event identifies attack, source and phase")
		_expect((hit.direction as Vector2).dot(Vector2.RIGHT) > 0.999, "hit event carries locked world direction")
	var ticks := [
		_phase_tick(attack, Weapon.State.ACTIVE) - _phase_tick(attack, Weapon.State.WINDUP),
		_phase_tick(attack, Weapon.State.RECOVERY) - _phase_tick(attack, Weapon.State.ACTIVE),
		_phase_tick(attack, Weapon.State.READY) - _phase_tick(attack, Weapon.State.RECOVERY),
	]
	_expect(ticks == [6, 6, 12], "default windup, active and recovery use 6/6/12 physics ticks")
	print("Single tap phase ticks at 60 Hz: %s" % [ticks])
	_tap()
	await _until(Weapon.State.ACTIVE)
	_expect(_weapon.attack_id == attack + 1 and _weapon.attack_direction.dot(Vector2.LEFT) > 0.999, "next attack uses new aim and ID")


func _test_recovery_buffer_and_cooldown() -> void:
	await _new_fixture(0.125)
	_add_target(Vector2(50, 0))
	_tap()
	await _until(Weapon.State.RECOVERY)
	var first := _weapon.attack_id
	_tap()
	_tap()
	_tap()
	_expect(_weapon.attack_buffered and not _weapon.attack_held, "recovery keeps a single cache through release")
	await _until(Weapon.State.COOLDOWN)
	_expect(_weapon.attack_buffered and _weapon.get_movement_multiplier() == 1.0, "cooldown preserves cache and restores movement")
	_tap()
	await _until(Weapon.State.WINDUP)
	_expect(_weapon.attack_id == first + 1 and not _weapon.attack_buffered, "cooldown consumes the cache once")
	var cooldown_ticks := _phase_tick(first + 1, Weapon.State.WINDUP) - _phase_tick(first, Weapon.State.COOLDOWN)
	_expect(cooldown_ticks == 8, "0.125-second cooldown rounds to the next physics tick")
	await _until(Weapon.State.COOLDOWN)
	_tap()
	_expect(not _weapon.attack_buffered, "cooldown rejects an extra short tap")
	await _until(Weapon.State.READY)
	_expect(_weapon.attacks_started == 2, "recovery clicks produce just the one additional attack")
	print("Independent 0.125-second cooldown: %d ticks" % cooldown_ticks)


func _test_hold_and_clear_input() -> void:
	await _new_fixture()
	_tap()
	await _until(Weapon.State.RECOVERY)
	_button(true)
	_expect(_weapon.attack_buffered and _weapon.attack_held, "hold and recovery cache can coexist")
	await _until(Weapon.State.WINDUP)
	_expect(_weapon.attacks_started == 2 and not _weapon.attack_buffered, "hold plus cache starts only one attack")
	await _until(Weapon.State.RECOVERY)
	await _until(Weapon.State.WINDUP)
	_expect(_weapon.attacks_started == 3, "hold repeats across completed cycles")
	var spacing := _phase_tick(3, Weapon.State.WINDUP) - _phase_tick(2, Weapon.State.WINDUP)
	_expect(spacing == 24, "continuous attacks start every 24 physics ticks")
	await _until(Weapon.State.RECOVERY)
	_button(false)
	_button(true)
	_expect(_weapon.attack_buffered and _weapon.attack_held, "focus-loss fixture has both hold and cache")
	_weapon.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_expect(not _weapon.attack_buffered and not _weapon.attack_held, "window focus loss clears hold and cache")
	await _until(Weapon.State.READY)
	_expect(_weapon.attacks_started == 3, "focus loss leaves no unrequested attack")
	_button(false)
	_tap()
	await _until(Weapon.State.RECOVERY)
	_button(true)
	_weapon.set_attack_input_enabled(false)
	_expect(not _weapon.attack_buffered and not _weapon.attack_held, "input disable clears hold and cache")
	await _until(Weapon.State.READY)
	_tap()
	await _advance(3)
	_expect(_weapon.attacks_started == 4, "disabled input cannot start attacks")
	_weapon.set_attack_input_enabled(true)
	await _advance(3)
	_expect(_weapon.attacks_started == 4, "reenabling requires a fresh press")
	print("Continuous attack start spacing at 60 Hz: %d ticks" % spacing)


func _test_overlap_and_query_capacity() -> void:
	await _new_fixture(0.0, 0.3)
	var moving := _add_target(Vector2(180, 0))
	var existing := _add_target(Vector2(50, 0))
	var added: Array[TargetDummy] = []
	for index in range(39):
		added.append(_add_target(Vector2(48 + index % 5, index % 7 - 3)))
	await _advance(2)
	_tap()
	await _until(Weapon.State.ACTIVE)
	_expect(_weapon.hit_count == 40 and existing.hit_count == 1 and moving.hit_count == 0, "40 targets hit on entry without a query cap")
	for target in added:
		_expect(target.hit_count == 1, "each dense target has exactly one hit")
	moving.position = AIM_POINT + Vector2(68, 0)
	await _advance(3)
	_expect(moving.hit_count == 1 and _weapon.hit_count == 41, "new contact in active window is hit")
	moving.position = AIM_POINT + Vector2(180, 0)
	await _advance(3)
	moving.position = AIM_POINT + Vector2(68, 0)
	await _advance(3)
	_expect(_weapon.state == Weapon.State.ACTIVE and moving.hit_count == 1, "exit and reentry within the same attack stays deduplicated")
	await _until(Weapon.State.RECOVERY)
	var late := _add_target(Vector2(50, 20))
	await _advance(3)
	_expect(late.hit_count == 0, "new overlap during recovery does not hit")
	await _until(Weapon.State.READY)
	_tap()
	await _until(Weapon.State.ACTIVE)
	_expect(moving.hit_count == 2 and moving.last_attack_id == _weapon.attack_id, "new attack can hit the same target again")
	print("Physics overlap: 40 initial targets, active entry/reentry, then fresh attack")


func _test_moving_attack_origin() -> void:
	await _new_fixture()
	var ahead := _add_target(Vector2(130, 0))
	await _advance(2)
	_key(KEY_D, true)
	_tap()
	await _until(Weapon.State.ACTIVE)
	_expect(ahead.hit_count == 0, "target is outside the shape upon active entry")
	_aim(Vector2.LEFT)
	await _advance(4)
	_key(KEY_D, false)
	_expect(ahead.hit_count == 1 and _weapon.attack_direction.dot(Vector2.RIGHT) > 0.999, "active origin translates with the player while aim stays locked")
	print("Moving active origin: one hit after input moved the player into range")


func _test_movement_and_ui() -> void:
	await _new_fixture()
	var button := Button.new()
	button.position = Vector2(8, 8)
	button.size = Vector2(120, 40)
	button.pressed.connect(func() -> void: _ui_presses += 1)
	_viewport.add_child(button)
	_move_pointer(button.get_rect().get_center())
	_tap()
	await _advance(2)
	_expect(_ui_presses == 1 and _weapon.attacks_started == 0, "GUI gets click without starting an attack")
	_key(KEY_D, true)
	await _advance(2)
	_expect_speed(280.0, "normal horizontal movement")
	_aim(Vector2.RIGHT)
	_button(true)
	await _until(Weapon.State.WINDUP)
	_expect_speed(168.0, "windup")
	_move_pointer(button.get_rect().get_center())
	_button(false)
	await _until(Weapon.State.ACTIVE)
	_expect_speed(168.0, "active")
	_expect(not _weapon.attack_held, "release over GUI clears the gameplay hold")
	await _until(Weapon.State.RECOVERY)
	_expect_speed(168.0, "recovery")
	await _until(Weapon.State.READY)
	_expect_speed(280.0, "ready after attack")
	_expect(_weapon.attacks_started == 1, "GUI release leaves no additional attack")
	_key(KEY_W, true)
	await _advance(2)
	_expect_speed(280.0, "normal diagonal movement")
	_aim(Vector2.RIGHT)
	_button(true)
	await _until(Weapon.State.WINDUP)
	for index in range(29):
		_expect_speed(168.0, "continuous diagonal attack")
		await physics_frame
	_expect(_weapon.attacks_started == 3, "continuous slowdown crosses a new attack without a free-speed tick")
	_button(false)
	_key(KEY_D, false)
	_key(KEY_W, false)
	await _advance(2)
	_expect_speed(0.0, "release all movement input")
	print("Physics movement: 280.0 px/s normal, 168.0 px/s during all attack phases, then 0 on movement release")


func _test_fractional_timing() -> void:
	await _new_fixture(0.125)
	_button(true)
	await _until(Weapon.State.WINDUP)
	var first_tick := _phase_tick(1, Weapon.State.WINDUP)
	await _advance(126)
	_button(false)
	_expect(_weapon.attacks_started == 5, "fractional phases allow five starts across four cycles")
	var fourth_interval := _phase_tick(5, Weapon.State.WINDUP) - first_tick
	_expect(fourth_interval == 126, "four 31.5-tick cycles preserve remainder")
	await _new_fixture(0.0, 0.001, 0.0, 0.0)
	var target := _add_target(Vector2(40, 0))
	await _advance(2)
	_tap()
	await _advance(3)
	_expect(_weapon.attacks_started == 1 and _weapon.state == Weapon.State.READY, "zero windup and recovery terminate correctly")
	_expect(target.hit_count == 1, "sub-tick active phase resolves existing overlaps")
	print("Time remainder: four 0.525-second cycles span %d ticks, zero-duration neighbors tested" % fourth_interval)


func _new_fixture(cooldown: float = 0.0, active: float = 0.1, windup: float = 0.1, recovery: float = 0.2) -> void:
	_dispose_fixture()
	_phases.clear()
	_hits.clear()
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(640, 480)
	get_root().add_child(_viewport)
	_player = PLAYER.instantiate() as CharacterBody2D
	_player.position = SPAWN
	_weapon = _player.get_node("WeaponController") as Weapon
	var definition := BASIC_ATTACK.duplicate()
	definition.cooldown_duration = cooldown
	definition.active_duration = active
	definition.windup_duration = windup
	definition.recovery_duration = recovery
	_weapon.attack_definition = definition
	_weapon.phase_changed.connect(_on_phase_changed)
	_weapon.hit_confirmed.connect(_on_hit)
	_viewport.add_child(_player)
	await _advance(2)
	_aim(Vector2.RIGHT)
	await _advance(2)


func _dispose_fixture() -> void:
	if is_instance_valid(_viewport):
		get_root().remove_child(_viewport)
		_viewport.queue_free()


func _add_target(offset: Vector2) -> TargetDummy:
	var target := DUMMY.instantiate() as TargetDummy
	target.position = AIM_POINT + offset
	_viewport.add_child(target)
	return target


func _aim(direction: Vector2) -> void:
	_move_pointer(AIM_POINT + direction * 110.0)


func _move_pointer(position: Vector2) -> void:
	_pointer = position
	var event := InputEventMouseMotion.new()
	event.position = _pointer
	event.global_position = _pointer
	_viewport.push_input(event, true)


func _button(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = _pointer
	event.global_position = _pointer
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	_viewport.push_input(event, true)


func _tap() -> void:
	_button(true)
	_button(false)


func _key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _advance(ticks: int) -> void:
	for index in range(ticks):
		await physics_frame


func _until(phase: int) -> void:
	for index in range(90):
		if _weapon.state == phase:
			return
		await physics_frame
	_expect(false, "timed out waiting for phase %d, current phase %d" % [phase, _weapon.state])


func _on_phase_changed(id: int, phase: int) -> void:
	_phases.append(Vector3i(id, phase, Engine.get_physics_frames()))


func _on_hit(id: int, source: Node2D, target: Node2D, direction: Vector2) -> void:
	_hits.append({"id": id, "source": source, "direction": direction, "phase": _weapon.state})
	if target is TargetDummy:
		target.record_hit(id)


func _phase_tick(id: int, phase: int) -> int:
	for entry in _phases:
		if entry.x == id and entry.y == phase:
			return entry.z
	_expect(false, "missing phase %d in attack %d" % [phase, id])
	return -1


func _contains_phase(phase: int) -> bool:
	for entry in _phases:
		if entry.y == phase:
			return true
	return false


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failure_count += 1
		push_error("M1-B: " + message)


func _expect_speed(speed: float, description: String) -> void:
	var actual := _player.get_real_velocity().length()
	_expect(absf(actual - speed) < 0.1, "%s expected %.1f px/s, measured %.1f" % [description, speed, actual])
