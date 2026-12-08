extends Control

var _click_count: int = 0

@onready var _click_count_label: Label = %ClickCountLabel


func _on_test_connection_pressed() -> void:
	_click_count += 1
	_click_count_label.text = "Click count: %d" % _click_count
	print("Godot + Codex integration test | Click count: %d" % _click_count)
