class_name CombatEffects
extends Node2D

const Profile = preload("res://game/combat/feedback/combat_feedback_profile.gd")
const Attack = preload("res://game/combat/attacks/attack_definition.gd")
const Detector = preload("res://game/combat/hitboxes/melee_hit_detector.gd")
const Dash = preload("res://game/actors/player/abilities/dash_controller.gd")

# Entries are individual particles, lines or snapshots, never entire emitters.
const LIMITS := {
	"slashes": 16, "flashes": 16, "impacts": 128, "deaths": 128,
	"trails": 6, "lines": 5, "numbers": 40, "dodges": 5,
}
const TRAIL_INTERVAL := 0.025
const DODGE_INTERVAL := 0.10
const IMMUNITY_COLOR := Color("a1dfd7")
const TEXT_OUTLINE := Color("151822")


class Mark:
	var at: Vector2
	var age: float = 0.0
	var lifetime: float
	var tint: Color

	func _init(point: Vector2, duration: float, color: Color) -> void:
		at = point
		lifetime = duration
		tint = color


class Particle extends Mark:
	var velocity: Vector2


class Slash extends Mark:
	var origin: WeakRef
	var entry_tick: int
	var angle: float
	var sector: PackedVector2Array
	var active: float
	var profile: Profile


class Flash extends Mark:
	var texture: Texture2D


class Caption extends Mark:
	var text: String


class Echo extends Mark:
	var shape: PackedVector2Array


var frozen: bool = false
var intensity: float = 1.0:
	set(value):
		intensity = clampf(value, 0.0, 1.0)
		queue_redraw()
var numbers_enabled: bool = true:
	set(value):
		numbers_enabled = value
		if not value:
			_items.numbers.clear()
			queue_redraw()
var trails_enabled: bool = true:
	set(value):
		trails_enabled = value
		if not value:
			_items.trails.clear()
			_items.lines.clear()
			queue_redraw()
var spawn_counts: Dictionary = {}
var _items: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _dash: Dash
var _body: Polygon2D
var _previous_position: Vector2
var _next_sample: float = 0.0


func _init() -> void:
	z_index = 1
	process_physics_priority = 50
	for key in LIMITS:
		_items[key] = []
		spawn_counts[key] = 0


func bind_player(player: Node2D) -> void:
	_body = player.get_node("Visuals/BodyVisual")
	_dash = player.get_node("DashController")
	_dash.dash_started.connect(_begin_trail)


func counts() -> Dictionary:
	var result := {}
	for key in LIMITS:
		result[key] = _items[key].size()
	return result


func _add(key: String, mark: Mark) -> void:
	var items: Array = _items[key]
	if items.size() >= LIMITS[key]:
		items.pop_front()
	items.append(mark)
	spawn_counts[key] += 1
	queue_redraw()


func slash(origin: Node2D, direction: Vector2, definition: Attack) -> void:
	var profile: Profile = definition.feedback_profile
	if profile == null:
		return
	var arc := Slash.new(origin.global_position, definition.active_duration + profile.slash_fade, profile.slash_color)
	arc.active = definition.active_duration
	arc.origin = weakref(origin)
	arc.angle = direction.angle()
	arc.entry_tick = Engine.get_physics_frames()
	arc.sector = Detector.build_sector(definition.attack_range, definition.attack_angle)
	arc.profile = profile
	_add("slashes", arc)


func clear_slashes() -> void:
	_items.slashes.clear()
	queue_redraw()


func cancel_slash(origin: Node2D) -> void:
	for arc: Slash in _items.slashes.duplicate():
		if arc.origin.get_ref() == origin:
			_items.slashes.erase(arc)
	queue_redraw()


func impact(at: Vector2, direction: Vector2, profile: Profile) -> void:
	if intensity <= 0.0:
		return
	if profile.impact_flash_duration > 0.0:
		var flash := Flash.new(at, profile.impact_flash_duration, profile.impact_color)
		flash.texture = profile.impact_texture
		_add("flashes", flash)
	var life := profile.impact_particle_lifetime
	var speed := profile.impact_particle_speed
	var half_angle := deg_to_rad(profile.impact_scatter) * 0.5
	var count := clampi(roundi(profile.impact_particle_count * intensity), 0, LIMITS.impacts)
	for i in count:
		var spark := Particle.new(at, maxf(0.001, _rng.randf_range(life.x, life.y)), profile.impact_color)
		var angle := lerpf(-half_angle, half_angle, (i + _rng.randf()) / count)
		spark.velocity = direction.normalized().rotated(angle) * _rng.randf_range(speed.x, speed.y)
		_add("impacts", spark)


func death(at: Vector2) -> void:
	for i in roundi(12 * intensity):
		var ash := Particle.new(at + Vector2(0, -12), _rng.randf_range(0.28, 0.46), Color("a2a3a5"))
		ash.velocity = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(40, 90) + Vector2.UP * 55
		_add("deaths", ash)


