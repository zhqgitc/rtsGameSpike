extends SceneTree
## Plays the real game scene in a window and saves in-game screenshots: both bases,
## a firefight and a wide view. Fog is switched off so everything shows.
##   Godot_console.exe --path . --script tools/screenshot.gd -- out=shots/game
## Optional: day=<n> picks the weather preset index (0 overcast, 1 dark, 2 foggy, 3 sunny).

const SIZE := Vector2i(1920, 1080)

var _main: Node
var _camera: RTSCamera
var _out := "shots/game"
var _day: int = -1


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("out="):
			_out = argument.get_slice("=", 1)
		elif argument.begins_with("day="):
			_day = int(argument.get_slice("=", 1))
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	_main = load("res://scenes/main.tscn").instantiate()
	if _day >= 0:
		var atmosphere: Atmosphere = _main.get_node("Atmosphere")
		atmosphere.day = Atmosphere.PRESET_IDS[_day]
	root.add_child(_main)
	await create_timer(1.0).timeout
	_main.get_node("FactionPicker").find_children("*", "Button", true, false)[0].pressed.emit()
	await create_timer(0.5).timeout
	_main.get_node("AIController").set_physics_process(false)
	var fog: FogOfWar = _main.get_node("Fog")
	fog.set_physics_process(false)
	fog._states.fill(FogOfWar.State.VISIBLE)
	fog._refresh_texture()
	fog.updated.emit()
	_camera = _main.get_node("RTSCamera")

	await _shot("base_collectivist", Vector3(-40, 0, 2), 26.0)
	await _shot("base_libertarian", Vector3(42, 0, 2), 26.0)
	await _shot("wide", Vector3(0, 0, 0), 70.0)
	await _firefight()
	quit()


func _shot(name: String, focus: Vector3, zoom: float) -> void:
	_camera.focus_on(focus)
	_camera._set_zoom(zoom)
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [_out, name])
	print("wrote ", name)


## Two armies meet in the middle of the map; shots while they fight.
func _firefight() -> void:
	for unit in get_nodes_in_group("units"):
		unit.queue_free()
	await process_frame
	var collectivist: UnitDef = load("res://data/units/collectivist_conscript.tres")
	var libertarian: UnitDef = load("res://data/units/libertarian_freeholder.tres")
	var volunteer: UnitDef = load("res://data/units/libertarian_volunteer.tres")
	var left: Array[Unit] = []
	var right: Array[Unit] = []
	for i in 18:
		_main._spawn_unit(collectivist, Vector3(12.0 + (i % 6) * 1.6, 0.0, 14.0 + (i / 6) * 1.6))
		left.append(_main.get_node("Units").get_child(-1))
	for i in 8:
		_main._spawn_unit(libertarian if i % 2 == 0 else volunteer, Vector3(34.0 + (i % 4) * 2.2, 0.0, 15.0 + (i / 4) * 3.0))
		right.append(_main.get_node("Units").get_child(-1))
	Orders.move_group(left, Vector3(36, 0, 16), true)
	Orders.move_group(right, Vector3(12, 0, 16), true)
	_camera.focus_on(Vector3(24, 0, 16))
	_camera._set_zoom(24.0)
	await create_timer(0.1).timeout
	Engine.time_scale = 1.0
	var shots := 0
	while shots < 3:
		await create_timer(3.5).timeout
		_camera._set_zoom(22.0 - shots * 3.0)
		for i in 4:
			await process_frame
		root.get_texture().get_image().save_png("%s/firefight_%d.png" % [_out, shots])
		print("wrote firefight_", shots)
		shots += 1
