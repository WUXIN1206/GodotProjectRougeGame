class_name EnemyDefinition
extends Resource

const AttackConfig = preload("res://game/combat/attacks/attack_definition.gd")

@export var id: StringName = &"melee_chaser"
@export var display_name: String = "Melee Chaser"
@export var max_health: float = 60.0
@export var move_speed: float = 180.0
@export var body_radius: float = 16.0
@export var detection_range: float = 360.0
@export var attack_trigger_range: float = 68.0
@export var attack_definition: AttackConfig

@export_group("Contact Damage")
@export var contact_damage_enabled: bool = false
@export var contact_damage: float = 8.0
@export var contact_damage_interval: float = 0.75
@export var contact_radius: float = 18.0
@export var contact_hit_flash_duration: float = 0.10

@export_group("Separation")
@export var separation_enabled: bool = true
@export var separation_radius: float = 48.0
@export var separation_strength: float = 0.5

@export_group("Death")
@export var death_visual_duration: float = 0.30


func is_valid() -> bool:
	return (
		not id.is_empty()
		and is_finite(max_health) and max_health > 0.0
		and is_finite(move_speed) and move_speed >= 0.0
		and is_finite(body_radius) and body_radius > 0.0
		and is_finite(detection_range) and detection_range > 0.0
		and is_finite(attack_trigger_range) and attack_trigger_range > 0.0
		and attack_definition != null and attack_definition.is_valid()
		and attack_definition.aim_lock_policy == AttackConfig.AimLockPolicy.ON_WINDUP
		and is_zero_approx(attack_definition.movement_multiplier)
		and is_finite(contact_damage) and contact_damage >= 0.0
		and is_finite(contact_damage_interval) and contact_damage_interval > 0.0
		and is_finite(contact_radius) and contact_radius > 0.0
		and (not contact_damage_enabled or contact_radius > body_radius)
		and is_finite(contact_hit_flash_duration) and contact_hit_flash_duration >= 0.0
		and is_finite(separation_radius) and separation_radius > 0.0
		and is_finite(separation_strength) and separation_strength >= 0.0 and separation_strength <= 1.0
		and is_finite(death_visual_duration) and death_visual_duration >= 0.0
	)
