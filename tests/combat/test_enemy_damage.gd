extends SceneTree

const Contact = preload("res://game/actors/components/contact_damage_component.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const Health = preload("res://game/actors/components/health_component.gd")
const Hurtbox = preload("res://game/actors/components/hurtbox_component.gd")
const Detector = preload("res://game/combat/hitboxes/melee_hit_detector.gd")
const CONTACT_PERIOD_TICKS: int = 45

var _viewport: SubViewport
var _resolver: Resolver
var _check_count: int = 0
var _failure_count: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_damage_channels()
	await _test_fan_masks()
	await _test_contact_cooling_and_lifecycle()
	_viewport.queue_free()
	print("M1-D enemy damage checks: %s (%d passed, %d failed)" % [
		"PASS" if _failure_count == 0 else "FAIL", _check_count - _failure_count, _failure_count,
	])
	quit(0 if _failure_count == 0 else 1)


func _test_damage_channels() -> void:
	await _new_fixture()
	var player := _entity(Vector2(100.0, 100.0), Hurtbox.Kind.PLAYER)
	var first := _entity(Vector2(68.0, 100.0), Hurtbox.Kind.TARGET, true)
	var second := _entity(Vector2(132.0, 100.0), Hurtbox.Kind.TARGET, true)
	var melee := _request(first, player, 1, 15.0, Context.DamageType.MELEE)
	var contact := _request(first, player, 1, 8.0, Context.DamageType.CONTACT)
	var events: Array[Result] = []
	_resolver.damage_dealt.connect(func(result: Result) -> void: events.append(result))
	_expect(_resolver.resolve(contact).health_after == 92.0, "enemy CONTACT applies 8 damage")
	_expect(_resolver.resolve(melee).health_after == 77.0, "same enemy MELEE with ID 1 is a distinct 15 damage")
	_expect(_resolver.resolve(contact).rejection_reason == &"duplicate_request", "same contact request is deduplicated")
	_expect(_resolver.resolve(melee).rejection_reason == &"duplicate_request", "same melee request is deduplicated")
	_expect(_resolver.resolve(_request(second, player, 1, 15.0, Context.DamageType.MELEE)).health_after == 62.0, "another enemy's ID 1 resolves independently")
	_expect(_resolver.resolve(_request(first, player, 2, 8.0, Context.DamageType.CONTACT)).health_after == 54.0, "enemy's later contact is accepted")
	_expect(_resolver.resolve(_request(first, second, 2, 15.0, Context.DamageType.MELEE)).rejection_reason == &"target_ineligible", "enemy melee cannot hit another enemy")
	_expect(_resolver.resolve(_request(first, first, 3, 15.0, Context.DamageType.MELEE)).rejection_reason == &"self_damage", "self damage is rejected")
	_expect(_resolver.resolve(_request(player, first, 1, 8.0, Context.DamageType.CONTACT)).rejection_reason == &"invalid_source", "only enemies can issue contact damage")
	_expect(_resolver.resolve(_request(player, first, 1, 20.0, Context.DamageType.MELEE)).health_after == 40.0, "player melee still hits an enemy")
	_expect(events.size() == 5 and _health(player).current_health == 54.0, "only actual accepted damage produces events")
	print("IDs and channels: player HP 100 → 92 → 77 → 62 → 54, enemy 60 → 40")


func _test_fan_masks() -> void:
	await _new_fixture()
	var player := _entity(Vector2(160.0, 100.0), Hurtbox.Kind.PLAYER, false, 2)
	var enemy := _entity(Vector2(165.0, 100.0), Hurtbox.Kind.TARGET, true)
	await _advance(3)
	var sector := ConvexPolygonShape2D.new()
	sector.points = Detector.build_sector(88.0, 90.0)
	var transform := Transform2D(0.0, Vector2(100.0, 100.0))
	var space := _viewport.world_2d.direct_space_state
	var players := Detector.query_targets(space, sector, transform, Hurtbox.Kind.PLAYER)
	var targets := Detector.query_targets(space, sector, transform)
	_expect(players == [player], "enemy fan reports one real player despite two Hurtboxes")
	_expect(targets == [enemy], "default player fan keeps the original target mask and team")
	_resolver.resolve(_request(player, enemy, 1, 60.0, Context.DamageType.MELEE))
	_expect(Detector.query_targets(space, sector, transform).is_empty(), "dead hurtbox is skipped immediately")
	print("Fan masks: PLAYER=one player with two hurtboxes, TARGET=one enemy")


func _test_contact_cooling_and_lifecycle() -> void:
	await _new_fixture()
	var player := _entity(Vector2(100.0, 100.0), Hurtbox.Kind.PLAYER, false, 2)
	var enemy_a := _entity(Vector2(68.0, 100.0), Hurtbox.Kind.TARGET, true)
	var enemy_b := _entity(Vector2(132.0, 100.0), Hurtbox.Kind.TARGET, true)
	var contact_a := Contact.new()
	var contact_b := Contact.new()
	enemy_a.add_child(contact_a)
	enemy_b.add_child(contact_b)
	var ticks_a: Array[int] = []
	var ticks_b: Array[int] = []
	_resolver.damage_dealt.connect(func(result: Result) -> void:
		if result.context.damage_type == Context.DamageType.CONTACT:
			var ticks := ticks_a if result.context.source == enemy_a else ticks_b
			ticks.append(Engine.get_physics_frames())
	)
	await _advance(4)
	_expect(_health(player).current_health == 100.0, "unconfigured contact stays disabled")
	contact_a.configure(player, _resolver, 8.0, 0.75, 18.0, 0.1)
	for frame_index in range(15):
		if not ticks_a.is_empty():
			break
		await physics_frame
	_expect(ticks_a.size() == 1 and _health(player).current_health == 92.0, "first contact at 32px center distance deals exactly once")
	_expect(contact_a.get_overlapping_areas().size() == 2, "both fixture hurtboxes really overlap")

	# The isolated fixture switches an entity's position to exercise a quick overlap exit/reentry.
	player.position = Vector2(100.0, 154.0)
	await _advance(5)
	_expect(contact_a.get_overlapping_areas().is_empty(), "physical leave is confirmed")
	player.position = Vector2(100.0, 100.0)
	await _advance(7)
	_expect(ticks_a.size() == 1, "quick reentry preserves the first enemy's cooldown")
	contact_b.configure(player, _resolver, 8.0, 0.75, 18.0, 0.1)
	await _advance(55)
	_expect(ticks_a.size() == 2 and ticks_a[1] - ticks_a[0] == CONTACT_PERIOD_TICKS, "contact A ticks on a 45-frame interval")
	_expect(ticks_b.size() == 2 and ticks_b[1] - ticks_b[0] == CONTACT_PERIOD_TICKS, "contact B ticks on its separate 45-frame interval")
	_expect(ticks_a.size() >= 2 and not ticks_b.is_empty() and ticks_b[0] > ticks_a[0] and ticks_b[0] < ticks_a[1],
		"contact B hits independently while A is cooling down")
	_expect(_health(player).current_health == 68.0, "four contact ticks consume 32 HP")

	var results := [ticks_a.duplicate(), ticks_b.duplicate()]
	_resolver.resolve(_request(player, enemy_a, 1, 60.0, Context.DamageType.MELEE))
	contact_b.stop_damage()
	await _advance(CONTACT_PERIOD_TICKS + 4)
	_expect(not contact_a.is_physics_processing() and not contact_b.is_physics_processing(), "death and manual stop disable contact processing")
	_expect(ticks_a.size() == 2 and ticks_b.size() == 2, "no ticks survive the enemy death or explicit stop")
	contact_b.configure(player, _resolver, 8.0, 0.75, 18.0, 0.1)
	_resolver.resolve(_request(enemy_b, player, 1, 100.0, Context.DamageType.MELEE))
	await _advance(4)
	_expect(_health(player).is_dead and not contact_b.is_physics_processing() and ticks_b.size() == 2,
		"dead player disables configured contact before any further tick")
	print("Contact frames: A %s vs B %s, independent 45 ticks, 4 hits, death and stop cleanup" % results)


func _new_fixture() -> void:
	if is_instance_valid(_viewport):
		root.remove_child(_viewport)
		_viewport.queue_free()
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(640, 480)
	_viewport.world_2d = World2D.new()
	root.add_child(_viewport)
	_resolver = Resolver.new()
	_viewport.add_child(_resolver)
	await physics_frame


func _entity(position: Vector2, kind: Hurtbox.Kind, enemy: bool = false, hurtbox_count: int = 1) -> Node2D:
	var entity := Node2D.new()
	entity.position = position
	var health := Health.new()
	health.name = &"HealthComponent"
	if enemy:
		health.max_health = 60.0
		entity.add_to_group(Resolver.ENEMY_GROUP)
	entity.add_child(health)
	for index in range(hurtbox_count):
		var hurtbox := Hurtbox.new()
		hurtbox.kind = kind
		entity.add_child(hurtbox)
		var collision := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 16.0
		collision.shape = circle
		hurtbox.add_child(collision)
	_viewport.add_child(entity)
	return entity


func _health(entity: Node2D) -> Health:
	return entity.get_node(^"HealthComponent") as Health


func _request(source: Node2D, target: Node2D, attack_id: int, damage: float,
		type: Context.DamageType) -> Context:
	var context := Context.new()
	context.source = source
	context.source_id = source.get_instance_id()
	context.target = target
	context.attack_id = attack_id
	context.base_damage = damage
	context.damage_type = type
	return context


func _advance(frames: int) -> void:
	for frame_index in range(frames):
		await physics_frame


func _expect(condition: bool, description: String) -> void:
	_check_count += 1
	if not condition:
		_failure_count += 1
		push_error("M1-D: " + description)
