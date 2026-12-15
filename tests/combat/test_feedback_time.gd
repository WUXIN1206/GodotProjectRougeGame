extends SceneTree

# Headless logic fixtures. Await boundaries just before the next physics step.
# Deliberate stops exercise combinations that the prototype sword cannot trigger.
const ROOM = preload("res://game/world/rooms/prototype_room.tscn")
const Room = preload("res://game/world/rooms/prototype_room.gd")
const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")
const Player = preload("res://game/actors/player/player.gd")
const Weapon = preload("res://game/build/weapons/weapon_controller.gd")
const Enemy = preload("res://game/actors/enemies/enemy_controller.gd")
const Zone = preload("res://tests/combat/damage_zone.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const STEP := 1.0 / 60.0
const STOP := 0.035
const LEFT := Vector2(427, 313)
const RIGHT := Vector2(760, 313)

var _view: SubViewport
var _room: Room
var _clock: Clock
var _player: Player
var _weapon: Weapon
var _zone: Zone
var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(Engine.physics_ticks_per_second == 60, "project timing at 60 Hz")
	await _test_limits()
	await _test_movement()
	await _test_dash_and_cooldowns()
	await _test_enemy_and_periodic_sources()
	await _test_input()
	await _test_lifecycle()
	await _test_sword()
	await _test_simultaneous_attacks()
	var baseline := await _test_enemy_death(false)
	var stopped := await _test_enemy_death(true)
	_check(stopped == baseline, "death release step matches baseline")
	_view.queue_free()
	await process_frame
	# Allow the real-time audio thread to release its final voices under --fixed-fps.
	OS.delay_msec(100)
	await process_frame
	print("M1-F combat time: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _test_limits() -> void:
	await _setup()
	for duration: float in [0.0, -1.0, NAN, INF]:
		_clock.request_stop(duration)
	await _ticks(1)
	_check(_clock.freeze_count == 0, "invalid stop durations rejected")
	var start := _clock.simulation_step
	_clock.request_stop(0.020)
	_clock.request_stop(STOP)
	_clock.request_stop(0.010)
	_check(not _clock.is_hit_stopped, "request does not interrupt the current batch")
	await _ticks(1)
	_clock.request_stop(1.0)
	await _ticks(2)
	_check(_clock.last_request == STOP and _clock.last_skipped_steps == 2
		and _clock.simulation_step == start + 1, "max merge, no extension while frozen")
	_clock.request_stop(1.0)
	await _ticks(5)
	_check(_clock.last_request == 0.080 and _clock.last_skipped_steps == 4
		and _clock.simulation_step == start + 2, "stop cap floors to four whole ticks")
	_clock.request_stop(STOP)
	await _ticks(1)
	_mouse(true)
	_clock.enabled = false
	_check(_weapon.attack_id == 0, "no early simulation of held attack on disable")
	await _ticks(1)
	_mouse(false)
	_check(not _clock.is_hit_stopped and _clock.simulation_step == start + 3
		and _weapon.attack_id == 1, "disable resumes once at next boundary, keeps legal press")


func _test_movement() -> void:
	await _setup()
	_room._spawn_contact_enemy()
	var enemy := _room.get_node("Enemies/MeleeChaser1") as Enemy
	_move(true)
	await _ticks(3)
	_check(enemy.state == Enemy.State.CHASE and _player.actual_speed > 279.0, "moving actors")
	var p := _player.position
	var e := enemy.position
	await _freeze("chase", enemy)
	_check(absf(_player.position.distance_to(p) - 280.0 * STEP) < 0.01
		and absf(enemy.position.distance_to(e) - 180.0 * STEP) < 0.01, "single step of travel on resume")
	_clock.request_stop(STOP)
	await _ticks(1)
	p = _player.position
	_move(false)
	await _ticks(2)
	_check(_player.position == p and _player.actual_speed == 0.0, "movement release while frozen")


func _test_dash_and_cooldowns() -> void:
	await _setup(0.30)
	var dash := _player.dash
	_mouse(true, RIGHT)
	_mouse(false, RIGHT)
	await _ticks(2)
	await _freeze("player windup")
	_check(is_equal_approx(_weapon.state_remaining, 0.10 - 2 * STEP), "windup resumes one step")
	_shift()
	await _ticks(4)
	var start := _clock.simulation_step - 3
	var x := _player.position.x
	_check(dash.is_dashing and _weapon.state == Weapon.State.COOLDOWN, "windup cancelled, cooldown running")
	await _freeze("dash + immunity + weapon cooldown")
	_check(absf(_player.position.x - x - 1000.0 * STEP) < 0.01
		and is_equal_approx(dash.dash_remaining, 0.15 - 4 * STEP)
		and is_equal_approx(dash.immunity_remaining, 0.12 - 4 * STEP)
		and is_equal_approx(_weapon.state_remaining, 0.30 - 4 * STEP), "dash clocks resume without catch-up")
	_clock.request_stop(STOP)
	await _ticks(1)
	_mouse(true)
	await _ticks(4)
	_check(dash.immunity_remaining > 0.0 and not _weapon.attack_held and not _weapon.attack_buffered,
		"immune through +7 and no new hold during frozen dash")
	_mouse(false)
	await _ticks(1)
	_check(dash.is_dashing and dash.immunity_remaining == 0.0, "exposed at +8")
	await _ticks(1)
	_check(not dash.is_dashing and absf(dash.last_distance - 150.0) < 0.01
		and dash.recharge_remaining == 0.8, "action ends at +9 with normal distance")
	await _freeze("recharge")
	_check(is_equal_approx(dash.recharge_remaining, 0.8 - STEP), "restored recharge delta")
	await _ticks(8)
	_check(_weapon.state == Weapon.State.READY and _weapon.attack_id == 1, "weapon ready at +18")
	await _ticks(38)
	_check(dash.current_charges == 0 and _clock.simulation_step == start + 56, "charge pending at +56")
	await _ticks(1)
	_check(dash.current_charges == 1, "charged at +57")


func _test_enemy_and_periodic_sources() -> void:
	await _setup()
	# Place sources before first contact. Dash against the enemy and stay in the zone.
	_zone.position = _player.position
	var enemy := _spawn(40, true)
	var attempts: Dictionary = {}
	var record := func(result: Result) -> void:
		var kind := result.context.damage_type
		if not attempts.has(kind):
			attempts[kind] = []
		attempts[kind].append(_clock.simulation_step)
	_room._resolver.damage_dealt.connect(record)
	_room._resolver.damage_blocked.connect(record)
	_mouse(false, RIGHT)
	_shift()
	await _ticks(5)
	_check(_player.dash.movement_blocked and _room.blocked_count == 2
		and _player.health.current_health == 100.0 and _clock.freeze_count == 0,
		"dash blocks first AREA_TICK and CONTACT without hit stop")
	var phase := enemy.phase_remaining
	var contact := enemy._contact._remaining
	var zone := _zone_remaining()
	await _freeze("enemy windup + contact + zone", enemy)
	_check(is_equal_approx(enemy.phase_remaining, phase - STEP)
		and is_equal_approx(enemy._contact._remaining, contact - STEP)
		and is_equal_approx(_zone_remaining(), zone - STEP), "windup and source clocks use normal delta")
	await _ticks(28)
	_check(enemy.state == Enemy.State.RECOVERY and _clock.freeze_count == 1,
		"enemy melee and area tick add no freeze")
	phase = enemy.phase_remaining
	await _freeze("enemy recovery", enemy)
	_check(is_equal_approx(enemy.phase_remaining, phase - STEP), "enemy recovery resumes one step")
	await _ticks(15)
	_check(_player.health.current_health == 67.0 and _clock.freeze_count == 2, "15 + 10 + 8, no catch-up")
	for kind: int in [Context.DamageType.AREA_TICK, Context.DamageType.CONTACT]:
		var samples: Array = attempts.get(kind, [])
		var gap := 30 if kind == Context.DamageType.AREA_TICK else 45
		_check(samples.size() == 2 and samples[1] - samples[0] == gap, "interval of %d simulated ticks" % gap)
	print("Sim steps by damage type (initial blocks included) ", attempts)
	await _ticks(14)
	var cooldown := enemy.cooldown_remaining
	await _freeze("enemy cooldown", enemy)
	_check(cooldown > 0 and is_equal_approx(enemy.cooldown_remaining, cooldown - STEP), "enemy cooldown resumes")
	await _ticks(53)
	var melee: Array = attempts.get(Context.DamageType.MELEE, [])
	_check(melee.size() == 2 and melee[1] - melee[0] == 90, "same 90-tick enemy cycle")


func _test_input() -> void:
	await _setup()
	_clock.request_stop(STOP)
	await _ticks(1)
	var toggle := _room.get_node("%ShowEnemyRanges") as CheckButton
	var point := toggle.get_global_rect().get_center()
	_mouse(true, point)
	_mouse(false, point)
	await _ticks(2)
	_check(toggle.button_pressed and _weapon.attack_id == 0, "UI click handled while frozen")
	for mode in ["focus", "disable"]:
		_clock.request_stop(STOP)
		await _ticks(1)
		_mouse(true)
		_shift()
		if mode == "focus":
			_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
		else:
			_player.set_gameplay_input_enabled(false)
			_player.set_gameplay_input_enabled(true)
		await _ticks(2)
		_check(_weapon.attack_id == 0 and not _weapon.attack_held and _player.dash.dash_instance_id == 0,
			"%s clears pending attack and Shift" % mode)
		_mouse(false)
	_clock.request_stop(STOP)
	await _ticks(1)
	_mouse(true, RIGHT)
	_shift()
	await _ticks(1)
	_check(not _player.dash.is_dashing and _weapon.attack_id == 0, "no actions during freeze")
	await _ticks(1)
	_check(_player.dash.is_dashing and not _weapon.attack_held, "legal simultaneous Shift wins on resume")
	_mouse(false)
	await _ticks(12)
	_check(_weapon.attack_id == 0, "losing press never queued")

	await _setup()
	_mouse(true, RIGHT)
	await _ticks(7)
	_clock.request_stop(STOP)
	await _ticks(1)
	_shift(true)
	_mouse(false)
	_check(not _weapon.attack_held and not _player._dash_requested, "release and reject ACTIVE Shift immediately")
	await _ticks(7)
	_check(_weapon.state == Weapon.State.RECOVERY and _player.dash.dash_instance_id == 0,
		"holding rejected Shift cannot defer it to recovery")
	_shift(false)
	var recovery := _weapon.state_remaining
	_clock.request_stop(STOP)
	await _ticks(1)
	for i in 3:
		_mouse(true, RIGHT)
		_mouse(false, RIGHT)
	await _ticks(1)
	_check(_weapon.attack_buffered and _weapon.state_remaining == recovery, "single buffer in frozen recovery")
	await _ticks(1)
	_check(is_equal_approx(_weapon.state_remaining, recovery - STEP), "recovery resumes by one step")
	await _ticks(40)
	_check(_weapon.attack_id == 2 and _weapon.state == Weapon.State.READY and _clock.freeze_count == 2,
		"three taps give one follow-up, no stop from counters")


func _test_lifecycle() -> void:
	for death: bool in [false, true]:
		await _setup()
		var enemy := _spawn(60)
		_clock.request_stop(STOP)
		await _ticks(1)
		_mouse(true)
		_shift()
		var step := _clock.simulation_step
		if death:
			# An independent lethal request tests the higher-priority forced stop.
			var request := Context.new()
			request.source = enemy
			request.source_id = enemy.get_instance_id()
			request.target = _player
			request.attack_id = 1
			request.base_damage = 100
			_check(_room._resolver.resolve(request).killed and _room._death_panel.visible,
				"forced death exposes restart UI immediately")
			await _ticks(3)
			_check(_clock.simulation_step == step and not enemy.is_physics_processing(), "no post-death steps")
		else:
			_view.remove_child(_room)
		_check(_clock.ended and not _clock.is_hit_stopped and not _weapon.attack_held
			and not _weapon.attack_buffered and not _player._dash_requested, "shutdown wins, death=%s" % death)
		if not death:
			_room.queue_free()
	await _setup()
	_check(_clock.freeze_count == 0 and not _clock.ended and _weapon.attack_id == 0
		and _player.dash.dash_instance_id == 0, "new room starts clean")


func _test_sword() -> void:
	for enabled: bool in [false, true]:
		await _setup()
		_clock.enabled = enabled
		_mouse(true)
		await _ticks(7)
		_check(_room.damage_dealt == 40.0 and _room.damage_trace.size() == 2 and not _clock.is_hit_stopped,
			"two dummies resolved before any freeze")
		if enabled:
			await _freeze("player ACTIVE", null, true)
			_check(is_equal_approx(_weapon.state_remaining, 0.1 - STEP)
				and is_equal_approx(_clock.last_request, STOP), "sword requests 35 ms, ACTIVE resumes normally")
			print("Sword stop request %.3f s, skipped %d, wall %.3f ms (fixed-fps runs are accelerated)" % [
				_clock.last_request, _clock.last_skipped_steps, _clock.last_elapsed_ms,
			])
		await _ticks(17 if enabled else 18)
		_mouse(false)
		_check(_weapon.attack_id == 2 and _weapon.state == Weapon.State.WINDUP
			and _clock.freeze_count == int(enabled), "legal hold, one stop per landed attack if enabled")
		var starts := _room.attack_trace.filter(func(entry: Dictionary) -> bool: return entry.get("phase") == "WINDUP")
		if starts.size() == 2:
			var ticks := int(starts[1].physics_frame) - int(starts[0].physics_frame)
			var sim := int(starts[1].simulation_step) - int(starts[0].simulation_step)
			print("Held sword, enabled=%s: %d physics ticks, %d simulated ticks" % [enabled, ticks, sim])
			_check(sim == 24 and ticks == (26 if enabled else 24), "attack cycle remains 0.40 simulated seconds")
		else:
			_check(false, "two windups recorded")

	# Delay the second target's overlap until after the first stop.
	await _setup()
	var dummy := _room.get_node("DamageableTargets/DummyB") as Node2D
	var home := dummy.position
	dummy.position.x -= 180.0
	_mouse(true)
	_mouse(false)
	await _ticks(10)
	_check(_room.damage_dealt == 20.0 and _clock.freeze_count == 1,
		"only first dummy in reach until resume")
	dummy.position = home
	await _ticks(15)
	_check(_room.damage_dealt == 40.0 and _weapon.attack_id == 1 and _clock.freeze_count == 1,
		"late overlap in same ACTIVE gets damage, no second stop")
	var feedback := _room.feedback
	_check(feedback.audio.counts.get(2, 0) == 1 and feedback.shake.request_count == 1
		and feedback.effects.spawn_counts.impacts == 16, "late hit adds particles but no sound or shake replay")


func _test_simultaneous_attacks() -> void:
	await _setup()
	var enemy := _spawn(60)
	await _ticks(21)
	_mouse(true)
	_mouse(false)
	await _ticks(7)
	_check(_weapon.state == Weapon.State.ACTIVE and enemy.state == Enemy.State.ACTIVE
		and _room.damage_dealt == 40.0 and _player.health.current_health == 85.0,
		"two outgoing hits and enemy strike on the same step")
	var batch := _room.damage_trace
	_check(batch.size() == 3 and batch[0].physics_frame == batch[2].physics_frame
		and batch[0].source_id != batch[2].source_id and batch[0].id == batch[2].id, "independent source IDs")
	_check(_room.feedback.shake.request_count == 2 and _room.feedback.effects.spawn_counts.slashes == 2
		and _room.feedback.effects.spawn_counts.numbers == 3, "both sources retain independent feedback")
	await _freeze("simultaneous ACTIVE", enemy, true)
	_check(is_equal_approx(enemy.phase_remaining, 0.10 - STEP) and _clock.freeze_count == 1,
		"enemy ACTIVE resumes one step without extra stop")


func _test_enemy_death(enabled: bool) -> int:
	await _setup()
	_clock.enabled = enabled
	var enemy := _spawn(60)
	_mouse(true, RIGHT)
	await _ticks(59 if enabled else 55)
	_mouse(false, RIGHT)
	_check(enemy.health.is_dead and _room.enemy_kills == 1 and _clock.freeze_count == int(enabled) * 2,
		"third hit kills enemy before third hit stop")
	var death_step := _clock.simulation_step
	var remaining := enemy._death_timer.time_left
	if enabled:
		await _freeze("enemy death", enemy, true)
	else:
		await _ticks(1)
	print("Death, enabled=%s: %.6f -> %.6f" % [enabled, remaining, enemy._death_timer.time_left])
	_check(remaining > 0.0 and is_equal_approx(enemy._death_timer.time_left, remaining - STEP),
		"death timer resumes with one step")
	await _ticks(8)
	var visuals := enemy.get_node("Visuals") as Node2D
	_check(visuals.modulate.a > 0.25 and visuals.modulate.a < 0.8
		and is_equal_approx(visuals.scale.x, lerpf(0.85, 1.0, visuals.modulate.a))
		and enemy.scale == Vector2.ONE and enemy._body_shape.disabled and enemy._hurtbox_shape.disabled,
		"only visuals fade and shrink, no restored collision")
	_check(_room.feedback.effects.spawn_counts.deaths == 12 and _room.feedback.audio.counts.get(8, 0) == 1,
		"one death, one burst and cue")
	for i in 20:
		if not is_instance_valid(enemy):
			break
		await _ticks(1)
	var age := _clock.simulation_step - death_step
	print("Death to release: %d simulated ticks after lethal sample" % age)
	_check(not is_instance_valid(enemy) and absi(age - 18) <= 1 and _clock.freeze_count == int(enabled) * 3,
		"0.30 s lifetime within one tick, no extra kill stop")
	return age


func _freeze(label: String, enemy: Enemy = null, natural: bool = false) -> void:
	var before := _snapshot(enemy)
	if not natural:
		_clock.request_stop(STOP)
	for i in 2:
		await _ticks(1)
		_check(_clock.is_hit_stopped and _snapshot(enemy) == before, "%s frozen step %d" % [label, i + 1])
	var frozen := _snapshot(enemy)
	await _ticks(1)
	_check(not _clock.is_hit_stopped and _clock.last_skipped_steps == 2
		and _clock.simulation_step == before.step + 1 and is_equal_approx(_clock.simulation_time, before.time + STEP),
		"%s resumes after 2 steps" % label)
	print(label, " before/frozen/resumed ", before, " / ", frozen, " / ", _snapshot(enemy))


func _snapshot(enemy: Enemy) -> Dictionary:
	var state := {
		"step": _clock.simulation_step, "time": _clock.simulation_time, "p": _player.position,
		"hp": _player.health.current_health, "hits": _room.damage_trace.size(), "blocks": _room.blocked_count,
	}
	if _weapon.state != Weapon.State.READY:
		state[_weapon.get_state_name()] = _weapon.state_remaining
	var dash := _player.dash
	if dash.is_dashing:
		state.dash = dash.dash_remaining
		state.immune = dash.immunity_remaining
	if dash.recharge_remaining > 0.0:
		state.charge = dash.recharge_remaining
	if _zone_remaining() > 0.0:
		state.zone = _zone_remaining()
	if enemy != null:
		state.e = enemy.position
		state.enemy_phase = enemy.phase_remaining
		state.warning = enemy._attack.windup_progress
		state.enemy_cooldown = enemy.cooldown_remaining
		state.contact = enemy._contact._remaining
		state.death = enemy._death_timer.time_left
	return state


func _zone_remaining() -> float:
	var next: Dictionary = _zone._next_tick.get(_player.get_instance_id(), {})
	return float(next.get("due", _zone._clock)) - _zone._clock


func _setup(cooldown: float = 0.0) -> void:
	if is_instance_valid(_view):
		_view.queue_free()
		await process_frame
	_view = SubViewport.new()
	_view.world_2d = World2D.new()
	_view.size = Vector2i(1152, 648)
	root.add_child(_view)
	_room = ROOM.instantiate() as Room
	_player = _room.get_node("Player") as Player
	_weapon = _player.get_node("WeaponController") as Weapon
	_zone = _room.get_node("DamageZones/ZoneA") as Zone
	if cooldown > 0.0:
		_weapon.attack_definition = _weapon.attack_definition.duplicate()
		_weapon.attack_definition.cooldown_duration = cooldown
	_view.add_child(_room)
	_clock = _room.combat_time
	await _ticks(3)


func _spawn(distance: float, contact: bool = false) -> Enemy:
	var definition := Room.CONTACT_ENEMY if contact else Room.STANDARD_ENEMY
	_room._replace_enemies([_player.position + Vector2.RIGHT * distance], definition)
	return _room.get_node("Enemies/MeleeChaser1") as Enemy


func _mouse(pressed: bool, point: Vector2 = LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = pressed
	_view.push_input(event, true)


func _move(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_D
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _shift(pressed: Variant = null) -> void:
	for down: bool in [true, false] if pressed == null else [pressed]:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_SHIFT
		event.pressed = down
		_view.push_input(event, true)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(ok: bool, message: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("M1-F combat time: " + message)
