extends RefCounted

const DamageContext = preload("res://game/combat/damage/damage_context.gd")

var context: DamageContext
var accepted: bool = false
var rejection_reason: StringName = &""
var resolved_damage: float = 0.0
var applied_damage: float = 0.0
var overkill_damage: float = 0.0
var health_before: float = 0.0
var health_after: float = 0.0
var killed: bool = false
