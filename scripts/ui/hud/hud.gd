class_name Hud
extends CanvasLayer
## The player's heads-up display, styled for their faction: resource bar along
## the top, selection panel at the bottom centre (with the production queue for
## buildings) and the command card at the bottom right. Hidden until a
## faction is chosen.

const REFRESH_INTERVAL := 0.15
const QUEUE_SLOT_SIZE := Vector2(46, 46)

var _faction: StringName = &""
var _materials: Label
var _second: Label
var _idle_button: Button
var _mute_button: Button
var _help_button: Button
var _help_overlay: HelpOverlay
var _day: Label
var _selection_panel: PanelContainer
var _title: Label
var _hp_bar: ProgressBar
var _detail: Label
var _queue_row: HBoxContainer
var _queue_slots: Array[Dictionary] = []
var _card: CommandCard
var _since_refresh: float = 0.0
var _idle_cursor: int = 0
var _was_pop_full: bool = false

@onready var _session: Session = get_node("../Session")
@onready var _selection: SelectionController = get_node("../SelectionController")
@onready var _placer: BuildPlacer = get_node("../BuildPlacer")
@onready var _economy: Economy = get_node("../Economy")


func _ready() -> void:
	layer = 1
	visible = false
	_session.faction_chosen.connect(_on_faction_chosen)


func _process(delta: float) -> void:
	if not visible:
		return
	_since_refresh += delta
	if _since_refresh >= REFRESH_INTERVAL:
		_since_refresh = 0.0
		_refresh_resources()
		_refresh_selection()
		_card.refresh()


func _on_faction_chosen(faction: StringName) -> void:
	_faction = faction
	_build_resource_bar()
	_build_selection_panel()
	_card = CommandCard.new()
	add_child(_card)
	_card.setup(_faction, _selection, _placer, _economy)
	_build_minimap()
	_help_overlay = HelpOverlay.new()
	add_child(_help_overlay)
	_help_overlay.setup(_faction)
	visible = true
	_refresh_resources()
	_refresh_selection()
	_card.refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F1:
			_toggle_help()
			get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if _help_overlay != null and _help_overlay.visible:
				_help_overlay.toggle()
				get_viewport().set_input_as_handled()
		KEY_TAB:
			_focus_next_idle_worker()
			get_viewport().set_input_as_handled()
		KEY_M:
			_toggle_mute()
			get_viewport().set_input_as_handled()


func _toggle_help() -> void:
	if _help_overlay != null:
		_help_overlay.toggle()


func _toggle_mute() -> void:
	var sound := SoundFX.find(get_tree())
	if sound == null:
		return
	sound.toggle_mute()
	if not sound.muted:
		sound.play_ui(&"ui_click")
	_refresh_mute_label()


func _refresh_mute_label() -> void:
	if _mute_button == null:
		return
	var sound := SoundFX.find(get_tree())
	_mute_button.text = "[M] Sound: OFF" if (sound != null and sound.muted) else "[M] Sound: ON"


## Idle harvesters belonging to the player.
func idle_workers() -> Array[Unit]:
	var result: Array[Unit] = []
	for node in get_tree().get_nodes_in_group(Unit.GROUP):
		var unit := node as Unit
		if unit != null and not unit.is_dead() and unit.def.faction == _faction and unit.def.can_harvest() and unit.is_free():
			result.append(unit)
	return result


func _focus_next_idle_worker() -> void:
	var workers := idle_workers()
	if workers.is_empty():
		return
	_idle_cursor = _idle_cursor % workers.size()
	var worker := workers[_idle_cursor]
	_idle_cursor = (_idle_cursor + 1) % workers.size()
	_selection.select_single(worker)
	var camera := get_node_or_null("../RTSCamera") as RTSCamera
	if camera != null:
		camera.focus_on(worker.global_position)


# --- Construction -----------------------------------------------------------

