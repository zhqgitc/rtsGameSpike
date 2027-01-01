extends SceneTree
## Balance arena: fights armies of two unit types against each other, many
## times, and reports who wins at what cost. Runs headless and fast.
##
##   Godot_console.exe --headless --path . --script tools/balance.gd -- \
##       conscript:freeholder:20:6 conscript:volunteer:20:10 trials=5
##
## Each scenario is  <collectivist unit>:<libertarian unit>:<count>:<count>.
## Optional: trials=N (default 5), scale=N (time scale, default 8), set=unit.field=value
## (override a stat for this run only, e.g. set=conscript.max_health=80).
## Armies start 36 m apart on open ground and attack-move at each other.
## "Cost" counts Materials plus 2 per Capital (Capital is the scarcer one).

const UNITS := {
	&"conscript": "res://data/units/collectivist_conscript.tres",
	&"laborer": "res://data/units/collectivist_laborer.tres",
	&"freeholder": "res://data/units/libertarian_freeholder.tres",
	&"volunteer": "res://data/units/libertarian_volunteer.tres",
	&"prospector": "res://data/units/libertarian_prospector.tres",
	&"el_javo": "res://data/units/libertarian_el_javo.tres",
}
const MAX_FIGHT_SECONDS := 100.0
const ARENA_Z := 46.0
const SEPARATION := 18.0

var _main: Node
var _scenarios: Array[PackedStringArray] = []
var _trials: int = 5
var _scale: float = 8.0
var _rng := RandomNumberGenerator.new()
var _trace := false
## Keeps set= overrides alive until the game scene loads the same resources.
var _overridden: Array[Resource] = []
var _fight_start_tick: int = 0
var _callbacks: int = 0
var _panics: int = 0


func _initialize() -> void:
	_parse_arguments()
	create_timer(560.0, true, false, true).timeout.connect(func() -> void: print("WATCHDOG: tool timed out"); quit())
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await create_timer(1.0, true, false, true).timeout
	_main.get_node("FactionPicker").find_children("*", "Button", true, false)[0].pressed.emit()
	await create_timer(0.5, true, false, true).timeout
	# An empty arena: no starting units, no AI, and no buildings (attack-moving units
	# would go for an HQ, and destroying one ends the match and pauses the game).
	_main.get_node("AIController").set_physics_process(false)
	for unit in get_nodes_in_group("units"):
		unit.queue_free()
	for building in get_nodes_in_group(Building.GROUP):
		building.queue_free()
	(_main.get_node("Terrain") as Terrain).rebake()
	await create_timer(1.0, true, false, true).timeout # the rebake takes effect
	# Speed up by running more ticks per second, not longer ticks: a scaled tick
	# would round attack cooldowns up to whole ticks (at 20x a 1.4 s cooldown
	# becomes 1.67 s, a 1.0 s one stays 1.0 s) and skew the results.
	var base_ticks := Engine.physics_ticks_per_second
	var base_steps := Engine.max_physics_steps_per_frame
	Engine.physics_ticks_per_second = roundi(base_ticks * _scale)
	Engine.max_physics_steps_per_frame = maxi(base_steps, ceili(base_steps * _scale))
	Engine.time_scale = _scale
	for scenario in _scenarios:
		await _run_scenario(scenario)
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = base_ticks
	Engine.max_physics_steps_per_frame = base_steps
	quit()


func _parse_arguments() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("trials="):
			_trials = int(argument.get_slice("=", 1))
		elif argument == "trace":
			_trace = true
		elif argument.begins_with("scale="):
			_scale = float(argument.get_slice("=", 1))
		elif argument.begins_with("set="):
			var spec := argument.get_slice("=", 1)
			var value := argument.get_slice("=", 2)
			var parts := spec.split(".")
			var def := load(UNITS[StringName(parts[0])]) as Resource
			def.set(parts[1], float(value) if "." in value else int(value))
			_overridden.append(def) # an unreferenced resource leaves the cache and reloads unchanged
			print("override: ", parts[0], ".", parts[1], " = ", def.get(parts[1]))
		elif argument.count(":") == 3:
			_scenarios.append(argument.split(":"))


func _run_scenario(scenario: PackedStringArray) -> void:
	var left_def := load(UNITS[StringName(scenario[0])]) as UnitDef
	var right_def := load(UNITS[StringName(scenario[1])]) as UnitDef
	var left_count := int(scenario[2])
	var right_count := int(scenario[3])
	var left_cost := _cost(left_def) * left_count
	var right_cost := _cost(right_def) * right_count
	var left_wins := 0
	var left_left := 0.0
	var right_left := 0.0
	var seconds := 0.0
	_panics = 0
	for trial in _trials:
		_rng.seed = 1000 + trial
		var result := await _fight(left_def, left_count, right_def, right_count)
		if result["winner"] == &"left":
			left_wins += 1
		left_left += result["left_alive"] / float(left_count)
		right_left += result["right_alive"] / float(right_count)
		seconds += result["seconds"]
	print("%2d %-10s (cost %4d)  vs  %2d %-10s (cost %4d)  ->  %s wins %d/%d   survivors: %3d%% / %3d%%   avg fight %3ds   panics %d" % [
		left_count, scenario[0], left_cost, right_count, scenario[1], right_cost,
		scenario[0], left_wins, _trials,
		roundi(left_left / _trials * 100.0), roundi(right_left / _trials * 100.0), roundi(seconds / _trials), _panics])


