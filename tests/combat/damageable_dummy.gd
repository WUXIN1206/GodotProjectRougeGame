extends Node2D

const Health = preload("res://game/actors/components/health_component.gd")
const Result = preload("res://game/combat/damage/damage_result.gd")
const BODY_COLOR := Color("b277bc")
const DEAD_COLOR := Color("695d72")

@export var display_name: String = "Dummy"

var hit_count: int = 0
var death_count: int = 0
var last_damage: Result

@onready var health: Health = $HealthComponent
@onready var _body: Polygon2D = $Body
@onready var _flash: Timer = $HitFlash
@onready var _label: Label = $Caption
@onready var _bar: ProgressBar = $HealthBar


func _ready() -> void:
	health.health_changed.connect(_on_health_changed)
	health.damage_received.connect(_on_damaged)
	health.died.connect(_on_died)
	_flash.timeout.connect(_restore_color)
	_restore_color()
	_on_health_changed(health.current_health, health.max_health)


func reset_target() -> void:
	_flash.stop()
	hit_count = 0
	death_count = 0
	last_damage = null
	health.reset_health()
	_restore_color()


func _on_health_changed(current: float, maximum: float) -> void:
	_bar.value = current / maximum
	_label.text = "%s  %d HP" % [display_name, ceili(current)]


func _on_damaged(result: Result) -> void:
	hit_count += 1
	last_damage = result
	if not health.is_dead and result.context != null and result.context.hit_flash_duration > 0.0:
		_body.color = Color.WHITE
		_flash.start(result.context.hit_flash_duration)


func _process(_delta: float) -> void:
	if not _flash.is_stopped() and not health.is_dead:
		_body.color = BODY_COLOR.lerp(Color.WHITE, _flash.time_left / _flash.wait_time)


func _on_died(_result: Result) -> void:
	death_count += 1
	_flash.stop()
	_restore_color()


func _restore_color() -> void:
	_body.color = DEAD_COLOR if health.is_dead else BODY_COLOR