func _build_resource_bar() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.add_theme_stylebox_override("panel", HudStyle.panel_box(_faction))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 48)
	bar.add_child(row)
	_materials = Label.new()
	_second = Label.new()
	for label in [_materials, _second]:
		HudStyle.style_label(label, _faction, 20)
		row.add_child(label)
	_idle_button = _make_bar_button("Idle Workers: 0", _focus_next_idle_worker)
	_idle_button.visible = false
	row.add_child(_idle_button)
	# The kind of day and utility toggles, pushed to the right-hand end.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_day = Label.new()
	HudStyle.style_label(_day, _faction, 16)
	row.add_child(_day)
	_mute_button = _make_bar_button("[M] Sound: ON", _toggle_mute)
	row.add_child(_mute_button)
	_refresh_mute_label()
	_help_button = _make_bar_button("[F1] Help", _toggle_help)
	row.add_child(_help_button)
	add_child(bar)


func _make_bar_button(text: String, on_press: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(on_press)
	return button


func _build_selection_panel() -> void:
	_selection_panel = PanelContainer.new()
	_selection_panel.add_theme_stylebox_override("panel", HudStyle.panel_box(_faction))
	_selection_panel.custom_minimum_size = Vector2(440, 0)
	_selection_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_selection_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_selection_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_selection_panel.offset_bottom = -12.0

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_selection_panel.add_child(column)

	_title = Label.new()
	HudStyle.style_label(_title, _faction, 22)
	column.add_child(_title)

	_hp_bar = ProgressBar.new()
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(0, 14)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.25, 0.85, 0.25)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.0, 0.0, 0.0, 0.45)
	_hp_bar.add_theme_stylebox_override("fill", fill)
	_hp_bar.add_theme_stylebox_override("background", back)
	column.add_child(_hp_bar)

	_detail = Label.new()
	HudStyle.style_label(_detail, _faction, 16)
	column.add_child(_detail)

	_queue_row = HBoxContainer.new()
	_queue_row.add_theme_constant_override("separation", 6)
	column.add_child(_queue_row)
	for i in 5:
		_queue_slots.append(_make_queue_slot())

	_selection_panel.visible = false
	add_child(_selection_panel)


func _build_minimap() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HudStyle.panel_box(_faction))
	# Pin to the bottom-left corner and grow up and right. All four offsets are
	# set, as for the command card, so the panel starts empty at the corner.
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 12.0
	panel.offset_right = 12.0
	panel.offset_top = -12.0
	panel.offset_bottom = -12.0
	var minimap := Minimap.new()
	panel.add_child(minimap)
	add_child(panel)
	minimap.setup(get_node("../Terrain"), get_node("../RTSCamera"), _selection, get_node("../Fog"), _faction)


func _make_queue_slot() -> Dictionary:
	var slot := Panel.new()
	slot.custom_minimum_size = QUEUE_SLOT_SIZE
	var box := HudStyle.panel_box(_faction)
	box.bg_color = box.bg_color.darkened(0.25)
	box.set_border_width_all(1)
	slot.add_theme_stylebox_override("panel", box)

	var icon := ProcIcon.new()
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	slot.add_child(icon)

	var count := Label.new()
	count.position = Vector2(QUEUE_SLOT_SIZE.x - 22, 0)
	count.add_theme_font_size_override("font_size", 13)
	count.add_theme_color_override("font_color", Color.WHITE)
	count.add_theme_color_override("font_outline_color", Color.BLACK)
	count.add_theme_constant_override("outline_size", 4)
	slot.add_child(count)

	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -6.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.95, 0.85, 0.2)
	bar.add_theme_stylebox_override("fill", fill)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.5)
	bar.add_theme_stylebox_override("background", back)
	slot.add_child(bar)

	_queue_row.add_child(slot)
	return {"root": slot, "icon": icon, "count": count, "bar": bar}


# --- Refresh ----------------------------------------------------------------

