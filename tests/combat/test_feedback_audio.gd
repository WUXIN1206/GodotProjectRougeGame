extends SceneTree

const Audio = preload("res://game/presentation/audio/combat_audio_player.gd")
const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")
const Cue = Audio.Cue

var _audio: Audio
var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_audio = Audio.new()
	root.add_child(_audio)
	_check(AudioServer.get_bus_index(Audio.BUS) >= 0 and is_equal_approx(_audio.volume_linear, 0.70),
		"SFX bus and default volume")
	_test_clips()
	_test_limits()
	_test_priority_and_pitch()
	await _test_freeze_and_release()
	print("M1-F audio checks: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_clips() -> void:
	var hashes := {}
	for id in range(1, 10):
		var stream := Audio.STREAMS[id] as AudioStreamWAV
		_check(stream != null and stream.get_length() > 0.1 and stream.mix_rate == 44100,
			"imported WAV %d" % id)
		# Check the original PCM independently of the project's import compression.
		var pcm := AudioStreamWAV.load_from_file(stream.resource_path).data
		var peak := 0
		for i in range(0, pcm.size(), 2):
			peak = maxi(peak, absi(pcm.decode_s16(i)))
		hashes[pcm.hex_encode().sha256_text()] = true
		_check(pcm.decode_s16(0) == 0 and pcm.decode_s16(pcm.size() - 2) == 0
			and peak > 1000 and peak < 11000, "PCM headroom and envelope %d" % id)
		_check(_audio.play_cue(id) and _audio.counts[id] == 1, "cue %d starts" % id)
		var voice := _audio.get_child(id - 1) as AudioStreamPlayer
		_check(voice.playing and voice.stream == stream and voice.bus == Audio.BUS
			and is_equal_approx(db_to_linear(voice.volume_db), 0.70), "routing %d" % id)
		print("SFX%02d %s %.3f s PCM peak %.3f" % [id, stream.resource_path, stream.get_length(), peak / 32767.0])
	_check(hashes.size() == 9, "nine distinct PCM buffers")
	_audio.volume_linear = 0.25
	_check(is_equal_approx(db_to_linear(_audio.get_child(0).volume_db), 0.25), "live voice gain")
	_audio.volume_linear = 0.0
	_check(_audio.active_count() == 0 and not _audio.play_cue(Cue.DASH), "mute current and future sounds")
	_audio.volume_linear = 0.7


func _test_limits() -> void:
	# Isolate the presentation clock at both edges of the 100 ms merge window.
	_audio._process(0.099)
	_check(not _audio.play_cue(Cue.DODGE, 901), "merge immunity from a different source")
	_check(not _audio.play_cue(Cue.PERIODIC_HURT, 0), "limit same source")
	_check(_audio.play_cue(Cue.PERIODIC_HURT, 901), "independent periodic source")
	_audio._process(0.001)
	_check(_audio.play_cue(Cue.DODGE, 902), "immunity reopens at 100 ms")
	_check(_audio.play_cue(Cue.PERIODIC_HURT, 0)
		and not _audio.play_cue(Cue.PERIODIC_HURT, 901), "independent presentation clocks")
	_audio._process(0.1)
	_check(_audio._periodic.is_empty(), "expire old source IDs")
	_audio.volume_linear = 0.0
	_audio.volume_linear = 0.7


func _test_priority_and_pitch() -> void:
	for i in 128:
		_audio.play_cue(Cue.ENEMY_DEATH)
	_check(_audio.get_child_count() == 16 and _audio.active_count() == 16, "voice cap")
	_check(_audio.play_cue(Cue.PLAYER_DEATH) and _audio.active_count() == 16,
		"replace low priority at saturation")
	for i in 16:
		_audio.play_cue(Cue.PLAYER_DEATH)
	_check(not _audio.play_cue(Cue.ENEMY_DEATH) and not _audio.play_cue(Cue.PLAYER_HURT),
		"protect player death")
	var valid := true
	for i in 32:
		_audio.volume_linear = 0.0
		_audio.volume_linear = 1.0
		for id in [Cue.SWORD_SWING, Cue.ENEMY_SWING, Cue.SWORD_IMPACT]:
			valid = _audio.play_cue(id) and valid
		var sword: float = _audio.get_child(0).pitch_scale
		var enemy: float = _audio.get_child(1).pitch_scale
		var impact: float = _audio.get_child(2).pitch_scale
		valid = valid and absf(sword - 1.0) <= 0.05 and absf(enemy - 1.0) <= 0.05 and absf(impact - 1.0) <= 0.1
	_check(valid, "swing and impact pitch across 32 batches")
	_audio.volume_linear = 0.0
	_audio.volume_linear = 0.7


func _test_freeze_and_release() -> void:
	var clock := Clock.new()
	root.add_child(clock)
	var replacement := Audio.STREAMS[Cue.PLAYER_DEATH] as AudioStream
	_check(_audio.play_cue(Cue.SWORD_SWING, 0, replacement), "stream override")
	var voice := _audio.get_child(0) as AudioStreamPlayer
	var pitch := voice.pitch_scale
	clock.request_stop(0.035)
	await physics_frame
	await physics_frame
	_check(clock.is_hit_stopped and voice.stream == replacement and voice.playing
		and not voice.stream_paused and pitch == voice.pitch_scale, "unpaused voice and stable pitch during hit stop")
	clock.queue_free()
	_audio.queue_free()
	await process_frame
	await process_frame
	_check(not is_instance_valid(voice), "voice released with room")
	var next := Audio.new()
	root.add_child(next)
	_check(next.counts.is_empty() and next.active_count() == 0, "no inherited sounds")
	# The headless audio driver mixes in real time even under --fixed-fps.
	next.play_cue(Cue.PERIODIC_HURT)
	OS.delay_msec(230)
	await process_frame
	await process_frame
	_check(next.active_count() == 0, "130 ms cue ends on the audio clock")
	next.queue_free()


func _check(ok: bool, title: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error(title)
