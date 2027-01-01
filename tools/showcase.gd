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
	await _shoot(_units(), out + "/units.png")
	await _shoot(_buildings("collectivist"), out + "/collectivist_buildings.png")
	await _shoot(_buildings("libertarian"), out + "/libertarian_buildings.png")
	for faction in ["collectivist", "libertarian"]:
		for file in DirAccess.get_files_at("res://data/buildings"):
			if file.begins_with(faction) and file.ends_with(".tres"):
				await _shoot(_buildings(faction, file), out + "/" + file.get_basename() + ".png")
	quit()


func _units() -> Node3D:
	var row := Node3D.new()
	var defs: Array[UnitDef] = []
	for file in DirAccess.get_files_at("res://data/units"):
		if file.ends_with(".tres"):
			defs.append(load("res://data/units/" + file) as UnitDef)
	var x := 0.0
	for def in defs:
		var copies := 1 if def.is_hero else (3 if def.id.begins_with("libertarian") or str(def.id).contains("freeholder") else 1)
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


func _shoot(subject: Node3D, path: String) -> void:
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
	await process_frame # global transforms are only valid once the stage is in the tree
	var side := -1.0 if subject.get_child(0) is UnitModel else 1.0 # figures face -Z, buildings +Z
	var view := Vector3(0, 0.3, side).normalized()
	var bounds := _bounds(subject)
	var target := bounds.get_center()
	camera.look_at_from_position(target + view * _fit_distance(bounds, camera.fov, view), target)
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(path)
	print("wrote ", path)
	stage.queue_free()
	await process_frame


## World-space box around everything visible in the subject.
func _bounds(subject: Node3D) -> AABB:
	var box := AABB()
	var first := true
	# Geometry only: lights are visual instances too, but their box spans their range.
	for node in subject.find_children("*", "GeometryInstance3D", true, false):
		var visual := node as GeometryInstance3D
		if not visual.is_visible_in_tree():
			continue
		var part := visual.global_transform * visual.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


## Camera distance from the box centre at which the whole box fits the frame, with a
## small margin. Checks all eight corners against the vertical and horizontal FOV.
func _fit_distance(bounds: AABB, fov_degrees: float, view: Vector3) -> float:
	var forward := -view
	var right := forward.cross(Vector3.UP).normalized()
	var up := right.cross(forward)
	var tan_v := tan(deg_to_rad(fov_degrees) * 0.5)
	var view_size := root.get_visible_rect().size # the window may not honour SIZE exactly
	var tan_h := tan_v * view_size.x / view_size.y
	var center := bounds.get_center()
	var distance := 0.0
	for i in 8:
		var corner := bounds.get_endpoint(i) - center
		var depth := corner.dot(forward) # positive: farther from the camera than the centre
		distance = maxf(distance, absf(corner.dot(right)) / tan_h - depth)
		distance = maxf(distance, absf(corner.dot(up)) / tan_v - depth)
	return distance * 1.08
