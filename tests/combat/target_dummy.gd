extends Node2D

const BODY_COLOR := Color("d98566")
const HIT_COLOR := Color("ffeec9")

@export var display_name: String = "Target"

var hit_count: int = 0
var last_attack_id: int = 0

@onready var _body: Polygon2D = $Body
@onready var _readout: Label = $Readout
@onready var _hit_flash: Timer = $HitFlash


func _ready() -> void:
	_hit_flash.timeout.connect(_restore_body_color)
	_restore_body_color()
	_update_readout()


func record_hit(attack_id: int) -> void:
	hit_count += 1
	last_attack_id = attack_id
	_body.color = HIT_COLOR
	_hit_flash.start()
	_update_readout()


func _restore_body_color() -> void:
	_body.color = BODY_COLOR


func _update_readout() -> void:
	_readout.text = "%s  ·  %d" % [display_name, hit_count]
