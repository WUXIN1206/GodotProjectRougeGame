extends SceneTree

# Wall-clock soak. Use --max-fps 120, not --fixed-fps. The normal trio remains under
# PrototypeRoom control. Additional stationary recipients stress the resolver and presentation
# independently of geometry, without modifying the prototype's attacks or spawn parameters.
const Room = preload("res://game/world/rooms/prototype_room.gd")
const Enemy = preload("res://game/actors/enemies/enemy_controller.gd")
const Weapon = preload("res://game/build/weapons/weapon_controller.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const ROOM = preload("res://game/world/rooms/prototype_room.tscn")
const ZONE = preload("res://tests/combat/damage_zone.tscn")
const DURATION := 60.0
const WAVE := 20
const LIMITS = preload("res://game/presentation/vfx/combat_effects.gd").LIMITS

var _view: SubViewport
var _room: Room
var _targets: Node2D
var _attacks := 0
var _wave_hits := 0
var _requested := 0
var _received := 0
var _kills := 0
var _blocked := 0
var _periodic := 0
var _groups := 0
var _melee := 0
var _dashes := 0
var _stops := 0
var _peak := {}
var _total := {}
var _samples := 0
var _peak_physics_ms := 0.0
var _physics_sum_ms := 0.0
var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(1152, 648)
	root.add_child(_view)
	await physics_frame
	var base_nodes := get_node_count()
	var base_orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	_start_room()
	var room_nodes := get_node_count()
	var start := Time.get_ticks_usec()
	var last := start
	var elapsed := 0.0
	var next_dash := 1.50
	var next_setting := 4.0
	var low := false
	while elapsed < DURATION:
		await physics_frame
		var now := Time.get_ticks_usec()
		var interval := (now - last) / 1000.0
		last = now
		elapsed = (now - start) / 1000000.0
		_peak_physics_ms = maxf(_peak_physics_ms, interval)
		_physics_sum_ms += interval
		_sample()
		if _room._player.health.is_dead:
			_remove_room()
			_start_room()
			next_dash = elapsed + 1.5
		if elapsed >= next_setting:
			low = not low
			next_setting = elapsed + (1.0 if low else 4.0)
			var feedback := _room.feedback
			feedback.clock.enabled = not low
			feedback.effects.intensity = 0.35 if low else 1.0
			feedback.effects.numbers_enabled = not low
			feedback.effects.trails_enabled = not low
			feedback.audio.volume_linear = 0.0 if low else 0.7
			feedback.shake.strength = 0.0 if low else 1.0
		if elapsed >= next_dash:
			_request_dash()
			next_dash = elapsed + 1.35
	_button(false)
	_room._clear_enemies()
	for zone: Room.DamageZone in _room.get_node("DamageZones").get_children():
		zone.stop_damage()
	_room._player.set_gameplay_input_enabled(false)
	_room.combat_time.enabled = false
	for i in 90:
		await physics_frame
	var fx := _room.feedback.effects
	_check(_room.feedback.audio.active_count() == 0 and fx.counts().values().all(
		func(value: int) -> bool: return value == 0), "all effects and voices drain")
	_remove_room()
	for i in 6:
		await physics_frame
	var final_nodes := get_node_count()
	var final_orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	_check(final_nodes == base_nodes and final_orphans == base_orphans, "room teardown")
	_check(_groups > 0 and _melee > 0 and _stops > 0, "standard trios fight while hit stops occur")
	_check(_dashes > 0 and _blocked == 2 * _dashes, "two distinct immune events per dash")
	_check(_periodic > 1, "recurring area damage")
	_check(_requested > 0 and _requested == _received and _kills > 0, "all extra hits applied and signalled")
	_check(_peak.numbers == 40 and _peak.impacts == 128 and _peak.deaths == 128, "saturate particle and text limits")
	_check(_peak.trails <= 6 and _peak.trails > 0 and _peak.audio == 16, "echo and audio limits")
	_check(_peak.dedup <= 1 and _peak.targets <= WAVE, "bounded dedup and wave sizes")
	for key in LIMITS:
		_check(_peak[key] <= LIMITS[key], "bounded " + key)
	var averages := {}
	for key in _total:
		averages[key] = snappedf(float(_total[key]) / _samples, 0.01)
	print("Wall %.3fs samples=%d physics callback gap mean %.3f ms peak %.3f ms" % [
		elapsed, _samples, _physics_sum_ms / _samples, _peak_physics_ms])
	print("Nodes baseline/room/final ", [base_nodes, room_nodes, final_nodes], " orphans ", [base_orphans, final_orphans])
	print("Mean ", averages)
	print("Peak ", _peak)
	print("Applied periodic injuries: ", _periodic)
	print("Groups=%d enemy ACTIVE=%d swings=%d fixture requested=%d applied=%d kills=%d dash=%d blocked=%d freezes=%d" % [
		_groups, _melee, _attacks, _requested, _received, _kills, _dashes, _blocked, _stops])
	_view.queue_free()
	print("M1-F stress: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _start_room() -> void:
	_room = ROOM.instantiate() as Room
	_view.add_child(_room)
	_targets = Node2D.new()
	_room.add_child(_targets)
	# An independent copy exercises real overlap, source intervals, death and fresh rooms.
	var zone := ZONE.instantiate() as Room.DamageZone
	zone.name = "StressZone"
	zone.position = _room._player.position
	zone.combat_time = _room.combat_time
	_room.get_node("DamageZones").add_child(zone)
	zone.configure(_room._resolver)
	_room._spawn_enemy_group()
	if _room._enemies.get_child_count() == 3:
		_groups += 1
	for enemy: Enemy in _room._enemies.get_children():
		enemy.state_changed.connect(func(state: int) -> void:
			if state == Enemy.State.ACTIVE:
				_melee += 1
		)
	_room._resolver.damage_dealt.connect(_count_damage)
	_room._weapon.phase_changed.connect(_on_phase)
	_room._player.dash.dash_started.connect(_on_dash)
	_wave_hits = 0
	_button(true)


func _remove_room() -> void:
	_button(false)
	_stops += _room.combat_time.freeze_count
	_view.remove_child(_room)
	_room.queue_free()


func _on_phase(attack_id: int, phase: int) -> void:
	if phase != Weapon.State.ACTIVE:
		return
	_attacks += 1
	if _wave_hits == 0:
		for i in WAVE:
			var target := Room.MELEE_CHASER.instantiate() as Enemy
			target.position = Vector2(100 + (i % 5) * 40, 100 + floori(i / 5.0) * 40)
			target.combat_time = _room.combat_time
			_targets.add_child(target)
			_room.feedback.bind_enemy(target)
	var attack := _room._weapon.attack_definition
	for target: Enemy in _targets.get_children():
		var context := Context.new()
		context.source = _room._player
		context.source_id = context.source.get_instance_id()
		context.target = target
		context.attack_id = attack_id
		context.base_damage = attack.base_damage
		context.hit_flash_duration = attack.hit_flash_duration
		context.damage_type = attack.damage_type
		context.attack_direction = _room._weapon.attack_direction
		_requested += 1
		_room._resolver.resolve(context)
	_wave_hits = (_wave_hits + 1) % 3


func _count_damage(result: Result) -> void:
	if result.context.damage_type == Context.DamageType.AREA_TICK:
		_periodic += 1
	if result.context.target.get_parent() == _targets and result.applied_damage == 20:
		_received += 1
		if result.killed:
			_kills += 1


func _on_dash() -> void:
	_dashes += 1
	for zone: Node2D in _room.get_node("DamageZones").get_children():
		if zone.name == &"StressZone":
			continue
		var context := Context.new()
		context.source = zone
		context.source_id = zone.get_instance_id()
		context.target = _room._player
		context.attack_id = _dashes
		context.base_damage = 10.0
		context.damage_type = Context.DamageType.AREA_TICK
		if _room._resolver.resolve(context).rejection_reason == &"invulnerable":
			_blocked += 1


func _request_dash() -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(576, 313 + (180 if _dashes % 2 == 0 else -180))
	_view.push_input(motion, true)
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_SHIFT
		event.pressed = pressed
		_view.push_input(event, true)


func _button(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = Vector2(420, 313)
	event.pressed = pressed
	_view.push_input(event, true)


func _sample() -> void:
	var current := _room.feedback.effects.counts()
	current.audio = _room.feedback.audio.active_count()
	current.dedup = _room.feedback._last_impact.size()
	current.targets = _targets.get_child_count()
	current.nodes = get_node_count()
	for key in current:
		_peak[key] = maxi(_peak.get(key, 0), current[key])
		_total[key] = _total.get(key, 0) + current[key]
	_samples += 1


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error(label)
