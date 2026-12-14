class_name DashDefinition
extends Resource

@export_range(0.01, 1000.0, 0.01, "or_greater") var distance: float = 150.0
@export_range(0.001, 5.0, 0.001, "or_greater") var duration: float = 0.15
@export_range(0.0, 5.0, 0.001, "or_greater") var invulnerability_start: float = 0.0
@export_range(0.0, 5.0, 0.001, "or_greater") var invulnerability_duration: float = 0.12
@export_range(1, 10, 1, "or_greater") var max_charges: int = 1
@export_range(0.0, 10.0, 0.001, "or_greater") var recharge_duration: float = 0.80
@export var can_pass_enemies: bool = false


func is_valid() -> bool:
	return (
		is_finite(distance) and distance > 0.0 and is_finite(duration) and duration > 0.0
		and is_finite(distance / duration) and not can_pass_enemies
		and is_finite(invulnerability_start) and invulnerability_start >= 0.0
		and is_finite(invulnerability_duration) and invulnerability_duration >= 0.0
		and invulnerability_start + invulnerability_duration <= duration + 1.0e-9
		and max_charges > 0 and is_finite(recharge_duration) and recharge_duration >= 0.0
	)
