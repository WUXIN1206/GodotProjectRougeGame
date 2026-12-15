extends SceneTree

const Effects = preload("res://game/presentation/vfx/combat_effects.gd")
const Attack = preload("res://game/combat/attacks/attack_definition.gd")
const Player = preload("res://game/actors/player/player.gd")
const Room = preload("res://game/world/rooms/prototype_room.gd")
const Dummy = preload("res://tests/combat/damageable_dummy.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const ROOM = preload("res://game/world/rooms/prototype_room.tscn")
const SWORD = preload("res://content/weapons/prototype_sword/basic_attack.tres")
const ENEMY = preload("res://content/enemies/prototype_melee_chaser/basic_attack.tres")
const PLAYER = preload("res://game/actors/player/player.tscn")

var _view: SubViewport
var _fx: Effects
var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(1152, 648)
	root.add_child(_view)
	_fx = Effects.new()
	_view.add_child(_fx)
	# Step decorative time explicitly to test lifespan boundaries independently of rendering FPS.
	_fx.set_process(false)
	await _test_slashes()
	_test_particles()
	_test_dodge()
	_test_limits()
	await _test_dash(false, true)
	await _test_dash(true, true)
	await _test_dash(false, false)
	await _test_feedback_room()
	_view.queue_free()
	print("M1-F VFX: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _test_slashes() -> void:
	var origin := Node2D.new()
	_view.add_child(origin)
	origin.position = Vector2(300, 200)
	await physics_frame
	for attack: Attack in [SWORD, ENEMY]:
		var direction := Vector2(0.6, 0.8)
		_fx.slash(origin, direction, attack)
		await physics_frame
		var arc: Effects.Slash = _fx._items.slashes[0]
		_check(is_equal_approx(arc.lifetime, 0.18), "expansion included in active interval")
		_check(is_equal_approx(arc.sector[1].length(), attack.attack_range)
			and is_equal_approx(rad_to_deg(arc.sector[1].angle_to(arc.sector[-1])), attack.attack_angle),
			"same sector as physics")
		origin.position += Vector2.RIGHT * 6
		origin.rotation += PI
		await physics_frame
		_check(arc.at == origin.global_position and is_equal_approx(arc.angle, direction.angle()),
			"origin follows during ACTIVE, angle stays locked")
		var before := arc.age
		_fx.frozen = true
		await _ticks(3)
		_check(arc.age == before and _fx.counts().slashes == 1, "arc pauses with simulation")
		_fx.frozen = false
		await _ticks(5)
		_check(is_equal_approx(arc.age, 0.10), "six simulated ticks of ACTIVE")
		var end := arc.at
		origin.position += Vector2.UP * 15
		await _ticks(4)
		_check(arc.at == end and _fx.counts().slashes == 1, "fade stays at final attack position")
		await physics_frame
		_check(_fx.counts().slashes == 0, "0.18 second arc expires on sampled tick 11")
	_fx.slash(origin, Vector2.RIGHT, SWORD)
	_fx.cancel_slash(origin)
	_check(_fx.counts().slashes == 0, "source-specific cancellation")
	_fx.slash(origin, Vector2.RIGHT, SWORD)
	origin.free()
	await _ticks(2)
	_check(_fx.counts().slashes == 0, "released source is not retained")


func _test_particles() -> void:
	var pos := Vector2(240, 160)
	_fx.impact(pos, Vector2.LEFT, SWORD.feedback_profile)
	_fx.death(pos)
	_check(_fx.counts().impacts == 8 and _fx.counts().flashes == 1, "eight sparks per hit")
	_check(_fx.counts().deaths == 12, "twelve independent ash particles")
	for spark: Effects.Particle in _fx._items.impacts:
		_check(spark.at == pos and spark.lifetime >= 0.15 and spark.lifetime <= 0.25
			and spark.velocity.length() >= 99.999 and spark.velocity.length() <= 180.001
			and absf(spark.velocity.angle_to(Vector2.LEFT)) <= deg_to_rad(50.0), "directional impact snapshot")
	_fx.frozen = true
	_fx._process(0.049)
	_check(_fx.counts().flashes == 1, "flash visible before 50 ms")
	_fx._process(0.001)
	_check(_fx.counts().flashes == 0 and _fx.counts().impacts == 8, "flash ends at 50 ms in freeze")
	_fx._process(0.20)
	_check(_fx.counts().impacts == 0 and _fx.counts().deaths == 12, "spark lifetime at most 250 ms")
	_fx._process(0.21)
	_check(_fx.counts().deaths == 0, "death particles expire independently")
	_fx.frozen = false
	_fx.intensity = 0
	_fx.impact(pos, Vector2.RIGHT, SWORD.feedback_profile)
	_fx.death(pos)
	_check(_fx.counts().impacts + _fx.counts().flashes + _fx.counts().deaths == 0, "decoration disabled")
	_fx.intensity = 1.0


func _test_dodge() -> void:
	_fx.dodge(Vector2.ZERO)
	_fx._process(0.099)
	_fx.dodge(Vector2.LEFT)
	_check(_fx.counts().dodges == 1 and _fx.counts().numbers == 0, "merge immunity within 100 ms")
	_fx._process(0.001)
	_fx.dodge(Vector2.RIGHT)
	_check(_fx.counts().dodges == 2, "new immunity at window boundary")
	_fx._process(0.349)
	_check(_fx.counts().dodges == 2, "dodge text alive until 450 ms")
	_fx._process(0.001)
	_check(_fx.counts().dodges == 1, "first immunity text ends on time")
	_fx._process(0.1)


func _test_limits() -> void:
	for i in 70:
		var at := Vector2(i, 150)
		_fx.damage_number(at, i + 1, false)
		_fx.impact(at, Vector2.RIGHT, SWORD.feedback_profile)
		_fx.death(at)
		_fx.slash(_fx, Vector2.RIGHT, SWORD)
	var peak := _fx.counts()
	print("VFX burst peak ", peak)
	_check(peak.impacts == 128 and peak.deaths == 128 and peak.flashes == 16, "particle and flash caps")
	_check(peak.numbers == 40 and _fx._items.numbers.front().text == "31", "oldest number replaced")
	_check(peak.slashes == 16 and _fx.get_child_count() == 0, "bounded drawing, no collision nodes")
	_fx.clear_slashes()
	_fx._process(0.60)
	for value in _fx.counts().values():
		_check(value == 0, "all burst entries released")


func _test_dash(blocked: bool, trails: bool) -> void:
	var player := PLAYER.instantiate() as Player
	player.position = Vector2(200, 330)
	_view.add_child(player)
	_fx.bind_player(player)
	_fx.trails_enabled = trails
	var wall := StaticBody2D.new()
	if blocked:
		var shape := RectangleShape2D.new()
		shape.size = Vector2(20, 200)
		var collider := CollisionShape2D.new()
		collider.shape = shape
		wall.add_child(collider)
		wall.position = player.position + Vector2(75, 0)
		_view.add_child(wall)
	await _ticks(2)
	var aim := InputEventMouseMotion.new()
	aim.position = player.get_node("AimPivot").global_position + Vector2.RIGHT * 200
	_view.push_input(aim, true)
	var initial: int = _fx.spawn_counts.trails
	_press_shift()
	await _ticks(4)
	var before: int = _fx.spawn_counts.trails
	var lines: int = _fx.spawn_counts.lines
	await _ticks(5)
	var count: int = _fx.spawn_counts.trails - initial
	print("Dash blocked=", blocked, " enabled=", trails, " distance=", player.dash.distance_moved,
		" samples=", count, " lines=", _fx.counts().lines)
	if blocked:
		_check(player.dash.movement_blocked and count > 0 and _fx.spawn_counts.trails == before
			and _fx.spawn_counts.lines == lines, "blocked movement adds no new samples")
	else:
		_check(is_equal_approx(player.dash.distance_moved, 150.0), "trail settings do not affect dash distance")
		if trails:
			_check(count == 6 and _fx.counts().trails == 6 and _fx.counts().lines == 5, "six echoes and five lines")
			for i in count:
				var echo: Effects.Echo = _fx._items.trails[i]
				_check(echo.at.is_equal_approx(Vector2(200 + i * 25, 330)), "25 ms interpolation at 60 Hz")
		else:
			_check(count == 0 and _fx.counts().lines == 0, "disable trail without disabling motion")
	_fx._process(0.15)
	_check(_fx.counts().trails == 0 and _fx.counts().lines == 0, "echo and line cleanup")
	player.queue_free()
	wall.queue_free()
	await _ticks(2)


func _press_shift() -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_SHIFT
		event.pressed = pressed
		_view.push_input(event, true)


func _test_feedback_room() -> void:
	var room := ROOM.instantiate() as Room
	_view.add_child(room)
	await _ticks(3)
	var fx := room.feedback.effects
	var player := room._player
	var source := room._resolver
	var a: Dummy = room.get_node("DamageableTargets/DummyA")
	var b: Dummy = room.get_node("DamageableTargets/DummyB")
	# Controlled requests go through the real resolver and subscriptions, without setting HP.
	room.combat_time.enabled = false
	fx.set_process(false)
	var ordinary := _hit(source, player, a, 1, 20)
	_expect_number(fx, ordinary, 100, 80, 20, 20, 0, "20")
	_check(a._body.color == Color.WHITE and b._body.color == Dummy.BODY_COLOR, "actor-local white flash")
	var duplicate := _hit(source, player, a, 1, 20)
	var empty := _hit(source, player, a, 2, 0)
	var illegal := _hit(source, player, a, 3, -10)
	_check(not duplicate.accepted and empty.applied_damage == 0.0 and not illegal.accepted
		and fx.counts().numbers == 1 and fx.counts().impacts == 8, "no duplicate, zero or rejected feedback")
	var fraction := _hit(source, player, b, 1, 12.5)
	_expect_number(fx, fraction, 100, 87.5, 12.5, 12.5, 0, "13")
	_check(fx.counts().numbers == 2 and fx.counts().impacts == 16, "two targets share ID, separate feedback")
	await _ticks(3)
	_check(a._body.color != Color.WHITE and a._body.color != Dummy.BODY_COLOR, "white flash fades")
	_hit(source, player, a, 3, 75)
	_check(a._body.color == Color.WHITE, "follow-up injury refreshes flash")
	var lethal := _hit(source, player, a, 4, 20)
	_expect_number(fx, lethal, 5, 0, 20, 5, 15, "20")
	_check(fx.counts().numbers == 4 and fx._items.numbers.back().tint == Color("fff0d1"),
		"successive numbers stay separate")
	_check(a._body.color == Dummy.DEAD_COLOR and a._flash.is_stopped(), "death wins over flash")
	room._spawn_single_enemy()
	var enemy := room._enemies.get_child(0) as Node2D
	var injury := _hit(source, enemy, player, 1, 15)
	_expect_number(fx, injury, 100, 85, 15, 15, 0, "-15")
	_check(fx._items.numbers.back().tint == Color("ed706d"), "negative red player damage")
	_hit(source, player, enemy, 5, 60)
	_check(fx.counts().deaths == 12 and fx.counts().numbers == 6, "real enemy death triggers one burst")
	await _ticks(21)
	_check(not is_instance_valid(enemy) and fx.counts().numbers == 6
		and fx._items.numbers.back().text == "60", "snapshot survives target release")
	_check(a._body.color == Dummy.DEAD_COLOR and b._body.color == Dummy.BODY_COLOR,
		"uninjured base restored, dead tint retained")
	fx._process(0.599)
	_check(fx.counts().numbers == 6, "number visible before 600 ms")
	fx._process(0.001)
	_check(fx.counts().numbers == 0, "number expires at 600 ms")
	fx.numbers_enabled = false
	var disabled := _hit(source, player, b, 6, 20)
	_check(disabled.applied_damage == 20 and fx.counts().numbers == 0, "damage valid with numbers disabled")
	fx.numbers_enabled = true
	await _test_blocks(room)
	_view.remove_child(room)
	room.queue_free()
	# The headless audio backend still mixes independently of accelerated physics ticks.
	OS.delay_msec(100)
	await process_frame
	await process_frame


func _test_blocks(room: Room) -> void:
	var fx := room.feedback.effects
	var player := room._player
	room._spawn_contact_enemy()
	var enemy := room._enemies.get_child(0) as Node2D
	var zone: Node2D = room.get_node("DamageZones/ZoneA")
	var aim := InputEventMouseMotion.new()
	aim.position = _view.size * 0.5 + Vector2(0, -180)
	_view.push_input(aim, true)
	_press_shift()
	await _ticks(2)
	var sounds_before: int = room.feedback.audio.counts.get(7, 0)
	for kind: int in [Context.DamageType.MELEE, Context.DamageType.CONTACT, Context.DamageType.AREA_TICK]:
		var source := zone if kind == Context.DamageType.AREA_TICK else enemy
		var result := _hit(room._resolver, source, player, 1, 15, kind)
		_check(result.rejection_reason == &"invulnerable" and result.applied_damage == 0
			and result.health_after == 85 and result.resolved_damage == 15, "immune channel %d" % kind)
		var duplicate := _hit(room._resolver, source, player, 1, 15, kind)
		_check(duplicate.rejection_reason == &"duplicate_request", "immunity consumes opportunity")
	_check(room.blocked_count == 3 and fx.counts().dodges == 1 and fx.counts().numbers == 0
		and player._hit_flash.is_stopped(), "three immune events, one dodge, no ordinary number/flash")
	_check(room.feedback.audio.counts.get(7, 0) == sounds_before + 1, "three channels, one immunity cue")
	print("Immunity blocked=", room.blocked_count, " HP=", player.health.current_health,
		" numbers=", fx.counts().numbers, " dodges=", fx.counts().dodges)
	await _ticks(7)
	_check(player.dash.is_dashing and player.dash.immunity_remaining == 0.0, "exposed dash tail")
	var late := _hit(room._resolver, enemy, player, 2, 15)
	_check(late.applied_damage == 15 and fx.counts().numbers == 1, "next hit resolves after immunity")


func _hit(resolver: Resolver, source: Node2D, target: Node2D, id: int, amount: float,
		kind: Context.DamageType = Context.DamageType.MELEE) -> Result:
	var context := Context.new()
	context.source = source
	context.source_id = source.get_instance_id()
	context.target = target
	context.attack_id = id
	context.base_damage = amount
	context.hit_flash_duration = 0.10
	context.damage_type = kind
	return resolver.resolve(context)


func _expect_number(fx: Effects, result: Result, before: float, after: float,
		resolved: float, applied: float, overkill: float, displayed: String) -> void:
	var actual: String = fx._items.numbers.back().text if fx.counts().numbers > 0 else "<none>"
	print("HP %.1f -> %.1f, resolved %.1f applied %.1f overkill %.1f text %s" % [
		result.health_before, result.health_after, result.resolved_damage,
		result.applied_damage, result.overkill_damage, actual,
	])
	_check(result.accepted and result.health_before == before and result.health_after == after
		and result.resolved_damage == resolved and result.applied_damage == applied
		and result.overkill_damage == overkill and actual == displayed, "F05 " + displayed)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error(label)
