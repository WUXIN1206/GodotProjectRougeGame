extends PanelContainer

const Feedback = preload("res://game/combat/feedback/combat_feedback_controller.gd")

var _rows := VBoxContainer.new()


func bind_feedback(feedback: Feedback) -> void:
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("10232bf2")
	panel.set_content_margin_all(10)
	panel.set_corner_radius_all(6)
	add_theme_stylebox_override("panel", panel)
	add_child(_rows)
	_rows.add_theme_constant_override("separation", 3)
	var title := Label.new()
	title.text = "COMBAT  /  FEEDBACK"
	title.add_theme_font_size_override("font_size", 13)
	title.modulate = Color("a1dfd7")
	_rows.add_child(title)
	_slider("Effects", feedback.effects, &"intensity")
	_slider("Shake", feedback.shake, &"strength")
	_slider("SFX", feedback.audio, &"volume_linear")
	_toggle("HitStop", "Hit stop", feedback.clock, &"enabled")
	_toggle("Numbers", "Damage numbers", feedback.effects, &"numbers_enabled")
	_toggle("Trails", "Dash trails", feedback.effects, &"trails_enabled")


func _slider(caption: String, target: Node, property: StringName) -> void:
	var row := HBoxContainer.new()
	_rows.add_child(row)
	var label := Label.new()
	label.custom_minimum_size.x = 53
	label.text = caption
	label.add_theme_font_size_override("font_size", 14)
	row.add_child(label)
	var slider := HSlider.new()
	slider.name = caption
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.focus_mode = FOCUS_NONE
	slider.value = roundf(100.0 * target.get(property))
	slider.scrollable = false
	row.add_child(slider)
	var percent := Label.new()
	percent.custom_minimum_size.x = 42
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	percent.add_theme_font_size_override("font_size", 14)
	percent.text = "%d%%" % slider.value
	row.add_child(percent)
	slider.value_changed.connect(func(value: float) -> void:
		target.set(property, value / 100.0)
		percent.text = "%d%%" % value
	)


func _toggle(id: String, caption: String, target: Node, property: StringName) -> void:
	var button := CheckButton.new()
	button.name = id
	button.text = caption
	button.add_theme_font_size_override("font_size", 14)
	button.focus_mode = FOCUS_NONE
	button.button_pressed = target.get(property)
	button.toggled.connect(func(on: bool) -> void: target.set(property, on))
	_rows.add_child(button)
