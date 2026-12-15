class_name CombatFeedbackController
extends Node

const Effects = preload("res://game/presentation/vfx/combat_effects.gd")
const Audio = preload("res://game/presentation/audio/combat_audio_player.gd")
const Shake = preload("res://game/presentation/camera/camera_shake_controller.gd")
const Clock = preload("res://game/combat/feedback/combat_time_controller.gd")
const Player = preload("res://game/actors/player/player.gd")
const Weapon = preload("res://game/build/weapons/weapon_controller.gd")
const Enemy = preload("res://game/actors/enemies/enemy_controller.gd")
const EnemyAttack = preload("res://game/actors/enemies/enemy_attack_controller.gd")
const Resolver = preload("res://game/combat/damage/damage_resolver.gd")
const Context = preload("res://game/combat/damage/damage_context.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const Profile = preload("res://game/combat/feedback/combat_feedback_profile.gd")

var clock: Clock
var _player: Player
var _weapon: Weapon
var _last_impact: Dictionary[int, int] = {}

@onready var effects: Effects = $CombatEffects
@onready var audio: Audio = $CombatAudioPlayer
@onready var shake: Shake = $CameraShakeController


func bind_room(player: Player, resolver: Resolver, time: Clock, camera: Camera2D) -> void:
	clock = time
	_player = player
	_weapon = player.get_node("WeaponController")
	shake.bind_camera(camera)
	effects.bind_player(player)
	time.freeze_changed.connect(_freeze)
	_weapon.phase_changed.connect(_player_phase)
	resolver.damage_dealt.connect(_damage)
	resolver.damage_blocked.connect(_blocked)
	player.dash.dash_started.connect(_dash)
	player.health.died.connect(_player_death)


func bind_enemy(enemy: Enemy) -> void:
	var attack: EnemyAttack = enemy.get_node("AttackController")
	attack.phase_changed.connect(_enemy_phase.bind(enemy, attack))
	enemy.health.died.connect(_enemy_death.bind(enemy, attack))


func _freeze(frozen: bool) -> void:
	effects.frozen = frozen


func _player_phase(_id: int, phase: int) -> void:
	if phase == Weapon.State.ACTIVE:
		var config := _weapon.attack_definition
		effects.slash(_weapon.attack_origin, _weapon.attack_direction, config)
		var profile := config.feedback_profile
		audio.play_cue(Audio.Cue.SWORD_SWING, 0, profile.attack_sound if profile else null)


func _enemy_phase(phase: int, enemy: Enemy, attack: EnemyAttack) -> void:
	if phase == EnemyAttack.Phase.ACTIVE:
		var config := enemy.definition.attack_definition
		effects.slash(attack, attack.attack_direction, config)
		var profile := config.feedback_profile
		audio.play_cue(Audio.Cue.ENEMY_SWING, 0, profile.attack_sound if profile else null)


func _damage(result: Result) -> void:
	if not result.accepted or result.applied_damage <= 0.0:
		return
	var context := result.context
	var at := context.target.global_position
	var hurt := context.target == _player
	effects.damage_number(at, result.resolved_damage, hurt)
	if context.damage_type != Context.DamageType.MELEE:
		if hurt:
			audio.play_cue(Audio.Cue.PERIODIC_HURT, context.source_id)
		return
	if context.source == _player:
		_player_impact(context, at, _weapon.attack_definition.feedback_profile)
	elif hurt:
		var profile: Profile
		if context.source is Enemy:
			profile = context.source.definition.attack_definition.feedback_profile
		audio.play_cue(Audio.Cue.PLAYER_HURT, context.source_id, profile.impact_sound if profile else null)
		if profile != null:
			shake.kick(context.attack_direction, profile.shake_amplitude, profile.shake_duration)


func _player_impact(context: Context, at: Vector2, profile: Profile) -> void:
	if profile == null:
		return
	var direction := context.attack_direction
	# Approximate the near side of the body. The sector query supplies no contact point.
	var contact := at + at.direction_to(_weapon.attack_origin.global_position) * 10.0 + Vector2.UP * 10.0
	effects.impact(contact, direction, profile)
	# One monotonic watermark per local player, independent of the freeze lifetime.
	if context.attack_id <= _last_impact.get(context.source_id, 0):
		return
	_last_impact[context.source_id] = context.attack_id
	audio.play_cue(Audio.Cue.SWORD_IMPACT, context.source_id, profile.impact_sound)
	shake.kick(direction, profile.shake_amplitude, profile.shake_duration)
	if profile.hit_stop_enabled:
		clock.request_stop(profile.hit_stop_duration, "%d/%d" % [context.source_id, context.attack_id])


func _blocked(result: Result) -> void:
	if result.rejection_reason == &"invulnerable" and result.context.target == _player:
		effects.dodge(_player.global_position)
		audio.play_cue(Audio.Cue.DODGE)


func _dash() -> void:
	audio.play_cue(Audio.Cue.DASH)


func _enemy_death(_result: Result, enemy: Enemy, attack: EnemyAttack) -> void:
	effects.cancel_slash(attack)
	effects.death(enemy.global_position)
	audio.play_cue(Audio.Cue.ENEMY_DEATH)


func _player_death(_result: Result) -> void:
	effects.clear_slashes()
	audio.play_cue(Audio.Cue.PLAYER_DEATH)


func _exit_tree() -> void:
	_last_impact.clear()
