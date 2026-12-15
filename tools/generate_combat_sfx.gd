extends SceneTree

# 原创临时音效，只用振荡器和固定种子噪声合成，不读取外部采样。
# godot_console.exe --headless --path . --script res://tools/generate_combat_sfx.gd
const DIRECTORY := "res://assets/audio/sfx/prototype/"
const RATE := 44100
# 文件名、时长（秒）、线性峰值。给同时挥刀与多敌人命中留出混音余量。
const CLIPS := [
	["sword_swing", 0.16, 0.23],
	["sword_impact", 0.22, 0.32],
	["enemy_swing", 0.27, 0.23],
	["player_hurt", 0.25, 0.28],
	["periodic_hurt", 0.13, 0.15],
	["dash", 0.21, 0.22],
	["dodge", 0.28, 0.21],
	["enemy_death", 0.38, 0.18],
	["player_death", 0.92, 0.28],
]


func _initialize() -> void:
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK:
		push_error("Cannot create " + DIRECTORY)
		quit(1)
		return
	for index in CLIPS.size():
		var clip: Array = CLIPS[index]
		var sound := AudioStreamWAV.new()
		sound.format = AudioStreamWAV.FORMAT_16_BITS
		sound.mix_rate = RATE
		sound.data = _synthesize(index + 1, clip[1], clip[2])
		var path := DIRECTORY + str(clip[0]) + ".wav"
		var error := sound.save_to_wav(path)
		if error != OK:
			push_error("%s: %s" % [path, error_string(error)])
			quit(1)
			return
		print("%s  %d samples" % [path, sound.data.size() / 2])
	quit()


func _synthesize(cue: int, duration: float, peak: float) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = 47020 + cue
	var samples := PackedFloat32Array()
	samples.resize(roundi(duration * RATE))
	var high := 0.0
	var low := 0.0
	var amplitude := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		var u := float(i) / (samples.size() - 1)
		var noise := rng.randf_range(-1.0, 1.0)
		# 两个截止频率随时间下降的低通，取差产生扫频噪声。
		high += (noise - high) * lerpf(0.78, 0.08, u)
		low += (noise - low) * lerpf(0.12, 0.015, u)
		var edge := high - low
		var sample := 0.0
		match cue:
			1: # 快速破空并带有锐利的高频尾音
				sample = (edge + 0.12 * _sweep(t, 2600, -11000)) * sin(PI * pow(u, 0.62))
			2: # 短瞬态叠加快速下沉的低频
				sample = 1.5 * edge * exp(-110 * t) + sin(TAU * (72 * t + 3 * (1 - exp(-60 * t)))) * exp(-18 * t)
			3: # 更慢、更低的挥击声
				sample = (low * 2 + 0.19 * _sweep(t, 360, -950)) * sin(PI * u)
			4: # 两个紧邻的下行音加噪声起音
				sample = (0.6 * _sweep(t, 425, -1100) + 0.4 * _sweep(t, 458, -1140) + edge) * exp(-12 * t)
			5:
				sample = (0.45 * edge + _sweep(t, 650, -2700)) * exp(-30 * t)
			6: # 以气流为主，不叠加音调
				sample = (1.6 * low + 0.4 * edge) * sin(PI * pow(u, 0.45))
			7: # 纯五度短铃
				sample = (sin(TAU * 1320 * t) + 0.55 * sin(TAU * 1980 * t)) * exp(-15 * t)
			8:
				sample = (edge + 0.25 * _sweep(t, 230, -440)) * exp(-5 * t)
			9: # 低音和弦下降，保留较长余韵
				sample = (_sweep(t, 124, -58) + 0.5 * _sweep(t, 186, -87) + 0.25 * low) * exp(-3 * t)
		samples[i] = sample * smoothstep(0.0, 0.003, t) * smoothstep(0.0, 0.032, (1 - u) * duration)
		amplitude = maxf(amplitude, absf(samples[i]))
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i in samples.size():
		pcm.encode_s16(i * 2, roundi(samples[i] * 32767 * peak / amplitude))
	return pcm


func _sweep(t: float, start_hz: float, hz_per_second: float) -> float:
	return sin(TAU * (start_hz + 0.5 * hz_per_second * t) * t)
