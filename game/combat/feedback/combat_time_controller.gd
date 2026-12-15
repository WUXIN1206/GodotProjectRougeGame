class_name CombatTimeController
extends Node

signal freeze_changed(frozen: bool)

const LIMIT := 0.080

var enabled := true:
	set(value):
		enabled = value
		if not enabled:
			_pending = 0.0
			_steps_left = 0

var is_hit_stopped := false
var simulation_step := 0
var simulation_time := 0.0
var freeze_count := 0
var last_skipped_steps := 0
var last_elapsed_ms := 0.0
var last_request := 0.0
var last_source := ""
var hit_stop_remaining := 0.0
var ended := false

var _pending := 0.0
var _steps_left := 0
var _started_usec := 0


func _ready() -> void:
	process_physics_priority = -100


func request_stop(duration: float, source: String = "") -> void:
	if ended or not enabled or is_hit_stopped or not is_finite(duration) or duration <= _pending:
		return
	_pending = minf(duration, LIMIT)
	last_source = source


func _physics_process(delta: float) -> void:
	# Resolve the previous batch before any participant starts its next simulation step.
	if ended:
		return
	if _pending > 0.0:
		last_request = _pending
		_pending = 0.0
		_steps_left = mini(maxi(1, roundi(last_request / delta)), floori(LIMIT / delta))
		if _steps_left > 0:
			freeze_count += 1
			last_skipped_steps = 0
			_started_usec = Time.get_ticks_usec()
			is_hit_stopped = true
			freeze_changed.emit(true)
	if _steps_left > 0:
		hit_stop_remaining = _steps_left * delta
		_steps_left -= 1
		last_skipped_steps += 1
		return
	_release()
	simulation_step += 1
	simulation_time += delta


func _release() -> void:
	if is_hit_stopped:
		last_elapsed_ms = (Time.get_ticks_usec() - _started_usec) / 1000.0
		is_hit_stopped = false
		hit_stop_remaining = 0.0
		freeze_changed.emit(false)


func finish() -> void:
	ended = true
	_pending = 0.0
	_steps_left = 0
	_release()


func _exit_tree() -> void:
	finish()