## One battle. Returns who won, how many of each side survived, and how long it took.
func _fight(left_def: UnitDef, left_count: int, right_def: UnitDef, right_count: int) -> Dictionary:
	var left := _spawn_army(left_def, left_count, -SEPARATION)
	var right := _spawn_army(right_def, right_count, SEPARATION)
	Orders.move_group(left, Vector3(SEPARATION, 0, ARENA_Z), true)
	Orders.move_group(right, Vector3(-SEPARATION, 0, ARENA_Z), true)
	var elapsed := 0.0
	_fight_start_tick = Engine.get_physics_frames()
	for unit in left + right:
		unit.panicked.connect(func() -> void: _panics += 1)
	if _trace:
		for unit in left + right:
			unit._agent.velocity_computed.connect(func(_v: Vector3) -> void: _callbacks += 1)
	while elapsed < MAX_FIGHT_SECONDS:
		# Counted in physics time: if the machine cannot run every tick, the sim slows
		# down rather than the clock running ahead of it.
		await create_timer(1.0, true, true).timeout
		elapsed += 1.0
		if _trace:
			_print_trace(elapsed, left, right)
		if _alive(left) == 0 or _alive(right) == 0:
			break
		# Like a player would: a side standing idle is sent at the enemy again.
		_press_on(left, right)
		_press_on(right, left)
	var left_alive := _alive(left)
	var right_alive := _alive(right)
	var winner := &"draw"
	if left_alive > 0 and right_alive == 0:
		winner = &"left"
	elif right_alive > 0 and left_alive == 0:
		winner = &"right"
	elif left_alive > 0 and right_alive > 0:
		winner = &"left" if float(left_alive) * left_def.max_health > float(right_alive) * right_def.max_health else &"right"
	_clear(left)
	_clear(right)
	await process_frame
	return {"winner": winner, "left_alive": left_alive, "right_alive": right_alive, "seconds": elapsed}


func _spawn_army(def: UnitDef, count: int, center_x: float) -> Array[Unit]:
	var units: Array[Unit] = []
	var spacing := def.formation_spacing
	var columns := ceili(sqrt(float(count)))
	for i in count:
		var col := i % columns
		var row := floori(i / float(columns))
		var offset := Vector3((row - columns * 0.5) * spacing * 0.5, 0.0, (col - columns * 0.5) * spacing)
		var position := Vector3(center_x, 0.0, ARENA_Z) + offset + Vector3(_rng.randf_range(-0.4, 0.4), 0.0, _rng.randf_range(-0.4, 0.4))
		_main._spawn_unit(def, position)
		units.append(_main.get_node("Units").get_child(-1))
	return units


## If every surviving unit of `side` stands idle, attack-move it to the enemy's centre.
func _press_on(side: Array[Unit], enemy: Array[Unit]) -> void:
	var idle: Array[Unit] = []
	for node in side:
		if is_instance_valid(node) and not node.is_dead():
			if node.state != Unit.State.IDLE:
				return
			idle.append(node)
	var centre := Vector3.ZERO
	var count := 0
	for node in enemy:
		if is_instance_valid(node) and not node.is_dead():
			centre += node.global_position
			count += 1
	if idle.is_empty() or count == 0:
		return
	Orders.move_group(idle, centre / count, true)


## One line per game second: physics tick, units per state on each side, and a
## checksum of positions and health, so two runs can be diffed for the first divergence.
func _print_trace(elapsed: float, left: Array[Unit], right: Array[Unit]) -> void:
	var parts: PackedStringArray = []
	var checksum := 0.0
	for side in [left, right]:
		var counts := {}
		for node in side:
			if not is_instance_valid(node) or node.is_dead():
				continue
			var unit := node as Unit
			var key: String = Unit.State.keys()[unit.state]
			counts[key] = counts.get(key, 0) + 1
			checksum += unit.global_position.x * 1.7 + unit.global_position.z * 3.1 + unit.health
		parts.append(str(counts))
	print("t=%3d tick=%7d avoid=%7d  %s | %s  sum=%.4f" % [elapsed, Engine.get_physics_frames() - _fight_start_tick, _callbacks, parts[0], parts[1], checksum])


func _alive(units: Array[Unit]) -> int:
	var count := 0
	for unit in units:
		if is_instance_valid(unit) and not unit.is_dead():
			count += 1
	return count


func _clear(units: Array[Unit]) -> void:
	for unit in units:
		if is_instance_valid(unit):
			unit.queue_free()
	var effects := _main.get_node("Effects")
	for child in effects.get_children():
		child.queue_free()
	effects._corpses.clear()


func _cost(def: UnitDef) -> int:
	var total := 0
	for resource in def.train_costs:
		total += def.train_costs[resource] * (2 if resource == &"capital" else 1)
	return total
