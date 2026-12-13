extends SceneTree
## Renders close-up pictures of every unit and building model to PNG, so art changes
## can be looked at without playing. Needs a window (not --headless):
##   Godot_console.exe --path . --script tools/showcase.gd -- out=shots
## Writes <out>/units.png, <out>/collectivist_buildings.png, <out>/libertarian_buildings.png.

const SIZE := Vector2i(1600, 700)


func _initialize() -> void:
	var out := "shots"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("out="):
			out = argument.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out)
	root.size = SIZE
	await _shoot(_units(), Vector3(0, 1.0, 0), 0.0, out + "/units.png")
	await _shoot(_buildings("collectivist"), Vector3(0, 5, 0), 0.0, out + "/collectivist_buildings.png")
	await _shoot(_buildings("libertarian"), Vector3(0, 3, 0), 0.0, out + "/libertarian_buildings.png")
	for faction in ["collectivist", "libertarian"]:
		for file in DirAccess.get_files_at("res://data/buildings"):
			if file.begins_with(faction) and file.ends_with(".tres"):
				await _shoot(_buildings(faction, file), Vector3(0, 2.2, 0), 0.0, out + "/" + file.get_basename() + ".png")
	quit()


func _units() -> Node3D:
	var row := Node3D.new()
	var defs: Array[UnitDef] = []
	for file in DirAccess.get_files_at("res://data/units"):
		if file.ends_with(".tres"):
			defs.append(load("res://data/units/" + file) as UnitDef)
	var x := 0.0
	for def in defs:
		var copies := 3 if def.id.begins_with("libertarian") or str(def.id).contains("freeholder") else 1
		for i in copies:
			var model := UnitArt.build(def, 11 + i * 7)
			if model.flash != null:
				model.flash.visible = false
			model.position = Vector3(x, 0, 0)
			row.add_child(model)
			x += 1.6
		x += 0.8
	row.position.x = -x * 0.5
	return row


func _buildings(faction: String, only: String = "") -> Node3D:
	var row := Node3D.new()
	var x := 0.0
	var files := DirAccess.get_files_at("res://data/buildings")
	files.sort()
	for file in files:
		if not file.begins_with(faction) or not file.ends_with(".tres") or (only != "" and file != only):
			continue
		var def := load("res://data/buildings/" + file) as BuildingDef
		var width := 9.0
		var model := BuildingArt.build(def)
		x += width
		model.position = Vector3(x, 0, 0)
		row.add_child(model)
		x += width
	row.position.x = -x * 0.5
	return row


func _shoot(subject: Node3D, target: Vector3, distance: float, path: String) -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	stage.add_child(subject)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.32, 0.33, 0.35)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.57, 0.6)
	var world := WorldEnvironment.new()
	world.environment = environment
	stage.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 215, 0)
	sun.shadow_enabled = true
	stage.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.16, 0.15, 0.14)
	ground.material_override = ground_material
	stage.add_child(ground)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.fov = 35.0
	camera.current = true
	var extent := _extent(subject)
	distance = extent / 1.44 * 1.05
	target.x = _center(subject)
	var side := -1.0 if subject.get_child(0) is UnitModel else 1.0 # figures face -Z, buildings +Z
	camera.look_at_from_position(target + Vector3(0, distance * 0.3, distance * side), target)
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(path)
	print("wrote ", path)
	stage.queue_free()
	await process_frame


## Total width of the row, for framing the camera.
func _extent(subject: Node3D) -> float:
	var left := INF
	var right := -INF
	for child in subject.get_children():
		left = minf(left, child.position.x)
		right = maxf(right, child.position.x)
	return (right - left) + (_pad(subject))


func _center(subject: Node3D) -> float:
	var left := INF
	var right := -INF
	for child in subject.get_children():
		left = minf(left, child.position.x)
		right = maxf(right, child.position.x)
	return subject.position.x + (left + right) * 0.5


func _pad(subject: Node3D) -> float:
	if subject.get_child(0) is UnitModel:
		return 2.0
	return 20.0 if subject.get_child_count() > 1 else 17.0
