class_name CombatFeedbackProfile
extends Resource

# Shared, read-only during play. Ordinary body flash duration stays on the damage source.
@export_group("Slash")
@export var slash_color := Color("e8bd69")
@export var slash_highlight_color := Color("fff0d1")
@export_range(0.001, 1.0, 0.001) var slash_expand: float = 0.06
@export_range(0.0, 1.0, 0.001) var slash_fade: float = 0.08
## Optional arc art, centred at the origin, facing +X and cropped to the configured sector.
@export var slash_texture: Texture2D
@export var attack_sound: AudioStream

@export_group("Impact")
@export var impact_color := Color("fff0d1")
@export_range(0, 128) var impact_particle_count: int = 8
@export var impact_particle_lifetime := Vector2(0.15, 0.25)
@export var impact_particle_speed := Vector2(100, 180)
@export_range(0.0, 360.0) var impact_scatter: float = 100.0
@export_range(0.0, 1.0, 0.001) var impact_flash_duration: float = 0.05
@export var impact_texture: Texture2D
@export var impact_sound: AudioStream

@export_group("Timing and camera")
@export var hit_stop_enabled: bool = false
@export_range(0.0, 0.08, 0.001) var hit_stop_duration: float = 0.0
@export_range(0.0, 6.0, 0.1) var shake_amplitude: float = 0.0
@export_range(0.0, 1.0, 0.001) var shake_duration: float = 0.0
