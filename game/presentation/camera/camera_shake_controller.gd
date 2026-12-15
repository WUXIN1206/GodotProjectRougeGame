class_name CameraShakeController
extends Node2D

const MAX_OFFSET := 6.0
const MAX_PULSES := 8

var strength := 1.0:
	set(value):
		strength = clampf(value, 0.0, 1.0)
		if strength == 0.0:
			clear()
var offset_px := Vector2.ZERO
var request_count := 0
var peak_px := 0.0

var _camera: Camera2D
var _rng := RandomNumberGenerator.new()
var _pulses: Array[Dictionary] = []
var _applied := false


func bind_camera(camera: Camera2D) -> void:
	_camera = camera
	RenderingServer.frame_pre_draw.connect(_render)


func kick(direction: Vector2, amplitude: float, duration: float) -> void:
	if strength <= 0.0 or amplitude <= 0.0 or duration <= 0.0:
		return
	if _pulses.size() == MAX_PULSES:
		_pulses.pop_front()
	_pulses.append({"axis": direction.normalized(), "amplitude": amplitude, "duration": duration, "age": 0.0})
	request_count += 1


func _process(delta: float) -> void:
	if _pulses.is_empty():
		offset_px = Vector2.ZERO
		return
	var total := Vector2.ZERO
	for i in range(_pulses.size() - 1, -1, -1):
		var pulse := _pulses[i]
		var t: float = pulse.age / pulse.duration
		var noise := Vector2.from_angle(_rng.randf() * TAU) * 0.24 * sin(PI * t)
		var wave: Vector2 = pulse.axis * cos(t * 3.0 * PI) + noise
		total += wave.limit_length() * pulse.amplitude * (1.0 - t) * (1.0 - t)
		pulse.age += delta
		if pulse.age >= pulse.duration:
			_pulses.remove_at(i)
	offset_px = bounded_offset(total.limit_length(MAX_OFFSET) * strength)
	peak_px = maxf(peak_px, offset_px.length())


func bounded_offset(requested: Vector2) -> Vector2:
	if not is_instance_valid(_camera):
		return Vector2.ZERO
	var canvas := get_viewport().canvas_transform
	var view := get_viewport_rect().size
	var start := canvas * Vector2(_camera.limit_left, _camera.limit_top)
	var end := canvas * Vector2(_camera.limit_right, _camera.limit_bottom)
	return requested.limit_length(MAX_OFFSET).clamp((view - end).min(Vector2.ZERO), (-start).max(Vector2.ZERO))


func _render() -> void:
	if offset_px.is_zero_approx() and not _applied:
		return
	# Translate only the rendered world canvas in reference viewport pixels.
	# Camera2D, Viewport.canvas_transform, UI layers and input stay in logical space.
	offset_px = bounded_offset(offset_px)
	var viewport := get_viewport()
	var transform := viewport.canvas_transform.translated(offset_px)
	RenderingServer.viewport_set_canvas_transform(viewport.get_viewport_rid(), get_world_2d().canvas, transform)
	_applied = not offset_px.is_zero_approx()


func clear() -> void:
	_pulses.clear()
	offset_px = Vector2.ZERO
	if _applied and is_inside_tree():
		_render()


func _exit_tree() -> void:
	clear()
	if RenderingServer.frame_pre_draw.is_connected(_render):
		RenderingServer.frame_pre_draw.disconnect(_render)
