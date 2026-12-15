extends SceneTree

# Fixed-step input fixtures. The room handles actual hit detection and damage.
const ROOM = preload("res://game/world/rooms/prototype_room.tscn")
const Room = preload("res://game/world/rooms/prototype_room.gd")
const Player = preload("res://game/actors/player/player.gd")
const Weapon = preload("res://game/build/weapons/weapon_controller.gd")
const Dash = preload("res://game/actors/player/abilities/dash_controller.gd")
const Attack = preload("res://game/combat/attacks/attack_definition.gd")
const SWORD = preload("res://content/weapons/prototype_sword/basic_attack.tres")
const ENEMY_ATTACK = preload("res://content/enemies/prototype_melee_chaser/basic_attack.tres")

var _view: SubViewport
var _room: Room
var _player: Player
var _weapon: Weapon
var _dash: Dash
var _pointer: Vector2
var _gui_release_seen: bool = false
var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_phase_boundaries()
	await _test_phase_config()
	await _test_cooldowns()
	await _test_hold()
	await _test_interrupted_hold()
	await _test_same_step()
	_view.queue_free()
	await process_frame
	print("M1-E dash and attack: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _test_phase_boundaries() -> void:
	await _setup()
	_tap()
	await _ticks(6)
	_expect(_weapon.state == Weapon.State.WINDUP, "last windup step")
	_shift()
	await _ticks(1)
	_expect(_dash.is_dashing and _player.last_cancel_phase == "WINDUP", "dash wins before active entry")
	_expect(_weapon.state == Weapon.State.READY and _weapon.hit_count == 0, "cancel removes sector")
	_expect(absf(_player.actual_speed - 1000.0) < 0.1, "dash ignores attack slowdown")
	await _ticks(30)
	_expect(_weapon.attack_id == 1 and _room.damage_dealt == 0.0, "cancelled windup never hits or repeats")
	var active_seen := _room.attack_trace.any(func(entry: Dictionary) -> bool: return entry.get("phase") == "ACTIVE")
	_expect(not active_seen, "no active phase after windup cancel")

	await _setup()
	_tap()
	await _ticks(7)
	_expect(_weapon.state == Weapon.State.ACTIVE and _room.damage_dealt == 40.0, "active hits both dummies")
	_shift()
	await _ticks(1)
	_expect(_weapon.state == Weapon.State.ACTIVE and _weapon.hit_count == 2, "active rejects dash and retains hits")
	await _ticks(4)
	_key(true)
	await _ticks(1)
	_expect(_weapon.state == Weapon.State.RECOVERY and _dash.dash_instance_id == 0, "last active step still rejects")
	_expect(_dash.current_charges == 1 and _dash.recharge_remaining == 0.0, "no cost on rejection")
	await _ticks(2)
	_expect(not _dash.is_dashing and _player.last_cancel_phase.is_empty(), "held Shift never retries")
	_key(false)
	_tap()
	await _ticks(1)
	_expect(_weapon.attack_buffered, "recovery tap recorded")
	_shift()
	await _ticks(1)
	_expect(_player.last_cancel_phase == "RECOVERY" and _dash.is_dashing, "fresh Shift cancels recovery")
	_expect(not _weapon.attack_buffered and _weapon.state == Weapon.State.READY, "recovery buffer discarded")
	await _ticks(30)
	_expect(_weapon.attack_id == 1 and _room.damage_dealt == 40.0, "two hits kept without replay")
	print("Sword #1: WINDUP cancel = 0 damage, ACTIVE reject then RECOVERY cancel = %.0f damage" % _room.damage_dealt)


func _test_phase_config() -> void:
	var alternate := SWORD.duplicate() as Attack
	alternate.can_dash_cancel_windup = false
	alternate.can_dash_cancel_active = true
	alternate.can_dash_cancel_recovery = false
	await _setup(alternate)
	_tap()
	await _ticks(2)
	_shift()
	await _ticks(5)
	_expect(_weapon.state == Weapon.State.ACTIVE and not _dash.is_dashing, "alternate protects windup")
	_shift()
	await _ticks(1)
	_expect(_dash.is_dashing and _player.last_cancel_phase == "ACTIVE", "alternate permits active cancel")
	await _setup(alternate)
	_tap()
	await _ticks(13)
	_tap()
	_shift()
	await _ticks(1)
	_expect(_weapon.attack_buffered and not _dash.is_dashing, "protected recovery retains buffer")
	await _ticks(11)
	_expect(_weapon.attack_id == 2 and not _weapon.attack_buffered, "original buffered strike starts")
	_expect(not ENEMY_ATTACK.can_dash_cancel_windup and not ENEMY_ATTACK.can_dash_cancel_active
		and not ENEMY_ATTACK.can_dash_cancel_recovery, "enemy resource has no player cancel flags")


func _test_cooldowns() -> void:
	var config := SWORD.duplicate() as Attack
	config.cooldown_duration = 0.30
	await _setup(config)
	_mouse(true)
	await _ticks(3)
	_shift()
	await _ticks(1)
	_expect(_weapon.state == Weapon.State.COOLDOWN and _weapon.state_remaining == 0.30, "fresh cooldown starts in full")
	await _ticks(9)
	_expect(not _dash.is_dashing and is_equal_approx(_weapon.state_remaining, 0.15), "cancel cooldown advances during dash")
	await _ticks(8)
	_expect(_weapon.attack_id == 1 and _weapon.state == Weapon.State.COOLDOWN, "no early attack")
	await _ticks(1)
	_expect(_weapon.attack_id == 2 and _weapon.state == Weapon.State.WINDUP, "hold resumes after 18 ticks")
	_mouse(false)

	await _setup(config)
	_mouse(true)
	await _ticks(28)
	_expect(_weapon.state == Weapon.State.COOLDOWN, "normal cooldown underway")
	_shift()
	await _ticks(1)
	_expect(_dash.is_dashing and is_equal_approx(_weapon.state_remaining, 14.0 / 60.0), "no cooldown reset")
	await _ticks(13)
	_expect(not _dash.is_dashing and _weapon.attack_id == 1, "existing cooldown survives dash")
	await _ticks(1)
	_expect(_weapon.attack_id == 2, "existing cooldown ends on original tick 42")
	_mouse(false)

	for duration: float in [0.05, 0.145]:
		var short_config := SWORD.duplicate() as Attack
		short_config.cooldown_duration = duration
		await _setup(short_config)
		_mouse(true)
		await _ticks(13)
		_shift()
		await _ticks(9)
		_expect(_weapon.attack_id == 1 and _dash.is_dashing, "short cooldown cannot resume mid-dash")
		await _ticks(1)
		_expect(_weapon.attack_id == 2 and is_equal_approx(_weapon.state_remaining, 0.1), "resumed windup starts in full")
		_mouse(false)
	print("Cooldown 0.30 s: 18 ticks from cancel, existing deadline at tick 42. Short cooldowns 0.05 / 0.145 s.")


func _test_hold() -> void:
	await _setup()
	_mouse(true)
	await _ticks(2)
	_shift()
	await _ticks(9)
	_expect(_dash.is_dashing and _weapon.attack_held and _weapon.attack_id == 1, "old hold suspended")
	_move_pointer(Vector2(775, 313))
	await _ticks(1)
	_expect(not _dash.is_dashing and _weapon.attack_id == 2 and _weapon.state == Weapon.State.WINDUP,
		"new attack starts on first legal tick")
	_expect(_weapon.attack_direction.x > 0.99, "resumed attack uses current aim")
	_mouse(false)
	await _ticks(24)
	_expect(_weapon.attack_id == 2 and _weapon.state == Weapon.State.READY, "release leaves no extra strike")

	await _setup()
	_shift()
	await _ticks(1)
	_tap()
	_mouse(true)
	await _ticks(20)
	_expect(not _weapon.attack_held and not _weapon.attack_buffered and _weapon.attack_id == 0,
		"new taps and holds during dash do not queue")
	_mouse(false)
	_tap()
	await _ticks(1)
	_expect(_weapon.attack_id == 1, "fresh post-dash press works")


func _test_interrupted_hold() -> void:
	for mode: String in ["release", "repress", "focus"]:
		await _setup()
		if mode == "release":
			# This overlay passes the original press through, but accepts the release.
			var overlay := Control.new()
			overlay.size = _view.size
			overlay.mouse_filter = Control.MOUSE_FILTER_PASS
			_room.get_node("Interface").add_child(overlay)
			overlay.gui_input.connect(func(event: InputEvent) -> void:
				if event.is_action_released(&"attack_primary"):
					overlay.accept_event()
					_gui_release_seen = true
			)
		_mouse(true)
		await _ticks(2)
		_shift()
		await _ticks(2)
		_expect(_weapon.attack_held and _weapon.attack_id == 1, "%s begins with a valid hold" % mode)
		if mode == "focus":
			_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			_player.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
		else:
			_move_pointer(Vector2(1060, 36)) # Back to Menu
			_mouse(false)
			if mode == "release":
				_expect(_gui_release_seen, "UI consumed release")
			if mode == "repress":
				_move_pointer(Vector2(427, 313))
				_mouse(true)
		_expect(not _weapon.attack_held and _dash.is_dashing, "%s clears hold without stopping dash" % mode)
		await _ticks(20)
		_expect(not _dash.is_dashing and _weapon.attack_id == 1, "%s never resumes attack" % mode)
		_mouse(false)


func _test_same_step() -> void:
	for dash_first: bool in [true, false]:
		await _setup()
		_press_both(dash_first)
		await _ticks(1)
		_expect(_dash.is_dashing and _weapon.attack_id == 0 and not _weapon.attack_held, "simultaneous dash wins")
		await _ticks(15)
		_expect(_weapon.attack_id == 0, "losing press never becomes a hold")
		_mouse(false)
		_press_both(dash_first)
		await _ticks(1)
		_expect(_dash.dash_instance_id == 1 and _weapon.attack_id == 1 and _weapon.attack_held,
			"illegal simultaneous dash preserves attack")
		_mouse(false)


func _setup(config: Attack = SWORD) -> void:
	if is_instance_valid(_view):
		_view.queue_free()
		await process_frame
	_view = SubViewport.new()
	_view.size = Vector2i(1152, 648)
	get_root().add_child(_view)
	_room = ROOM.instantiate() as Room
	_player = _room.get_node("Player") as Player
	_weapon = _player.get_node("WeaponController") as Weapon
	_dash = _player.get_node("DashController") as Dash
	_weapon.attack_definition = config
	_view.add_child(_room)
	# Keep the original fixed-step M1-E baseline. test_feedback_time covers hit stop.
	_room.combat_time.enabled = false
	_room.feedback.audio.volume_linear = 0.0
	await _ticks(3)
	_move_pointer(Vector2(427, 313))


func _move_pointer(point: Vector2) -> void:
	_pointer = point
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	_view.push_input(event, true)


func _mouse(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = _pointer
	event.global_position = _pointer
	event.pressed = pressed
	_view.push_input(event, true)


func _key(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_SHIFT
	event.pressed = pressed
	_view.push_input(event, true)


func _shift() -> void:
	_key(true)
	_key(false)


func _tap() -> void:
	_mouse(true)
	_mouse(false)


func _press_both(dash_first: bool) -> void:
	if dash_first:
		_shift()
	_mouse(true)
	if not dash_first:
		_shift()


func _ticks(count: int) -> void:
	for tick in range(count):
		await physics_frame


func _expect(ok: bool, description: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("M1-E dash and attack: " + description)
