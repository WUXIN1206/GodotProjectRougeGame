extends RefCounted

enum DamageType { MELEE, AREA_TICK, CONTACT }

var source: Node2D
var source_id: int = 0
var target: Node2D
var attack_id: int = 0
var base_damage: float = 0.0
var damage_type: DamageType = DamageType.MELEE
var attack_direction: Vector2 = Vector2.RIGHT
var hit_flash_duration: float = 0.0
