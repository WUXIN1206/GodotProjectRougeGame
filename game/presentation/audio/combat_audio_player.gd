class_name CombatAudioPlayer
extends Node

enum Cue {
	SWORD_SWING = 1, SWORD_IMPACT, ENEMY_SWING, PLAYER_HURT, PERIODIC_HURT,
	DASH, DODGE, ENEMY_DEATH, PLAYER_DEATH,
}

const MAX_VOICES := 16
const MAX_PERIODIC_SOURCES := 128
const MERGE_WINDOW := 0.10
const BUS := &"SFX"
const STREAMS := {
	Cue.SWORD_SWING: preload("res://assets/audio/sfx/prototype/sword_swing.wav"),
	Cue.SWORD_IMPACT: preload("res://assets/audio/sfx/prototype/sword_impact.wav"),
	Cue.ENEMY_SWING: preload("res://assets/audio/sfx/prototype/enemy_swing.wav"),
	Cue.PLAYER_HURT: preload("res://assets/audio/sfx/prototype/player_hurt.wav"),
	Cue.PERIODIC_HURT: preload("res://assets/audio/sfx/prototype/periodic_hurt.wav"),
	Cue.DASH: preload("res://assets/audio/sfx/prototype/dash.wav"),
	Cue.DODGE: preload("res://assets/audio/sfx/prototype/dodge.wav"),
	Cue.ENEMY_DEATH: preload("res://assets/audio/sfx/prototype/enemy_death.wav"),
	Cue.PLAYER_DEATH: preload("res://assets/audio/sfx/prototype/player_death.wav"),
}
const PRIORITY := {
	Cue.PLAYER_DEATH: 6, Cue.PLAYER_HURT: 5, Cue.DODGE: 4, Cue.SWORD_IMPACT: 3,
	Cue.SWORD_SWING: 2, Cue.ENEMY_SWING: 2, Cue.DASH: 2, Cue.ENEMY_DEATH: 1, Cue.PERIODIC_HURT: 1,
}

var volume_linear := 0.70:
	set(value):
		volume_linear = clampf(value, 0.0, 1.0)
		for voice in _voices:
			if volume_linear <= 0.0:
				voice.stop()
			else:
				voice.volume_db = linear_to_db(volume_linear)

var counts: Dictionary[int, int] = {}
var _voices: Array[AudioStreamPlayer] = []
var _priorities: Array[int] = []
var _rng := RandomNumberGenerator.new()
var _periodic: Dictionary[int, float] = {}
var _dodge_remaining := 0.0


func _ready() -> void:
	# Reuse existing bus settings. Room volume only affects voices owned by this node.
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, BUS)
		AudioServer.add_bus_effect(index, AudioEffectLimiter.new())
	for i in MAX_VOICES:
		var voice := AudioStreamPlayer.new()
		voice.bus = BUS
		add_child(voice)
		_voices.append(voice)
		_priorities.append(0)


func _process(delta: float) -> void:
	_dodge_remaining = maxf(0.0, _dodge_remaining - delta)
	for source_id in _periodic.keys():
		_periodic[source_id] -= delta
		if _periodic[source_id] <= 0.000001:
			_periodic.erase(source_id)


func play_cue(cue: int, source_id: int = 0, override_stream: AudioStream = null) -> bool:
	if volume_linear <= 0.0 or not STREAMS.has(cue) or not is_inside_tree() or not is_node_ready():
		return false
	if cue == Cue.DODGE and _dodge_remaining > 0.000001:
		return false
	if cue == Cue.PERIODIC_HURT and (_periodic.has(source_id) or _periodic.size() >= MAX_PERIODIC_SOURCES):
		return false
	var index := _available_voice(PRIORITY[cue])
	if index == -1:
		return false
	if cue == Cue.PERIODIC_HURT:
		_periodic[source_id] = MERGE_WINDOW
	elif cue == Cue.DODGE:
		_dodge_remaining = MERGE_WINDOW
	var voice := _voices[index]
	voice.stop()
	voice.stream = override_stream if override_stream != null else STREAMS[cue]
	voice.volume_db = linear_to_db(volume_linear)
	voice.pitch_scale = 1.0
	if cue == Cue.SWORD_SWING or cue == Cue.ENEMY_SWING:
		voice.pitch_scale = _rng.randf_range(0.95, 1.05)
	elif cue == Cue.SWORD_IMPACT:
		voice.pitch_scale = _rng.randf_range(0.90, 1.10)
	_priorities[index] = PRIORITY[cue]
	voice.play()
	counts[cue] = counts.get(cue, 0) + 1
	return true


func _available_voice(priority: int) -> int:
	var candidate := -1
	for i in _voices.size():
		if not _voices[i].playing:
			return i
		if _priorities[i] < priority:
			candidate = i
			priority = _priorities[i]
	return candidate


func active_count() -> int:
	var playing := 0
	for voice in _voices:
		if voice.playing:
			playing += 1
	return playing


func _exit_tree() -> void:
	for voice in _voices:
		voice.stop()
	_periodic.clear()
	_dodge_remaining = 0.0
