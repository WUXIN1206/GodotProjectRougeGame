extends SceneTree

const Context = preload("res://game/combat/damage/damage_context.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const Hurtbox = preload("res://game/actors/components/hurtbox_component.gd")
const Health = preload("res://game/actors/components/health_component.gd")
const Player = preload("res://game/actors/player/player.gd")
const Weapon = preload("res://game/build/weapons/weapon_controller.gd")
const Dummy = preload("res://tests/combat/damageable_dummy.gd")
const Zone = preload("res://tests/combat/damage_zone.gd")
const PLAYER = preload("res://game/actors/player/player.tscn")
const DUMMY = preload("res://tests/combat/damageable_dummy.tscn")
const ZONE = preload("res://tests/combat/damage_zone.tscn")
const SPAWN := Vector2(320.0, 240.0)
const POINTER := Vector2(475.0, 229.0)

var _viewport: SubViewport
var _resolver: Resolver
var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_health_and_rejections()
	await _test_death_events_and_reset()
	await _test_nonlethal_damage_preserves_actions()
	await _test_death_during_attacks()
	await _test_zone_intervals()
	_dispose_fixture()
	print("M1-C headless damage checks: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(0 if _failures == 0 else 1)


func _test_health_and_rejections() -> void:
	await _new_fixture()
	var attacker_a := _source()
	var attacker_b := _source()
	var dummy := _dummy()
	var other := _dummy()
	var health := dummy.health
	var damaged: Array[Result] = []
	health.damage_received.connect(func(result: Result) -> void: damaged.append(result))
	_expect_health(health, 100.0, "new health starts at maximum")
	for invalid_max in [0.0, -1.0, NAN, INF, -INF]:
		health.max_health = invalid_max
	_expect(health.max_health == 100.0 and health.current_health == 100.0, "invalid maximum health is ignored")
	var first := _request(attacker_a, dummy, 1, 20.0)
	var result := _resolver.resolve(first)
	_expect(result.accepted and result.resolved_damage == 20.0 and result.applied_damage == 20.0
		and result.health_before == 100.0 and result.health_after == 80.0, "fixed damage result")
	_expect_rejected(_resolver.resolve(first), &"duplicate_request")
	_expect_health(health, 80.0, "duplicate has no effect")
	_expect(_resolver.resolve(_request(attacker_a, other, 1, 20.0)).accepted, "same attack can hit a second target")
	_expect_health(other.health, 80.0, "second target is charged once")
	_expect(_resolver.resolve(_request(attacker_a, dummy, 2, 12.5)).accepted, "new attack hits without global immunity")
	_expect(_resolver.resolve(_request(attacker_b, dummy, 1, 0.75)).accepted, "same local ID from independent source")
	_expect_health(health, 66.75, "independent fractional damage is preserved")
	var caption := dummy.get_node("Caption") as Label
	var health_bar := dummy.get_node("HealthBar") as ProgressBar
	_expect(caption.text.ends_with("67 HP") and is_equal_approx(health_bar.value, 0.6675), "caption rounds up and health bar keeps the fraction")
	health.heal(2.5)
	_expect_health(health, 69.25, "fractional healing")
	health.heal(1000.0)
	_expect_health(health, 100.0, "healing clamps to max")
	for invalid in [-2.5, NAN, INF, -INF]:
		health.heal(invalid)
		_expect_rejected(_resolver.resolve(_request(attacker_a, dummy, 3, invalid)), &"invalid_damage")
	_expect_health(health, 100.0, "invalid healing and damage do not change HP")
	var no_loss := _resolver.resolve(_request(attacker_a, dummy, 3, 0.0))
	_expect(no_loss.accepted and no_loss.applied_damage == 0.0 and no_loss.overkill_damage == 0.0, "zero damage result carries no actual loss")
	_expect(damaged.size() == 3, "duplicate, zero and invalid damage have no hurt event")
	_expect_rejected(_resolver.resolve(_request(dummy, dummy, 1, 20.0)), &"self_damage")
	_expect_rejected(_resolver.resolve(_request(attacker_a, attacker_b, 4, 20.0)), &"target_ineligible")
	_expect_rejected(_resolver.resolve(_request(attacker_a, null, 4, 20.0)), &"invalid_target")
	_expect_rejected(_resolver.resolve(_request(null, dummy, 4, 20.0)), &"invalid_source")
	_expect_rejected(_resolver.resolve(_request(attacker_a, dummy, 0, 20.0)), &"invalid_attack_id")
	_expect_rejected(_resolver.resolve(_request(attacker_a, dummy, 4, 10.0, Context.DamageType.AREA_TICK)), &"target_ineligible")
	var bad_feedback := _request(attacker_a, dummy, 4, 20.0)
	bad_feedback.hit_flash_duration = INF
	_expect_rejected(_resolver.resolve(bad_feedback), &"invalid_feedback")
	_expect(_resolver.resolve(_request(attacker_a, dummy, 4, 99.6)).accepted, "near-zero fractional health remains valid")
	_expect(caption.text.ends_with("1 HP") and is_equal_approx(health_bar.value, 0.004), "positive subunit HP is displayed as 1 with the true bar ratio")
	var orphaned_request := _request(attacker_a, other, 4, 20.0)
	var expired_source_request := _request(attacker_b, dummy, 5, 20.0)
	other.queue_free()
	attacker_b.queue_free()
	await process_frame
	await process_frame
	_expect_rejected(_resolver.resolve(orphaned_request), &"invalid_target")
	_expect_rejected(_resolver.resolve(expired_source_request), &"invalid_source")
	print("HP: 100 → 80 → 67.5 → 66.75 → 69.25 → 100; caption 67, bar 0.6675")


func _test_death_events_and_reset() -> void:
	await _new_fixture()
	var attacker := _source()
	var dummy := _dummy()
	var health := dummy.health
	var hurtbox := dummy.get_node("Hurtbox") as Hurtbox
	var events: Array[String] = []
	var replayed: Array[Result] = []
	var lethal := _request(attacker, dummy, 2, 120.5)
	var first := _request(attacker, dummy, 1, 12.5)
	health.health_changed.connect(func(_current: float, _maximum: float) -> void: events.append("health"))
	health.damage_received.connect(func(event: Result) -> void:
		events.append("received")
		if event.context == first or event.context == lethal:
			replayed.append(_resolver.resolve(event.context))
		if event.killed:
			_expect(health.is_dead and health.current_health == 0.0 and not hurtbox.can_receive_hit(), "death state precedes a synchronous listener")
	)
	health.died.connect(func(_event: Result) -> void: events.append("died"))
	_resolver.damage_dealt.connect(func(_event: Result) -> void: events.append("dealt"))
	_resolver.kill_confirmed.connect(func(_event: Result) -> void: events.append("kill"))
	_expect(_resolver.resolve(first).accepted, "fractional precursor is accepted")
	_expect_health(health, 87.5, "first life before overkill")
	var result := _resolver.resolve(lethal)
	_expect(result.accepted and result.killed and result.resolved_damage == 120.5 and result.applied_damage == 87.5
		and result.overkill_damage == 33.0 and result.health_before == 87.5 and result.health_after == 0.0, "overkill result data")
	_expect(events == ["health", "received", "dealt", "health", "received", "died", "dealt", "kill"], "health, damage and kill event order")
	_expect(replayed.size() == 2 and not replayed.any(func(r: Result) -> bool: return r.accepted), "reentrant duplicate requests are rejected without events")
	_expect(dummy.hit_count == 2 and dummy.death_count == 1, "one death in life cycle")
	_expect_rejected(_resolver.resolve(_request(attacker, dummy, 3, 20.0)), &"target_dead")
	health.heal(100.0)
	_expect_health(health, 0.0, "ordinary healing does not resurrect")
	_expect(events.size() == 8, "dead target and dead healing publish no events")
	await process_frame
	_expect(not hurtbox.monitorable, "dead target area disables safely")
	events.clear()
	dummy.reset_target()
	await process_frame
	_expect(health.current_health == 100.0 and not health.is_dead and hurtbox.monitorable and hurtbox.can_receive_hit(), "explicit reset restores life and hurtbox")
	_expect(dummy.hit_count == 0 and dummy.death_count == 0 and events == ["health"], "reset only publishes health change and clears counters")
	_expect(_resolver.resolve(_request(attacker, dummy, 4, 100.0)).killed, "reset life can be killed again")
	_expect(dummy.death_count == 1 and events.count("kill") == 1, "one death and kill after reset")
	print("Overkill: 120.5 resolved, 87.5 applied, 33.0 overkill; state updates before ordered signals")


func _test_nonlethal_damage_preserves_actions() -> void:
	await _new_fixture()
	var player := _player()
	var weapon := player.get_node("WeaponController") as Weapon
	var damage_source := _source()
	var phases: Array[Vector2i] = []
	weapon.phase_changed.connect(func(_id: int, phase: int) -> void:
		phases.append(Vector2i(phase, Engine.get_physics_frames()))
	)
	_key(KEY_D, true)
	await _advance(2)
	var tested_phases := [Weapon.State.READY, Weapon.State.WINDUP, Weapon.State.ACTIVE, Weapon.State.RECOVERY]
	for index in range(tested_phases.size()):
		var phase: int = tested_phases[index]
		if phase == Weapon.State.WINDUP:
			_mouse(true, POINTER)
		for frame_index in range(30):
			if weapon.state == phase:
				break
			await physics_frame
		var speed := 280.0 if phase == Weapon.State.READY else 168.0
		_expect(weapon.state == phase and is_equal_approx(player.get_real_velocity().length(), speed),
			"before nonlethal damage in phase %d, moves at %.0f px/s" % [phase, speed])
		var attack_id := weapon.attack_id
		var remaining := weapon.state_remaining
		var result := _resolver.resolve(_request(damage_source, player, index + 1, 10.0, Context.DamageType.AREA_TICK))
		_expect(result.accepted and result.applied_damage == 10.0 and not result.killed, "each staged hit removes 10 HP")
		_expect(weapon.state == phase and weapon.attack_id == attack_id and is_equal_approx(weapon.state_remaining, remaining),
			"nonlethal damage does not change attack phase, identity or timer")
		await _advance(1)
		_expect(is_equal_approx(player.get_real_velocity().length(), speed), "nonlethal damage keeps %.0f px/s in phase %d" % [speed, phase])
	_mouse(false, POINTER)
	await _advance(16)
	_expect_health(player.health, 60.0, "four nonlethal hits")
	_expect(weapon.attacks_started == 1 and is_equal_approx(player.get_real_velocity().length(), 280.0),
		"nonlethal hits leave one completed attack and normal movement")
	_expect(phases.size() == 4 and phases[0].x == Weapon.State.WINDUP and phases[1].x == Weapon.State.ACTIVE
		and phases[2].x == Weapon.State.RECOVERY and phases[3].x == Weapon.State.READY
		and phases[1].y - phases[0].y == 6 and phases[2].y - phases[1].y == 6 and phases[3].y - phases[2].y == 12,
		"phase lengths remain 6/6/12 physics ticks despite nonlethal damage")
	_key(KEY_D, false)
	print("Nonlethal hits: 280 ready, 168 attack, 280 after; phase ticks 6/6/12; player HP 60")


func _test_death_during_attacks() -> void:
	for phase in [Weapon.State.WINDUP, Weapon.State.ACTIVE, Weapon.State.RECOVERY]:
		await _new_fixture()
		var player := _player()
		var weapon := player.get_node("WeaponController") as Weapon
		var health := player.get_node("HealthComponent") as Health
		var zone_source := _source()
		var hits: Array[int] = []
		var death_results: Array[Result] = []
		weapon.hit_confirmed.connect(func(id: int, _source_node: Node2D, _target: Node2D, _direction: Vector2) -> void: hits.append(id))
		health.died.connect(func(result: Result) -> void: death_results.append(result))
		await _advance(2)
		_key(KEY_D, true)
		_mouse(true, POINTER)
		for frame_index in range(60):
			if weapon.state == phase:
				break
			await physics_frame
		_expect(weapon.state == phase and weapon.attack_held, "lethal fixture reached phase %d" % phase)
		if phase == Weapon.State.RECOVERY:
			_mouse(false, POINTER)
			_mouse(true, POINTER)
			_expect(weapon.attack_buffered, "recovery fixture really buffers")
		var started := weapon.attacks_started
		var dead_at := player.position
		var dead_aim: Vector2 = player.aim_direction
		var lethal := _resolver.resolve(_request(zone_source, player, 1, 100.0, Context.DamageType.AREA_TICK))
		_expect(lethal.killed and death_results.size() == 1 and player.velocity == Vector2.ZERO, "lethal hit immediately stops player")
		_expect(not weapon.attack_held and not weapon.attack_buffered and weapon.state == Weapon.State.READY, "lethal hit immediately cancels phase %d and retained input" % phase)
		var new_target := _dummy()
		new_target.position = dead_at + Vector2(56.0, -11.0)
		_mouse(false, POINTER)
		_mouse(true, POINTER - Vector2(320.0, 0.0))
		await _advance(32)
		_mouse(false, POINTER)
		_key(KEY_D, false)
		_expect(player.position.is_equal_approx(dead_at) and player.aim_direction.is_equal_approx(dead_aim), "dead player ignores movement and aim")
		_expect(weapon.attacks_started == started and hits.is_empty() and new_target.hit_count == 0, "no hit or new attack after lethal phase %d" % phase)
		_expect_rejected(_resolver.resolve(_request(zone_source, player, 2, 50.0, Context.DamageType.AREA_TICK)), &"target_dead")
	print("Lethal controlled damage cancels WINDUP, ACTIVE, and RECOVERY immediately")


func _test_zone_intervals() -> void:
	await _new_fixture()
	var player := _player()
	var health := player.get_node("HealthComponent") as Health
	var extra := (player.get_node("Hurtbox") as Hurtbox).duplicate() as Hurtbox
	extra.name = "ExtraHurtbox"
	player.add_child(extra)
	var zone_a := _zone(Vector2(425.0, 240.0))
	var zone_b := _zone(Vector2(520.0, 240.0))
	var ticks_a: Array[int] = []
	var ticks_b: Array[int] = []
	var health_history: Array[float] = []
	_resolver.damage_dealt.connect(func(result: Result) -> void:
		if result.context.source == zone_a:
			ticks_a.append(Engine.get_physics_frames())
		elif result.context.source == zone_b:
			ticks_b.append(Engine.get_physics_frames())
		health_history.append(result.health_after)
	)
	await _advance(3)
	_expect_health(health, 100.0, "outside both zones")
	_key(KEY_D, true)
	for frame_index in range(20):
		if not ticks_a.is_empty():
			break
		await physics_frame
	_key(KEY_D, false)
	_expect(ticks_a.size() == 1 and ticks_b.is_empty(), "first confirmed overlap causes one tick despite duplicate hurtboxes")
	_expect(zone_a.get_overlapping_areas().size() == 2, "two actual hurtbox overlaps feed the same first tick")
	_expect_health(health, 90.0, "zone entry immediately costs 10")
	_key(KEY_A, true)
	await _advance(8)
	_key(KEY_A, false)
	await _advance(3)
	_expect(ticks_a.size() == 1, "no damage when leaving A")
	_key(KEY_D, true)
	await _advance(9)
	_key(KEY_D, false)
	_expect(ticks_a.size() == 1, "quick reentry keeps original source cooldown")
	await _advance(17)
	_expect(ticks_a.size() == 2 and ticks_a[1] - ticks_a[0] == 30, "same source waits 30 ticks at 60 Hz")
	_key(KEY_D, true)
	await _advance(30)
	_key(KEY_D, false)
	_expect(not ticks_b.is_empty(), "moving into overlapping B causes independent damage")
	_expect(ticks_a.size() >= 3 and not ticks_b.is_empty() and ticks_b[0] > ticks_a[1] and ticks_b[0] < ticks_a[2], "B can hit before A's cooldown finishes")
	await _advance(32)
	_expect(ticks_b.size() >= 2 and ticks_b[1] - ticks_b[0] == 30, "second zone has its own 30-tick interval")
	_key(KEY_A, true)
	await _advance(37)
	_key(KEY_A, false)
	var after_leaving := health.current_health
	await _advance(35)
	_expect_health(health, after_leaving, "staying outside past a full interval causes no periodic damage")
	_key(KEY_D, true)
	await _advance(37)
	_key(KEY_D, false)
	for frame_index in range(210):
		if health.is_dead:
			break
		await physics_frame
	_expect(health.is_dead and health.current_health == 0.0 and health_history.size() == 10, "two sources can kill the real player in 10 applied ticks")
	await _advance(35)
	_expect(health_history.size() == 10, "dead player takes no further periodic damage")
	print("Zone ticks: A %s vs B %s, HP %s" % [ticks_a, ticks_b, health_history])


func _new_fixture() -> void:
	_dispose_fixture()
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(720, 480)
	root.add_child(_viewport)
	_resolver = Resolver.new()
	_viewport.add_child(_resolver)
	await physics_frame


func _dispose_fixture() -> void:
	if is_instance_valid(_viewport):
		root.remove_child(_viewport)
		_viewport.queue_free()


func _source() -> Node2D:
	var source := Node2D.new()
	_viewport.add_child(source)
	return source


func _dummy() -> Dummy:
	var dummy := DUMMY.instantiate() as Dummy
	_viewport.add_child(dummy)
	return dummy


func _player() -> Player:
	var player := PLAYER.instantiate() as Player
	player.position = SPAWN
	_viewport.add_child(player)
	return player


func _zone(position: Vector2) -> Zone:
	var zone := ZONE.instantiate() as Zone
	zone.position = position
	_viewport.add_child(zone)
	zone.configure(_resolver)
	return zone


func _request(source: Node2D, target: Node2D, attack_id: int, damage: float,
		damage_type: Context.DamageType = Context.DamageType.MELEE) -> Context:
	var context := Context.new()
	context.source = source
	context.source_id = source.get_instance_id() if source != null else 0
	context.target = target
	context.attack_id = attack_id
	context.base_damage = damage
	context.damage_type = damage_type
	return context


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _mouse(pressed: bool, position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.global_position = position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	_viewport.push_input(event, true)


func _advance(frames: int) -> void:
	for frame_index in range(frames):
		await physics_frame


func _expect_health(health: Health, value: float, description: String) -> void:
	_expect(is_equal_approx(health.current_health, value), "%s: expected %.2f, received %.2f" % [description, value, health.current_health])


func _expect_rejected(result: Result, reason: StringName) -> void:
	if result == null:
		_expect(false, "missing result for expected rejection %s" % reason)
		return
	_expect(not result.accepted and result.rejection_reason == reason and result.applied_damage == 0.0
		and result.overkill_damage == 0.0, "expected rejection %s, received %s" % [reason, result.rejection_reason])


func _expect(condition: bool, description: String) -> void:
	if not condition:
		_failures += 1
		push_error("M1-C: " + description)
