extends Node

const MAIN_MENU: PackedScene = preload("res://game/ui/menus/main_menu.tscn")
const PROTOTYPE_ROOM: PackedScene = preload("res://game/world/rooms/prototype_room.tscn")
const PrototypeRoom = preload("res://game/world/rooms/prototype_room.gd")

@onready var _screen_host: Control = $ScreenHost

var _current_screen: Node


func _ready() -> void:
	_show_main_menu()


func _show_main_menu() -> void:
	var menu := MAIN_MENU.instantiate() as Control
	var start_button := menu.get_node("%StartPrototype") as Button
	var exit_button := menu.get_node("%ExitGame") as Button
	start_button.pressed.connect(_show_prototype_room, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	exit_button.pressed.connect(_exit_game)
	_replace_screen(menu)
	start_button.grab_focus()


func _show_prototype_room() -> void:
	var room := PROTOTYPE_ROOM.instantiate() as PrototypeRoom
	var back_button := room.get_node("%BackToMenu") as Button
	room.menu_requested.connect(_show_main_menu, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	room.restart_requested.connect(_show_prototype_room, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	_replace_screen(room)
	back_button.grab_focus()


func _replace_screen(screen: Node) -> void:
	if _current_screen != null:
		_screen_host.remove_child(_current_screen)
		_current_screen.queue_free()
	_current_screen = screen
	_screen_host.add_child(screen)


func _exit_game() -> void:
	get_tree().quit()
