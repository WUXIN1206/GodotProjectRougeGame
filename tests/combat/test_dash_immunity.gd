extends SceneTree

const PLAYER = preload("res://game/actors/player/player.tscn")
const ENEMY = preload("res://game/actors/enemies/melee_chaser/melee_chaser.tscn")
const CONTACT_VARIANT = preload("res://content/enemies/prototype_melee_chaser/contact_variant.tres")
const ZONE = preload("res://tests/combat/damage_zone.tscn")
const Player = preload("res://game/actors/player/player.gd")
const Enemy = preload("res://game/actors/enemies/enemy_controller.gd")
const Zone = preload("res://tests/combat/damage_zone.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const SPAWN := Vector2(320, 240)

var _view: SubViewport
var _player: Player
var _resolver: Resolver
var _blocks: Array[Result] = []
var _hits: Array[Result] = []
var _ticks_by_source: Dictionary[int, Array] = {}
var _passes: int = 0
var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_event_contract()
	for offset in [0, 7, 8]:
		await _test_melee_boundary(offset)
	await _test_melee(false)
	await _test_melee(true)
	await _test_contact()
	await _test_zones()
	_view.queue_free()
	print("M1-E immunity: %d passed, %d failed" % [_passes, _failures])
	quit(0 if _failures == 0 else 1)


func _test_event_contract() -> void:
	await _setup()
	var a := _enemy(-60)
	var b := _enemy(60)
	var immunity := _player.immunity
	immunity.set_source(&"first", [Context.DamageType.MELEE], 0.12)
	immunity.set_source(&"second", [Context.DamageType.MELEE, Context.DamageType.CONTACT], 0.25)
	immunity.remove_source(&"first")
	_expect(immunity.remaining_for(&"first") == 0.0 and immunity.remaining_for(&"second") == 0.25
		and immunity.is_immune(Context.DamageType.MELEE) and not immunity.is_immune(Context.DamageType.AREA_TICK),
		"removing a source preserves other sources and their type filters")
	var events: Array[String] = []
	var replays: Array[StringName] = []
	_player.health.health_changed.connect(func(_hp: float, _max: float) -> void: events.append("health"))
	_player.health.damage_received.connect(func(_result: Result) -> void: events.append("hurt"))
	_player.health.died.connect(func(_result: Result) -> void: events.append("died"))
	_resolver.damage_dealt.connect(func(_result: Result) -> void: events.append("dealt"))
	_resolver.kill_confirmed.connect(func(_result: Result) -> void: events.append("kill"))
	_resolver.damage_blocked.connect(func(result: Result) -> void:
		replays.append(_resolver.resolve(result.context).rejection_reason)
	)
	var request := _request(a, 1)
	request.base_damage = NAN
	_expect(_resolver.resolve(request).rejection_reason == &"invalid_damage" and _blocks.is_empty(),
		"invalid request is not counted and does not spend the legal ID")
	request.base_damage = 150.0
	var blocked := _resolver.resolve(request)
	_expect(not blocked.accepted and blocked.rejection_reason == &"invulnerable"
		and blocked.resolved_damage == 150.0 and blocked.applied_damage == 0.0 and blocked.overkill_damage == 0.0
		and blocked.health_before == 100.0 and blocked.health_after == 100.0 and not blocked.killed,
		"blocked lethal request preserves resolved damage with no loss, overkill or kill")
	_expect(_resolver.resolve(request).rejection_reason == &"duplicate_request"
		and _blocks.size() == 1 and replays == [&"duplicate_request"], "deduplication precedes blocked listeners")
	_expect(_resolver.resolve(_request(b, 1)).rejection_reason == &"invulnerable"
		and _blocks.size() == 2 and immunity.remaining_for(&"second") == 0.25, "distinct enemy, same ID, no refresh")
	_expect(events.is_empty() and _player.get_node("HitFlash").is_stopped(), "no normal event or hit flash for blocks")
	immunity.remove_source(&"second")
	_expect(_resolver.resolve(request).rejection_reason == &"duplicate_request" and _blocks.size() == 2,
		"blocked ID remains spent after immunity expires")
	_expect(_resolver.resolve(_request(a, 2)).health_after == 85.0
		and _resolver.resolve(_request(b, 2)).health_after == 70.0, "no invulnerability after normal damage")
	_expect(events == ["health", "hurt", "dealt", "health", "hurt", "dealt"], "ordinary events unchanged")
	immunity.set_source(&"third", [Context.DamageType.CONTACT], 0.2)
	var lethal := _request(a, 3)
	lethal.base_damage = 70.0
	_expect(_resolver.resolve(lethal).killed and immunity.remaining_for(&"third") == 0.0, "death clears other grants")
	_expect(events.count("died") == 1 and events.count("kill") == 1 and _blocks.size() == 2,
		"one death and kill from real damage only")
	var source_id := b.get_instance_id()
	b.queue_free()
	await _ticks(2)
	_expect(not _resolver._last_attack_by_source.has(source_id), "released source retains no channel history")
	var target_id := _player.get_instance_id()
	_player.queue_free()
	await _ticks(2)
	_expect(not _resolver._observed_entities.has(target_id)
		and _resolver._last_attack_by_source.get(a.get_instance_id(), {}).is_empty(), "released target leaves no watch or ID")
	print("Resolver: 2 blocks, replays %s, HP 100 -> 85 -> 70 -> 0, events %s" % [replays, events])


func _test_melee_boundary(offset: int) -> void:
	await _setup()
	var enemy := _enemy(-60)
	enemy.configure(_player, _resolver)
	await _ticks(27 - offset)
	_dash(Vector2.LEFT)
	await _ticks(offset + 1)
	var elapsed := _player.dash.dash_elapsed
	_expect(enemy.state == Enemy.State.ACTIVE and _player.dash.is_dashing
		and is_equal_approx(elapsed, float(offset) / 60.0), "sample enemy entry at dash tick %d" % offset)
	var blocked := offset < 8
	_expect(_blocks.size() == int(blocked) and _hits.size() == int(not blocked)
		and _player.health.current_health == (100.0 if blocked else 85.0)
		and _player.get_node("HitFlash").is_stopped() == blocked, "HP, flash and signals at tick %d" % offset)
	print("Melee entry t=%.6f (+%d ticks): frame %s, blocks=%d, hits=%d, HP=%.0f" % [
		elapsed, offset, _frames(enemy), _blocks.size(), _hits.size(), _player.health.current_health,
	])


func _test_melee(late_entry: bool) -> void:
	await _setup()
	var enemy := _enemy(-60)
	enemy.configure(_player, _resolver)
	await _ticks(1)
	_expect(enemy.state == Enemy.State.WINDUP, "melee fixture reached WINDUP")
	await _ticks(20)
	# The fixture moves only the source to force an overlap change in a six-tick ACTIVE.
	if late_entry:
		enemy.position.y += 160.0
	_dash(Vector2.LEFT)
	await _ticks(7)
	_expect(enemy.state == Enemy.State.ACTIVE and _player.dash.immunity_remaining > 0.0,
		"first ACTIVE sample falls inside the dash immunity window")
	if late_entry:
		_expect(_blocks.is_empty() and _hits.is_empty(), "no geometric hit, no opportunity spent")
	else:
		_expect(_blocks.size() == 1 and _blocks[0].resolved_damage == 15.0 and _hits.is_empty()
			and _player.health.current_health == 100.0 and _player.dash.movement_blocked,
			"real melee hit blocked while stopped against enemy")
		enemy.position.y += 160.0
	await _ticks(2)
	_expect(_player.dash.is_dashing and _player.dash.immunity_remaining == 0.0
		and enemy.state == Enemy.State.ACTIVE, "ACTIVE extends beyond immunity")
	enemy.position = _player.position + Vector2(-60, 0)
	await _ticks(3)
	if late_entry:
		_expect(_blocks.is_empty() and _hits.size() == 1 and _hits[0].context.attack_id == 1
			and _player.health.current_health == 85.0, "late first overlap still hits once in the original ACTIVE")
	else:
		_expect(_blocks.size() == 1 and _hits.is_empty() and _player.health.current_health == 100.0,
			"reentering the blocked attack after expiry never applies damage")
		await _ticks(90)
		_expect(_hits.size() == 1 and _hits[0].context.attack_id == 2 and _player.health.current_health == 85.0,
			"next enemy attack applies 15 HP")
	print("Melee late entry=%s: frames %s, blocked=%d, dealt=%d, HP=%.0f" % [
		late_entry, _frames(enemy), _blocks.size(), _hits.size(), _player.health.current_health,
	])


func _test_contact() -> void:
	await _setup()
	var a := _enemy(-32, true)
	var b := _enemy(32, true)
	for enemy: Enemy in [a, b]:
		enemy.configure(_player, _resolver)
		# Isolate the actual contact components from unrelated melee attacks.
		enemy.set_physics_process(false)
	_dash(Vector2.LEFT)
	await _ticks(4)
	_expect(_blocks.size() == 2 and _blocks[0].resolved_damage == 8.0 and _blocks[1].resolved_damage == 8.0
		and _player.health.current_health == 100.0, "two enemy contact sources independently blocked")
	b.position.x += 100.0
	await _ticks(4)
	_expect(b.get_node("ContactDamage").get_overlapping_areas().is_empty(), "physical contact ended")
	b.position.x -= 100.0
	await _ticks(20)
	_expect(not b.get_node("ContactDamage").get_overlapping_areas().is_empty()
		and _blocks.size() == 2 and _hits.is_empty(), "reentry and expiry do not repeat early ticks")
	await _ticks(25)
	for enemy: Enemy in [a, b]:
		var frames := _frames(enemy)
		_expect(frames.size() == 2 and frames[1] - frames[0] == 45, "contact resumes after exactly 45 ticks")
	_expect(_blocks.size() == 2 and _hits.size() == 2 and _player.health.current_health == 84.0,
		"no catch-up damage from either source")
	print("Contact frames %s / %s, blocked=%d, dealt=%d, HP=%.0f" % [
		_frames(a), _frames(b), _blocks.size(), _hits.size(), _player.health.current_health,
	])


func _test_zones() -> void:
	await _setup()
	var a := _zone(75)
	await _ticks(25)
	_expect(_hits.size() == 1 and _player.health.current_health == 90.0, "first zone applies 10 before dash")
	var b := _zone(80)
	_dash(Vector2.RIGHT)
	await _ticks(12)
	_expect(_blocks.size() == 2 and _blocks[0].resolved_damage == 10.0 and _blocks[1].resolved_damage == 10.0
		and _hits.size() == 1 and _player.health.current_health == 90.0,
		"both zones block once, including the due second tick of A")
	await _ticks(28)
	var ticks_a := _frames(a)
	var ticks_b := _frames(b)
	_expect(ticks_a.size() == 3 and ticks_a[1] - ticks_a[0] == 30 and ticks_a[2] - ticks_a[1] == 30,
		"A keeps the original 30-tick schedule across the blocked tick")
	_expect(ticks_b.size() == 2 and ticks_b[1] - ticks_b[0] == 30, "B has its own 30-tick interval")
	_expect(_blocks.size() == 2 and _hits.size() == 3 and _player.health.current_health == 70.0,
		"both zones apply only their new tick")
	print("Zone frames %s / %s, blocked=%d, dealt=%d, HP=%.0f" % [
		ticks_a, ticks_b, _blocks.size(), _hits.size(), _player.health.current_health,
	])


func _setup() -> void:
	if is_instance_valid(_view):
		_view.queue_free()
		await process_frame
	_blocks.clear()
	_hits.clear()
	_ticks_by_source.clear()
	_view = SubViewport.new()
	_view.size = Vector2i(720, 480)
	_view.world_2d = World2D.new()
	root.add_child(_view)
	_resolver = Resolver.new()
	_view.add_child(_resolver)
	_resolver.damage_blocked.connect(_record.bind(_blocks))
	_resolver.damage_dealt.connect(_record.bind(_hits))
	_player = PLAYER.instantiate() as Player
	_player.position = SPAWN
	_view.add_child(_player)
	await _ticks(2)


func _enemy(offset: float, contact: bool = false) -> Enemy:
	var enemy := ENEMY.instantiate() as Enemy
	if contact:
		enemy.definition = CONTACT_VARIANT
	enemy.position = SPAWN + Vector2(offset, 0)
	_view.add_child(enemy)
	return enemy


func _zone(offset: float) -> Zone:
	var zone := ZONE.instantiate() as Zone
	zone.position = SPAWN + Vector2(offset, 0)
	_view.add_child(zone)
	zone.configure(_resolver)
	return zone


func _request(enemy: Enemy, id: int) -> Context:
	var request := Context.new()
	request.source = enemy
	request.source_id = enemy.get_instance_id()
	request.target = _player
	request.attack_id = id
	request.base_damage = 15.0
	request.hit_flash_duration = 0.10
	return request


func _record(result: Result, events: Array[Result]) -> void:
	events.append(result)
	var id := result.context.source_id
	if not _ticks_by_source.has(id):
		_ticks_by_source[id] = []
	_ticks_by_source[id].append(Engine.get_physics_frames())


func _frames(source: Node2D) -> Array:
	return _ticks_by_source.get(source.get_instance_id(), [])


func _dash(direction: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = _player.get_node("AimPivot").global_position + direction * 200.0
	_view.push_input(motion, true)
	for down in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_SHIFT
		key.pressed = down
		_view.push_input(key, true)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


func _expect(ok: bool, description: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures += 1
		push_error("M1-E: " + description)
