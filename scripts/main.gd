extends Node3D
## Spike entry point: lays out both bases, deposits and starting units.

const COLLECTIVIST_UNIT := preload("res://data/units/collectivist_conscript.tres")
const LIBERTARIAN_UNIT := preload("res://data/units/libertarian_freeholder.tres")
const COLLECTIVIST_WORKER := preload("res://data/units/collectivist_laborer.tres")
const LIBERTARIAN_WORKER := preload("res://data/units/libertarian_prospector.tres")
const COLLECTIVIST_HQ := preload("res://data/buildings/collectivist_hq.tres")
const LIBERTARIAN_HQ := preload("res://data/buildings/libertarian_hq.tres")

const DEPOSIT_AMOUNT := 600
const STARTING_MATERIALS := 200
const LIBERTARIAN_STARTING_CAPITAL := 50

var _match_started: bool = false

@onready var _terrain: Terrain = $Terrain
@onready var _units: Node3D = $Units
@onready var _buildings: Node3D = $Buildings
@onready var _deposits: Node3D = $Deposits


func _ready() -> void:
	var economy: Economy = $Economy
	economy.add(&"collectivists", &"materials", STARTING_MATERIALS)
	economy.add(&"libertarians", &"materials", STARTING_MATERIALS)
	economy.add(&"libertarians", &"capital", LIBERTARIAN_STARTING_CAPITAL)
	_buildings.child_entered_tree.connect(_on_building_added)
	($Session as Session).faction_chosen.connect(_on_faction_chosen)
	_setup_collectivists()
	_setup_libertarians()
	# Buildings and deposits are new obstacles: bake them into the navmesh.
	_terrain.rebake_now()
	_scatter_props()


func _setup_collectivists() -> void:
	_spawn_building(COLLECTIVIST_HQ, Vector3(-42, 0, 0))
	_spawn_deposit(Vector3(-34, 0, -14))
	_spawn_deposit(Vector3(-34, 0, 14))
	for i in 3:
		_spawn_unit(COLLECTIVIST_WORKER, Vector3(-34.0, 0.0, -3.0 + i * 3.0))
	# Dense formation: the mass.
	for row in 3:
		for col in 6:
			_spawn_unit(COLLECTIVIST_UNIT, Vector3(-30.0 + col * 1.6, 0.0, -6.0 + row * 1.6))


func _setup_libertarians() -> void:
	_spawn_building(LIBERTARIAN_HQ, Vector3(44, 0, 0))
	_spawn_deposit(Vector3(36, 0, -13))
	_spawn_deposit(Vector3(36, 0, 13))
	for i in 3:
		_spawn_unit(LIBERTARIAN_WORKER, Vector3(37.0, 0.0, -4.0 + i * 4.0))
	# Loose spread: the individuals.
	for i in 5:
		_spawn_unit(LIBERTARIAN_UNIT, Vector3(24.0 + (i % 3) * 4.2, 0.0, -5.0 + i * 3.3))


func _spawn_unit(def: UnitDef, pos: Vector3) -> void:
	var unit := Unit.new()
	_units.add_child(unit)
	unit.setup(def)
	unit.position = pos
	var bar := HealthBar.new()
	unit.add_child(bar)
	var bar_width := unit.def.size.x * 1.6 if unit.def.is_hero else HealthBar.WIDTH
	bar.attach(unit, unit.def.size.y + 0.6, bar_width, unit.def.is_hero)
	($FogPresenter as FogPresenter).apply_to_unit(unit)
	unit.health_changed.connect(_on_unit_hurt.bind(unit))
	unit.died.connect(_on_unit_died)
	unit.panicked.connect(_on_unit_panicked.bind(unit))
	unit.attacked.connect(_on_unit_attacked.bind(unit))
	if _match_started and unit.def.is_hero:
		var effects := Effects.find(get_tree())
		if effects != null:
			effects.hero_spawn(pos)
			effects.battle_cry(unit, unit.def.battle_cry)
		var sound := SoundFX.find(get_tree())
		if sound != null:
			sound.play_world(&"chainsaw_rev", pos, 2.0, 0.04)


func _on_unit_attacked(target: Damageable, unit: Unit) -> void:
	if not is_instance_valid(unit):
		return
	var pos := target.aim_point() if is_instance_valid(target) else unit.aim_point()
	var sound := SoundFX.find(get_tree())
	if unit.def.weapon_kind == &"chainsaw":
		var effects := Effects.find(get_tree())
		if effects != null:
			effects.chainsaw_cut(pos)
			effects.battle_cry(unit, unit.def.battle_cry)
		if sound != null:
			sound.play_world(&"chainsaw_cut", pos, 1.5, 0.07)
	elif sound != null:
		if unit.def.projectile_speed > 0.0:
			sound.play_world(&"rifle", unit.global_position, -3.5, 0.1)
		else:
			sound.play_world(&"melee", pos, -5.0, 0.12)


