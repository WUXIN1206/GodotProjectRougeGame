class_name AttackDefinition
extends Resource

enum InputMode { CLICK, CLICK_AND_HOLD }
enum AimLockPolicy { ON_ACTIVE, ON_WINDUP }

const Context = preload("res://game/combat/damage/damage_context.gd")
const FeedbackProfile = preload("res://game/combat/feedback/combat_feedback_profile.gd")
const MIN_ACTIVE_DURATION: float = 0.001

@export_range(1.0, 1024.0, 1.0, "or_greater") var attack_range: float = 96.0
@export_range(1.0, 180.0, 1.0) var attack_angle: float = 100.0
@export_range(0.0, 10.0, 0.001, "or_greater") var windup_duration: float = 0.10
@export_range(0.001, 10.0, 0.001, "or_greater") var active_duration: float = 0.10
@export_range(0.0, 10.0, 0.001, "or_greater") var recovery_duration: float = 0.20
@export_range(0.0, 10.0, 0.001, "or_greater") var cooldown_duration: float = 0.0
@export_range(0.0, 1.0, 0.01) var movement_multiplier: float = 0.60
@export_range(0, 1) var input_buffer_capacity: int = 1
@export var input_mode: InputMode = InputMode.CLICK_AND_HOLD
@export var aim_lock_policy: AimLockPolicy = AimLockPolicy.ON_ACTIVE
@export_range(0.0, 100.0, 0.1, "or_greater") var base_damage: float = 20.0
@export var damage_type: Context.DamageType = Context.DamageType.MELEE
@export var feedback_profile: FeedbackProfile
@export_range(0.0, 1.0, 0.01, "or_greater") var hit_flash_duration: float = 0.10

@export_group("Dash Cancellation")
@export var can_dash_cancel_windup: bool = false
@export var can_dash_cancel_active: bool = false
@export var can_dash_cancel_recovery: bool = false


func is_valid() -> bool:
	return (
		is_finite(attack_range) and attack_range >= 1.0
		and is_finite(attack_angle) and attack_angle >= 1.0 and attack_angle <= 180.0
		and is_finite(windup_duration) and windup_duration >= 0.0
		and is_finite(active_duration) and active_duration >= MIN_ACTIVE_DURATION
		and is_finite(recovery_duration) and recovery_duration >= 0.0
		and is_finite(cooldown_duration) and cooldown_duration >= 0.0
		and movement_multiplier >= 0.0 and movement_multiplier <= 1.0
		and input_buffer_capacity >= 0 and input_buffer_capacity <= 1
		and input_mode in [InputMode.CLICK, InputMode.CLICK_AND_HOLD]
		and aim_lock_policy in [AimLockPolicy.ON_ACTIVE, AimLockPolicy.ON_WINDUP]
		and is_finite(base_damage) and base_damage >= 0.0
		and damage_type == Context.DamageType.MELEE
		and is_finite(hit_flash_duration) and hit_flash_duration >= 0.0
	)