func damage_number(at: Vector2, resolved: float, player_hurt: bool) -> void:
	if not numbers_enabled or resolved <= 0.0:
		return
	var tint := Color("ed706d") if player_hurt else Color("fff0d1")
	var base := at + Vector2(_rng.randf_range(-12.0, 12.0), -48)
	# Separate simultaneous hits on one body without merging their values.
	for lane in 3:
		var occupied := false
		for other: Caption in _items.numbers:
			if absf(other.at.x - base.x) < 30.0 and absf(other.at.y - 42 * other.age / other.lifetime - base.y) < 22.0:
				occupied = true
				break
		if not occupied:
			break
		base.y -= 24.0
	var number := Caption.new(base, 0.60, tint)
	number.text = ("-" if player_hurt else "") + str(ceili(resolved))
	_add("numbers", number)


func dodge(at: Vector2) -> void:
	if not _items.dodges.is_empty() and _items.dodges.back().age < DODGE_INTERVAL - 0.000001:
		return
	var message := Caption.new(at, 0.45, IMMUNITY_COLOR)
	message.text = "DODGE"
	_add("dodges", message)


func _begin_trail() -> void:
	_previous_position = _body.global_position
	_next_sample = 0.0


func _sample_trail(delta: float) -> void:
	var now := _body.global_position
	var from := _previous_position
	_previous_position = now
	var start := _dash.dash_elapsed
	var end := start + minf(_dash.dash_remaining, delta)
	# Carry the fractional interval across ticks. Only sample completed, unobstructed motion.
	var moving := not _dash.movement_blocked and not from.is_equal_approx(now)
	while _next_sample < end - 0.000001:
		if moving and trails_enabled and intensity > 0.0:
			var point := from.lerp(now, clampf((_next_sample - start) / (end - start), 0.0, 1.0))
			var echo := Echo.new(point, 0.15, _body.color)
			echo.shape = _body.polygon
			_add("trails", echo)
		_next_sample += TRAIL_INTERVAL
	if not moving or not trails_enabled or intensity <= 0.0:
		return
	var forward := (now - from).normalized()
	var center := now + Vector2(0, -12)
	for lane in LIMITS.lines:
		var point := center + forward.orthogonal() * (lane - 2.0) * 7.5
		var line := Particle.new(point, 0.045, _body.color)
		line.velocity = -forward * minf(_dash.distance_moved, 55.0 - 10.0 * absf(lane - 2))
		_add("lines", line)


func _physics_process(delta: float) -> void:
	if frozen:
		return
	if is_instance_valid(_dash) and _dash.is_dashing and is_instance_valid(_body):
		_sample_trail(delta)
	if _items.slashes.is_empty():
		return
	for i in range(_items.slashes.size() - 1, -1, -1):
		var arc: Slash = _items.slashes[i]
		if Engine.get_physics_frames() != arc.entry_tick:
			arc.age += delta
		var origin := arc.origin.get_ref() as Node2D
		if arc.age >= arc.lifetime or not is_instance_valid(origin) or not origin.is_inside_tree():
			_items.slashes.remove_at(i)
		elif arc.age < arc.active - 0.000001:
			arc.at = origin.global_position
	queue_redraw()


func _process(delta: float) -> void:
	for key in _items:
		var items: Array = _items[key]
		if key == "slashes" or items.is_empty():
			continue
		for i in range(items.size() - 1, -1, -1):
			var mark: Mark = items[i]
			mark.age += delta
			if mark.age >= mark.lifetime - 0.000001:
				items.remove_at(i)
		queue_redraw()


func _draw() -> void:
	var world := global_transform.affine_inverse()
	draw_set_transform_matrix(world)
	for echo: Echo in _items.trails:
		var fade := 1.0 - echo.age / echo.lifetime
		draw_colored_polygon(Transform2D(0.0, echo.at) * echo.shape, Color(echo.tint, 0.4 * fade * intensity))
	for line: Particle in _items.lines:
		var fade := 1.0 - line.age / line.lifetime
		draw_line(line.at, line.at + line.velocity, Color(line.tint, fade * intensity * 0.7), 1.4, true)
	for ash: Particle in _items.deaths:
		var fade := 1.0 - ash.age / ash.lifetime
		var point := ash.at + ash.velocity * ash.age
		draw_line(point, point + Vector2(2, -3) * fade, Color(ash.tint, fade * intensity), 3.0, true)
	for arc: Slash in _items.slashes:
		draw_set_transform_matrix(world * Transform2D(arc.angle, arc.at))
		_draw_arc(arc)
	draw_set_transform_matrix(world)
	for spark: Particle in _items.impacts:
		var fade := 1.0 - spark.age / spark.lifetime
		var point := spark.at + spark.velocity * spark.age
		var tip := point + spark.velocity * 0.07 * fade
		draw_line(point, tip, Color(spark.tint, fade * intensity), 2.0, true)
	for flash: Flash in _items.flashes:
		var fade := 1.0 - flash.age / flash.lifetime
		if flash.texture != null:
			draw_texture_rect(flash.texture, Rect2(flash.at - Vector2.ONE * 16, Vector2.ONE * 32), false, Color(Color.WHITE, fade * intensity))
		else:
			draw_circle(flash.at, 14 * fade, Color(flash.tint, fade * intensity * 0.5))
			for ray in 4:
				var axis := Vector2.from_angle(PI * 0.5 * ray + 0.4)
				_draw_spike(flash.at, axis * 20 * fade, Color(flash.tint, intensity))
	for text: Caption in _items.numbers:
		_draw_caption(text, text.at, 22, 42.0)
	for message: Caption in _items.dodges:
		draw_set_transform_matrix(world)
		var center := message.at + Vector2(0, -12)
		if message.age < 0.08:
			draw_circle(center, 24.0, Color(message.tint, 0.52 * (1.0 - message.age / 0.08)))
		if message.age < 0.18:
			var progress := message.age / 0.18
			draw_arc(center, 19 + progress * 30, 0, TAU, 48, Color(message.tint, 1.0 - progress), 3.0, true)
		_draw_caption(message, center + Vector2(0, -30), 17, 27.0)