func _refresh_resources() -> void:
	var atmosphere := get_node_or_null("../Atmosphere") as Atmosphere
	var ai := get_node_or_null("../AIController") as AIController
	var day := atmosphere.current.display_name if atmosphere != null and atmosphere.current != null else ""
	var level := "Opponent: %s" % ai.difficulty.display_name if ai != null and ai.difficulty != null else ""
	_day.text = "   ·   ".join([level, day].filter(func(part: String) -> bool: return not part.is_empty()))
	_materials.text = "Materials  %d" % _economy.amount(_faction, &"materials")
	if _faction == &"collectivists":
		var used := _economy.pop_used(_faction)
		var cap := _economy.pop_cap(_faction)
		var full := cap > 0 and used >= cap
		_second.text = ("Manpower  %d / %d  (FULL - build Dormitory!)" % [used, cap]) if full else ("Manpower  %d / %d" % [used, cap])
		_second.add_theme_color_override("font_color", Color(1.0, 0.35, 0.25) if full else HudStyle.palette(_faction)["text"])
		if full and not _was_pop_full and _card != null:
			_card.notify("Manpower cap reached! Build a Dormitory Block.")
		_was_pop_full = full
	else:
		_second.text = "Capital  %d" % _economy.amount(_faction, &"capital")
	if _idle_button != null:
		var count := idle_workers().size()
		_idle_button.visible = count > 0
		_idle_button.text = "Idle Workers: %d (Tab)" % count


func _refresh_selection() -> void:
	var building := _selection.selected_building
	if is_instance_valid(building):
		_show_building(building)
		return
	_queue_row.visible = false
	var units: Array[Unit] = []
	for unit in _selection.selected:
		if is_instance_valid(unit) and not unit.is_dead():
			units.append(unit)
	if units.size() == 1:
		_show_unit(units[0])
	elif units.size() > 1:
		_show_group(units)
	else:
		_selection_panel.visible = false


func _show_building(building: Building) -> void:
	_selection_panel.visible = true
	_title.text = building.def.display_name
	_hp_bar.visible = true
	_hp_bar.max_value = building.def.max_health
	_hp_bar.value = building.health
	var produces := building.complete and not building.def.trains.is_empty()
	_queue_row.visible = produces
	var health_text := "HP %d / %d" % [building.health, building.def.max_health]
	if not building.complete:
		_detail.text = "%s   Under construction: %d%%" % [health_text, roundi(building.progress_fraction() * 100.0)]
	elif produces:
		_detail.text = "%s   Queue %d / %d" % [health_text, building.queue.size(), building.def.queue_slots]
		_fill_queue_slots(building)
	else:
		_detail.text = health_text


func _fill_queue_slots(building: Building) -> void:
	for i in _queue_slots.size():
		var slot := _queue_slots[i]
		var root: Panel = slot["root"]
		root.visible = i < building.def.queue_slots
		var icon: ProcIcon = slot["icon"]
		var count: Label = slot["count"]
		var bar: ProgressBar = slot["bar"]
		if i < building.queue.size():
			var entry: Building.QueueEntry = building.queue[i]
			icon.show_unit(entry.unit_def)
			count.text = "x%d" % entry.count if entry.is_plan else ""
			bar.visible = i == 0
			bar.value = entry.progress()
		else:
			icon.clear()
			count.text = ""
			bar.visible = false


func _show_unit(unit: Unit) -> void:
	_selection_panel.visible = true
	_title.text = ("★ %s" % unit.def.display_name) if unit.def.is_hero else unit.def.display_name
	_hp_bar.visible = true
	_hp_bar.max_value = unit.def.max_health
	_hp_bar.value = unit.health
	var detail := "HP %d / %d   %s" % [unit.health, unit.def.max_health, _state_name(unit.state)]
	if unit.def.is_hero:
		detail = "HERO   " + detail
		if unit.def.courage_aura_radius > 0.0:
			detail += "   Aura: allies hold firm"
	if unit.def.can_harvest():
		detail += "   Carrying %d / %d" % [unit.carried(), unit.def.carry_capacity]
	_detail.text = detail


func _show_group(units: Array[Unit]) -> void:
	_selection_panel.visible = true
	_title.text = "%d units selected" % units.size()
	_hp_bar.visible = false
	var counts := {}
	for unit in units:
		counts[unit.def.display_name] = counts.get(unit.def.display_name, 0) + 1
	var parts: Array[String] = []
	for unit_name in counts:
		parts.append("%s x%d" % [unit_name, counts[unit_name]])
	_detail.text = "   ".join(parts)


func _state_name(state: Unit.State) -> String:
	match state:
		Unit.State.MOVING:
			return "Moving"
		Unit.State.ATTACKING:
			return "Attacking"
		Unit.State.ATTACK_MOVING:
			return "Attack-moving"
		Unit.State.RETREATING:
			return "Retreating"
		_:
			return "Idle"
