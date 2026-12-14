extends SceneTree

const Player = preload("res://game/actors/player/player.gd")
const Dash = preload("res://game/actors/player/abilities/dash_controller.gd")
const Definition = preload("res://game/actors/player/abilities/dash_definition.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const PLAYER = preload("res://game/actors/player/player.tscn")
const CONFIG = preload("res://content/abilities/prototype_dash.tres")

var _view: SubViewport
var _player: Player
var _dash: Dash
var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(Engine.physics_ticks_per_second == 60, "fixture expects project physics at 60 Hz")
	_test_configuration()
	await _test_shift()
	await _test_duration_and_refill()
	await _test_charges()
	await _test_obstacle()
	await _test_immunity_and_death()
	await _test_focus_and_input()
	_view.queue_free()
	print("M1-E dash checks: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_configuration() -> void:
	_check(CONFIG.is_valid() and CONFIG.distance == 150.0 and CONFIG.duration == 0.15
		and CONFIG.max_charges == 1 and CONFIG.recharge_duration == 0.8
		and CONFIG.invulnerability_start == 0.0 and CONFIG.invulnerability_duration == 0.12,
		"prototype parameters")
	for key in [&"distance", &"duration", &"invulnerability_start", &"invulnerability_duration", &"recharge_duration"]:
		for bad_value: float in [-0.1, INF, NAN]:
			var bad := CONFIG.duplicate() as Definition
			bad.set(key, bad_value)
			_check(not bad.is_valid(), "invalid %s = %s" % [key, bad_value])
	for key in [&"distance", &"duration", &"max_charges", &"can_pass_enemies", &"invulnerability_duration"]:
		var bad := CONFIG.duplicate() as Definition
		if key == &"can_pass_enemies":
			bad.can_pass_enemies = true
		elif key == &"invulnerability_duration":
			bad.invulnerability_duration = 0.16
		else:
			bad.set(key, 0)
		_check(not bad.is_valid(), "reject unsupported %s" % key)
	var bindings := InputMap.action_get_events(&"dash")
	_check(bindings.size() == 1 and bindings[0] is InputEventKey
		and bindings[0].physical_keycode == KEY_SHIFT, "Shift as only binding")
	print("Input Map physical Shift = ", KEY_SHIFT)


func _test_shift() -> void:
	for side in [KEY_LOCATION_LEFT, KEY_LOCATION_RIGHT]:
		await _fixture()
		_point(Vector2.UP)
		await _ticks(1)
		_point(Vector2.ZERO)
		_shift(true, side)
		await _ticks(1)
		_check(_dash.is_dashing and _dash.dash_direction == Vector2.UP, "side %d, previous valid aim" % side)
		_shift(false, side)
		_shift(true, side)
		await _ticks(1)
		_check(_dash.last_rejection == "in dash" and _dash.dash_instance_id == 1, "no overlap")
		await _ticks(60)
		_shift(true, side, true)
		await _ticks(2)
		_check(_dash.dash_instance_id == 1 and _dash.current_charges == 1, "no repeat on hold or echo")
		_shift(false, side)


func _test_duration_and_refill() -> void:
	await _fixture()
	_point(Vector2.RIGHT)
	var starts: Array[int] = []
	_dash.dash_started.connect(func() -> void: starts.append(Engine.get_physics_frames()))
	var start := _player.position
	for cycle in 4:
		_press()
		await _ticks(1)
		_check(_dash.is_dashing and _dash.current_charges == 0 and _dash.recharge_remaining == 0.0,
			"consume on start without recharge")
		_check(is_equal_approx(_player.actual_speed, 1000.0), "speed from distance / duration")
		await _ticks(7)
		_check(_dash.immunity_remaining > 0.0 and _dash.recharge_remaining == 0.0, "protected at +7")
		await _ticks(1)
		_check(_dash.is_dashing and _dash.immunity_remaining == 0.0 and _dash.recharge_remaining == 0.0,
			"exposed at +8 before recharge")
		await _ticks(1)
		_check(not _dash.is_dashing and _player.velocity == Vector2.ZERO and _dash.recharge_remaining == 0.8,
			"dash ends and cooldown starts at +9")
		_check(absf(_dash.last_distance - CONFIG.distance) < 0.01, "no extra displacement")
		_press()
		await _ticks(1)
		_check(_dash.last_rejection == "charging" and _dash.recharge_remaining < 0.8, "reject without reset")
		await _ticks(46)
		_check(_dash.current_charges == 0 and _dash.dash_instance_id == cycle + 1, "still charging at +56")
		_point(Vector2.RIGHT)
	print("Shift starts at ", starts, " from ", start, " to ", _player.position)
	_check(starts.size() == 4 and starts[3] - starts[0] == 171, "three exact 57-tick start intervals")
	await _fixture()
	_player.set_physics_process(false)
	_dash.try_start(Vector2.RIGHT, Vector2.ZERO, true)
	var displacement := 0.0
	for step in 5:
		displacement += _dash.motion_for_step(0.04).length()
		_dash.advance(0.04)
	_check(is_equal_approx(displacement, 150.0) and is_equal_approx(_dash.recharge_remaining, 0.75),
		"fractional final step clamps travel and preserves excess time")


func _test_charges() -> void:
	var pair := CONFIG.duplicate() as Definition
	pair.max_charges = 2
	await _fixture(pair)
	var other := PLAYER.instantiate() as Player
	other.get_node("DashController").definition = pair
	_view.add_child(other)
	_player.set_physics_process(false)
	_dash.try_start(Vector2.RIGHT, Vector2.ZERO, true)
	_dash.try_start(Vector2.UP, Vector2.ZERO, true)
	_check(_dash.current_charges == 1 and _dash.dash_instance_id == 1, "second charge cannot overlap")
	_dash.advance(0.15)
	_dash.try_start(Vector2.UP, Vector2.ZERO, true)
	_check(_dash.current_charges == 0 and _dash.dash_instance_id == 2 and _dash.is_dashing, "second action")
	_dash.advance(0.15)
	_check(is_equal_approx(_dash.recharge_remaining, 0.65), "previous recovery during dash")
	_dash.advance(0.65)
	_check(_dash.current_charges == 1 and is_equal_approx(_dash.recharge_remaining, 0.8), "sequential refill")
	_dash.advance(2.0)
	_check(_dash.current_charges == 2 and _dash.recharge_remaining == 0.0, "limited to two")
	_check(other.dash.current_charges == 2 and other.dash.dash_instance_id == 0, "shared resource, separate states")
	var instant := CONFIG.duplicate() as Definition
	instant.recharge_duration = 0.0
	instant.invulnerability_start = 0.01
	await _fixture(instant)
	_dash.try_start(Vector2.RIGHT, Vector2.ZERO, true)
	_check(_dash.immunity_remaining == 0.0, "delayed window is not immediate")
	_dash.advance(0.01)
	_check(_dash.immunity_remaining > 0.0, "delayed window opened")
	_dash.advance(0.14)
	_check(_dash.current_charges == 1 and not _dash.is_dashing, "instant refill at end")


func _test_obstacle() -> void:
	await _fixture()
	var blocker := StaticBody2D.new()
	blocker.collision_layer = 8
	var collider := CollisionShape2D.new()
	var wall := RectangleShape2D.new()
	wall.size = Vector2(12, 300)
	collider.shape = wall
	blocker.add_child(collider)
	blocker.position = _player.position + Vector2(50, 0)
	_view.add_child(blocker)
	_point(Vector2(1, -1))
	await _ticks(1)
	_press()
	await _ticks(4)
	var stop := _player.position
	_check(_dash.movement_blocked and _dash.immunity_remaining > 0.0 and _dash.distance_moved < 41.0,
		"oblique collision keeps immunity")
	_view.remove_child(blocker)
	blocker.queue_free()
	await _ticks(4)
	_check(_player.position == stop and _dash.immunity_remaining > 0.0, "no slide or resumption after removal")
	await _ticks(2)
	_check(_player.position == stop and _dash.recharge_remaining == 0.8, "normal end after blocking")
	print("Obstacle removed during dash: stopped at ", stop, " displacement ", _dash.last_distance)


func _test_immunity_and_death() -> void:
	await _fixture()
	_player.set_physics_process(false)
	var resolver := Resolver.new()
	var source := Node2D.new()
	_view.add_child(resolver)
	_view.add_child(source)
	var request := Context.new()
	request.source = source
	request.source_id = source.get_instance_id()
	request.target = _player
	request.damage_type = Context.DamageType.AREA_TICK
	request.base_damage = 10.0
	_dash.try_start(Vector2.RIGHT, _player.position, true)
	for at: float in [0.0, 0.119, 0.120, 0.121]:
		_dash.advance(at - _dash.dash_elapsed)
		request.attack_id += 1
		var result := resolver.resolve(request)
		print("Resolver at %.3f s: %s HP %.0f -> %.0f" % [at, result.rejection_reason, result.health_before, result.health_after])
		_check(result.accepted == (at >= 0.12) and (result.rejection_reason == &"invulnerable") == (at < 0.12),
			"half-open immunity at %.3f" % at)
	_check(_player.health.current_health == 80.0 and _dash.is_dashing, "two consecutive exposed hits")
	await _fixture()
	resolver = Resolver.new()
	source = Node2D.new()
	_view.add_child(resolver)
	_view.add_child(source)
	var hold := InputEventMouseButton.new()
	hold.button_index = MOUSE_BUTTON_LEFT
	hold.pressed = true
	_view.push_input(hold, true)
	await _ticks(2)
	_press()
	await _ticks(9)
	var weapon := _player.get_node("WeaponController")
	_check(_dash.is_dashing and _dash.immunity_remaining == 0.0 and weapon.attack_held, "lethal fixture at +8")
	request.source = source
	request.source_id = source.get_instance_id()
	request.target = _player
	request.base_damage = 100.0
	var stopped := _player.position
	_check(resolver.resolve(request).killed and _player.health.is_dead, "lethal exposed hit")
	_check(not _dash.is_dashing and _dash.dash_direction.is_zero_approx() and _player.velocity == Vector2.ZERO
		and not weapon.attack_held and not weapon.attack_buffered and _dash.immunity_remaining == 0.0,
		"death cancels intent and motion")
	_press()
	await _ticks(60)
	_check(_player.position == stopped and _dash.dash_instance_id == 1 and _dash.recharge_remaining == 0.0
		and _dash.current_charges == 0 and weapon.attacks_started == 1, "dead player stays stopped")


func _test_focus_and_input() -> void:
	await _fixture()
	_player.set_gameplay_input_enabled(false)
	_press()
	await _ticks(1)
	_check(_dash.current_charges == 1 and not _dash.is_dashing, "input disabled")
	_player.set_gameplay_input_enabled(true)
	var button := Button.new()
	_view.add_child(button)
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed(&"dash"):
			button.accept_event()
	)
	button.grab_focus()
	await _ticks(1)
	_press()
	await _ticks(1)
	_check(_dash.dash_instance_id == 0, "GUI can consume Shift")
	button.release_focus()
	_press()
	_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	await _ticks(1)
	_check(_dash.dash_instance_id == 0, "focus loss discards pending request")
	_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_press()
	await _ticks(2)
	_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_press()
	await _ticks(8)
	_check(_dash.dash_instance_id == 1 and not _dash.is_dashing and absf(_dash.last_distance - 150) < 0.01,
		"focus loss lets in-flight dash finish")
	_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await _ticks(55)
	_check(_dash.dash_instance_id == 1, "refocus does not resume old input")
	_press()
	await _ticks(2)
	_player.set_gameplay_input_enabled(false)
	_check(not _dash.is_dashing and _dash.immunity_remaining == 0.0 and _player.velocity.is_zero_approx(),
		"input disable forcibly stops motion and immunity")


func _fixture(config: Definition = CONFIG) -> void:
	if is_instance_valid(_view):
		root.remove_child(_view)
		_view.queue_free()
	_view = SubViewport.new()
	_view.size = Vector2i(1200, 680)
	root.add_child(_view)
	_player = PLAYER.instantiate() as Player
	_player.position = Vector2(200, 340)
	_dash = _player.get_node("DashController") as Dash
	_dash.definition = config
	_view.add_child(_player)
	await _ticks(2)
	_point(Vector2.RIGHT)


func _point(direction: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _player.get_node("AimPivot").global_position + direction * 200.0
	_view.push_input(event, true)


func _shift(pressed: bool, side: KeyLocation = KEY_LOCATION_LEFT, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SHIFT
	event.physical_keycode = KEY_SHIFT
	event.shift_pressed = pressed
	event.pressed = pressed
	event.location = side
	event.echo = echo
	_view.push_input(event, true)


func _press() -> void:
	_shift(true)
	_shift(false)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(ok: bool, message: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error(message)
