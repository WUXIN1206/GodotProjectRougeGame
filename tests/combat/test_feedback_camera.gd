extends SceneTree

# Optional rendered pass: -- --capture-dir=<existing directory>. Never change project settings.
const ROOM := preload("res://game/world/rooms/prototype_room.tscn")
const Room = preload("res://game/world/rooms/prototype_room.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Effects = preload("res://game/presentation/vfx/combat_effects.gd")
const Enemy = preload("res://game/actors/enemies/enemy_controller.gd")

var _room: Room
var _view: SubViewport
var _passed := 0
var _failed := 0
var _directory := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			_directory = argument.trim_prefix("--capture-dir=")
	_view = SubViewport.new()
	_view.size = Vector2i(1152, 648)
	_view.world_2d = World2D.new()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_room = ROOM.instantiate()
	_view.add_child(_room)
	await _frames(5)
	await _test_camera()
	await _test_overkill()
	await _test_telegraph()
	_view.queue_free()
	await process_frame
	OS.delay_msec(100)
	await _frames(2)
	print("M1-F camera and presentation: %d passed, %d failed" % [_passed, _failed])
	quit(int(_failed > 0))


func _test_camera() -> void:
	var camera := _room._camera
	var shake := _room.feedback.shake
	var player := _room._player
	for zoom in [1.0, 1.5]:
		camera.zoom = Vector2.ONE * zoom
		camera.force_update_scroll()
		await _frames(3)
		var mouse := InputEventMouseMotion.new()
		mouse.position = _view.canvas_transform * (player._aim_pivot.global_position + Vector2(-120, -90))
		_view.push_input(mouse, true)
		await _frames(2)
		var aim := player.aim_direction
		var base := _view.canvas_transform
		_check(aim.is_equal_approx(Vector2(-0.8, -0.6)), "reference aim")
		for axis: Vector2 in [Vector2.LEFT, Vector2.UP, Vector2(0.6, 0.8)]:
			shake.kick(axis, 6.0, 0.10)
			await _frames(2)
			_check(shake.offset_px.length() > 0.01 and shake.offset_px.length() <= 6.001, "bounded impulse")
			_check(base.is_equal_approx(_view.canvas_transform) and player.aim_direction.is_equal_approx(aim),
				"visual offset excluded from logical canvas and aim")
			shake.clear()
		print("Zoom ", zoom, " aim=", aim, " peak=", shake.peak_px)
	camera.zoom = Vector2.ONE
	camera.force_update_scroll()
	await _frames(2)
	for i in 10:
		shake.kick(Vector2.RIGHT, 5.0, 0.15)
	await _frames(2)
	_check(shake.peak_px <= 6.001 and shake._pulses.size() <= 8, "combined clamp")
	shake.strength = 0
	_check(shake.offset_px == Vector2.ZERO and shake._pulses.is_empty(), "zero strength immediately clears")
	shake.strength = 1
	# Clamp on all four edges, including the centred oversize-viewport case.
	var original := _view.size
	for size: Vector2i in [Vector2i(1152, 648), Vector2i(2140, 1120)]:
		_view.size = size
		_room._update_camera_limits()
		for corner: Vector2 in [Vector2.ZERO, Vector2(1920, 1080)]:
			camera.global_position = corner
			camera.reset_smoothing()
			camera.force_update_scroll()
			var outward := Vector2.ONE if corner == Vector2.ZERO else -Vector2.ONE
			_check(shake.bounded_offset(outward * 6).is_zero_approx(), "room edge %s %s" % [size, corner])
	_view.size = original
	camera.position = Vector2.ZERO
	_room._update_camera_limits()
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _frames(3)
	if not _directory.is_empty():
		await _check_pixels()
	shake.kick(Vector2.UP, 5.0, 0.15)
	await _frames(2)
	var shift := InputEventKey.new()
	shift.physical_keycode = KEY_SHIFT
	shift.pressed = true
	_view.push_input(shift, true)
	var desired := player.aim_direction
	await _frames(2)
	shift.pressed = false
	_view.push_input(shift, true)
	_check(player.dash.is_dashing and player.dash.dash_direction.is_equal_approx(desired), "stationary dash during shake")
	await _frames(15)
	_check(shake.offset_px == Vector2.ZERO, "decayed to zero")


func _check_pixels() -> void:
	await RenderingServer.frame_post_draw
	var before := _view.get_texture().get_image()
	_room.feedback.shake.kick(Vector2.RIGHT, 3.0, 0.1)
	await process_frame
	await RenderingServer.frame_post_draw
	var after := _view.get_texture().get_image()
	var shifted := 0
	var changed := 0
	for x in range(340, 800):
		var sample := before.get_pixel(x, 160)
		changed += int(sample != after.get_pixel(x, 160))
		shifted += int(sample != after.get_pixel(x + 3, 160))
	print("World scanline: changed=", changed, " translation mismatches=", shifted)
	_check(changed > 0 and shifted == 0, "rendered world translated three pixels")
	# Compare opaque text, not the moving grid visible through translucent panel pixels.
	var glyph_pixels := 0
	var moved := 0
	for y in range(24, 115):
		for x in range(24, 240):
			if before.get_pixel(x, y) == Color.WHITE:
				glyph_pixels += 1
				moved += int(after.get_pixel(x, y) != Color.WHITE)
	print("Opaque HUD pixels=", glyph_pixels, " displaced=", moved)
	_check(glyph_pixels > 50 and moved == 0, "HUD stationary")
	_room.feedback.shake.clear()


func _test_overkill() -> void:
	# Independent fixture: bring a dummy down to 5 HP via a legal request, then apply 20.
	var dummy := _room.get_node("DamageableTargets/DummyA") as Node2D
	var context := Context.new()
	context.source = _room._player
	context.source_id = context.source.get_instance_id()
	context.target = dummy
	context.attack_direction = context.source.global_position.direction_to(dummy.global_position)
	context.base_damage = 95.0
	context.attack_id = 1
	_room._resolver.resolve(context)
	await _frames(48)
	context = Context.new()
	context.source = _room._player
	context.source_id = context.source.get_instance_id()
	context.target = dummy
	context.attack_direction = context.source.global_position.direction_to(dummy.global_position)
	context.base_damage = 20.0
	context.attack_id = 2
	var hit := _room._resolver.resolve(context)
	var effects := _room.feedback.effects
	# Observe both domains after the same two simulation gates, without advancing them manually.
	await _frames(1)
	var mark := effects._items.numbers.back() as Effects.Caption
	var age := mark.age
	var impulse := _room.feedback.shake.offset_px.length()
	var step := _room.combat_time.simulation_step
	await _frames(1)
	_check(_room.combat_time.is_hit_stopped and step == _room.combat_time.simulation_step
		and mark.age > age and effects._items.impacts.back().age > age, "text and particles advance during stop")
	_check(impulse > _room.feedback.shake.offset_px.length(), "shake decays during stop")
	await _frames(3)
	_check(hit.health_before == 5.0 and hit.health_after == 0 and hit.overkill_damage == 15
		and hit.applied_damage == 5 and effects._items.numbers.back().text == "20", "overkill snapshot")
	if not _directory.is_empty():
		await RenderingServer.frame_post_draw
		_check(_view.get_texture().get_image().save_png(_directory.path_join("overkill.png")) == OK, "overkill capture")


func _test_telegraph() -> void:
	_room.feedback.effects.intensity = 0.0
	_room._replace_enemies([_room._player.position + Vector2(60, 0)], Room.STANDARD_ENEMY)
	var enemy := _room._enemies.get_child(0) as Enemy
	await _frames(7)
	var progress := enemy._attack.windup_progress
	_check(progress > 0 and progress < 1 and enemy._attack._outline.size() > 3, "warning at zero effects")
	_room.combat_time.request_stop(0.035)
	await physics_frame
	await physics_frame
	var held := enemy._attack.windup_progress
	await physics_frame
	_check(is_equal_approx(held, enemy._attack.windup_progress), "held warning")
	await _frames(2)
	_check(enemy._attack.windup_progress > held, "warning resumes")
	_room._clear_enemies()
	_check(_room.enemy_kills == 0 and _room.feedback.effects.spawn_counts.deaths == 0, "debug clear")


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		push_error(label)
		_failed += 1
