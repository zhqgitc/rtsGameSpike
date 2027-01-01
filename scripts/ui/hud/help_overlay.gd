class_name HelpOverlay
extends Control
## Toggleable F1 reference overlay explaining controls, faction rules and heroes.

var _faction: StringName = &""


func setup(faction: StringName) -> void:
	_faction = faction
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(_on_dim_input)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HudStyle.panel_box(_faction))
	panel.custom_minimum_size = Vector2(680, 0)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Controls & Quick Guide"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_label(title, _faction, 26)
	header.add_child(title)

	var close := Button.new()
	close.text = "Close (Esc / F1)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle)
	header.add_child(close)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 32)
	grid.add_theme_constant_override("v_separation", 12)
	column.add_child(grid)

	_add_section(grid, "Camera & HUD",
		"WASD / Arrows / Edges: pan\nMouse wheel: zoom\nRight-drag: grab map\nMinimap L-click/drag: jump\nTab: next idle worker\nM: mute / unmute sound\nF1: toggle this help")
	_add_section(grid, "Selection & Orders",
		"L-click / drag: select own units\nShift + L-click/drag: add\nCtrl + L-click: select all of type\nR-click ground / deposit / site: act\nR-click enemy: attack\nCtrl + R-click: attack-move")
	_add_section(grid, "Building & Training",
		"Worker selected: 1, 2, 3 build\n  L-click places, R-click / Esc cancels\nProduction building: 1, 2, 3 train\n  Shift + number: Plan batch (Collectivists)\nDestroy the enemy HQ to win.")
	_add_section(grid, "Factions & Heroes",
		"Collectivists: cheap masses, Manpower\n  cap (Dormitories), Plan discounts,\n  build inside planned zone.\nLibertarians: Capital from Markets,\n  Workshop unlocks Freeholders & El Javo.\n★ El Javo: chainsaw hero, cleaves &\n  shreds buildings, allies hold firm.")


func toggle() -> void:
	visible = not visible
	var sound := SoundFX.find(get_tree())
	if sound != null:
		sound.play_ui(&"ui_click")


func _add_section(parent: Control, heading: String, body_text: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var h := Label.new()
	h.text = heading
	HudStyle.style_label(h, _faction, 18)
	box.add_child(h)
	var body := Label.new()
	body.text = body_text
	HudStyle.style_label(body, _faction, 15)
	box.add_child(body)
	parent.add_child(box)


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		toggle()
		accept_event()