func _on_unit_hurt(_current: int, _maximum: int, unit: Unit) -> void:
	var effects := Effects.find(get_tree())
	if effects != null and is_instance_valid(unit):
		effects.hit_spark(unit.aim_point())
	var sound := SoundFX.find(get_tree())
	if sound != null and is_instance_valid(unit):
		sound.play_world(&"hit", unit.aim_point(), -7.0, 0.12)


func _on_unit_died(target: Damageable) -> void:
	var effects := Effects.find(get_tree())
	if effects != null:
		effects.unit_death(target as Unit)
	var sound := SoundFX.find(get_tree())
	if sound != null and target != null:
		sound.play_world(&"death", target.global_position, -2.5, 0.12)


func _on_unit_panicked(unit: Unit) -> void:
	var effects := Effects.find(get_tree())
	if effects != null and is_instance_valid(unit):
		effects.unit_panic(unit)
	var sound := SoundFX.find(get_tree())
	if sound != null and is_instance_valid(unit):
		sound.play_world(&"panic", unit.global_position, -2.0, 0.08)


## Decorative debris goes everywhere except around bases, deposits and walls.
func _scatter_props() -> void:
	var clear: Array[Rect2] = []
	for node in _buildings.get_children():
		var building := node as Building
		if building != null:
			clear.append(building.footprint().grow(8.0 if building.def.is_hq else 3.0))
	for node in _deposits.get_children():
		var deposit := node as ResourceNode
		if deposit != null:
			clear.append(Rect2(Vector2(deposit.position.x, deposit.position.z) - Vector2.ONE * 3.5, Vector2.ONE * 7.0))
	for obstacle in _terrain.obstacles:
		clear.append(obstacle.grow(2.0))
	($Props as Props).scatter(_terrain.map_size, clear)


## Start the view on the chosen faction's HQ.
func _on_faction_chosen(faction: StringName) -> void:
	_match_started = true
	var sound := SoundFX.find(get_tree())
	if sound != null:
		sound.start_ambience()
	for node in _buildings.get_children():
		var building := node as Building
		if building != null and building.def.is_hq and building.def.faction == faction:
			($RTSCamera as RTSCamera).focus_on(building.global_position)
			return


func _on_building_added(node: Node) -> void:
	var building := node as Building
	if building == null:
		return
	building.unit_produced.connect(_spawn_unit)
	building.configured.connect(_attach_building_bar)
	building.completed.connect(_on_building_completed)
	building.died.connect(_on_building_died)


func _on_building_completed(building: Building) -> void:
	var sound := SoundFX.find(get_tree())
	if sound != null and building != null:
		sound.play_world(&"build_complete", building.global_position, -2.0, 0.04)


func _attach_building_bar(building: Building) -> void:
	var bar := HealthBar.new()
	building.add_child(bar)
	bar.attach(building, building.def.size.y + 1.0, maxf(building.def.size.x, 2.5))
	var wear := BuildingFX.new()
	building.add_child(wear)
	wear.attach(building)


func _on_building_died(target: Damageable) -> void:
	var building := target as Building
	($MatchRules as MatchRules).building_destroyed(building)
	var effects := Effects.find(get_tree())
	if effects != null and building != null:
		effects.building_collapse(building.global_position, Vector2(building.def.size.x, building.def.size.z), building.def.size.y)
	var sound := SoundFX.find(get_tree())
	if sound != null and building != null:
		sound.play_world(&"collapse", building.global_position, 2.0, 0.06)
	_terrain.rebake() # leaves out the wreck, which is already queued for deletion


func _spawn_building(def: BuildingDef, pos: Vector3) -> void:
	var building := Building.new()
	_buildings.add_child(building)
	building.setup(def)
	building.position = pos


func _spawn_deposit(pos: Vector3) -> void:
	var deposit := ResourceNode.new()
	deposit.amount = DEPOSIT_AMOUNT
	_deposits.add_child(deposit)
	deposit.position = pos
	deposit.depleted.connect(_on_deposit_depleted)


func _on_deposit_depleted() -> void:
	_terrain.rebake() # leaves out the deposit, which is already queued for deletion