func _draw_spike(at: Vector2, axis: Vector2, tint: Color) -> void:
	# Skip the subpixel tip before floating-point precision collapses the triangle.
	if axis.length_squared() < 1.0:
		return
	var side := axis.orthogonal() * 0.15
	draw_colored_polygon(PackedVector2Array([at - side, at + axis, at + side]), tint)


func _draw_arc(arc: Slash) -> void:
	var profile := arc.profile
	var radius := arc.sector[1].length()
	var visible_time := minf(arc.active, maxf(0.001, profile.slash_expand))
	var sweep := clampf(arc.age / visible_time, 0.0, 1.0)
	var fade := clampf((arc.lifetime - arc.age) / maxf(0.001, profile.slash_fade), 0.0, 1.0)
	if profile.slash_fade <= 0.0:
		fade = 1.0
	var strength := (0.35 + 0.65 * intensity) * fade
	var rim := arc.sector.slice(1)
	if profile.slash_texture != null:
		var uv := PackedVector2Array()
		for point in arc.sector:
			uv.append(point / (2.0 * radius) + Vector2.ONE * 0.5)
		draw_colored_polygon(arc.sector, Color(Color.WHITE, strength), uv, profile.slash_texture)
		return
	# The full rim is readable from entry. The inner crescent grows within that same sector.
	draw_polyline(rim, Color(arc.tint, 0.7 * strength), 2.0, true)
	var progress := 0.24 + 0.76 * (1.0 - pow(1.0 - sweep, 2))
	var stop := clampi(ceili(progress * (rim.size() - 1)), 1, rim.size() - 1)
	var edge := rim.slice(0, stop + 1)
	for i in stop:
		var t := float(i) / stop
		var next := float(i + 1) / stop
		var inner_a := rim[i] * (1.0 - 0.28 * sin(t * PI * 0.92))
		var inner_b := rim[i+1] * (1.0 - 0.28 * sin(next * PI * 0.92))
		var outer := Color(arc.tint, 0.98 * strength)
		var inner := Color(arc.tint, 0.05 * strength)
		if i == 0:
			draw_polygon(PackedVector2Array([rim[i], rim[i+1], inner_b]), PackedColorArray([outer, outer, inner]))
		else:
			draw_polygon(PackedVector2Array([rim[i], rim[i+1], inner_b, inner_a]), PackedColorArray([outer, outer, inner, inner]))
	draw_polyline(edge, Color(profile.slash_highlight_color, strength), 3.5, true)
	if sweep < 1.0:
		draw_circle(rim[stop], 4.0, Color(profile.slash_highlight_color, strength))


func _draw_caption(text: Caption, position_world: Vector2, size: int, rise: float) -> void:
	var font := ThemeDB.fallback_font
	var progress := text.age / text.lifetime
	var opacity := clampf((1.0 - progress) / 0.40, 0.0, 1.0)
	var zoom := 1.0 + maxf(0.0, 1.0 - text.age / 0.10) * 0.25
	var at := position_world + Vector2.UP * rise * progress
	var width := font.get_string_size(text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var start := Vector2(-width * 0.5, 0)
	# Keep labels at the edges visible even when the camera is clamped at the room boundary.
	var canvas := get_canvas_transform()
	var margin := Vector2(width * 0.5 + 4.0, size + 5.0) * zoom
	at = canvas.affine_inverse() * (canvas * at).clamp(margin, get_viewport_rect().size - margin)
	draw_set_transform_matrix(global_transform.affine_inverse() * Transform2D(0.0, Vector2.ONE * zoom, 0.0, at))
	draw_string_outline(font, start, text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(TEXT_OUTLINE, opacity))
	draw_string(font, start, text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(text.tint, opacity))
