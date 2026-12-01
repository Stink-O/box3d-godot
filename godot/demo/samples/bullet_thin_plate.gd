extends Node3D

## Bullet Thin Plate -- a port of upstream's "Issues / Bullet Thin Plate"
## sample (samples/sample_issues.cpp, BulletThinPlate), the regression scene
## for upstream issue #219. A 1 cm bullet sphere is fired down at 300 m/s, and
## sideways at 30 m/s, into a static plate only 2.5 cm thick. At 60 Hz with 4
## substeps it travels 1.25 m per substep, fifty times the plate's thickness,
## yet it must stay on the approach side and skate along the top.
##
## Two plates side by side, both frictionless: the near one (z = -1) is a
## convex hull, the far one (z = +1) a triangle mesh box. One bullet is fired
## at each, every 60 steps. A bullet turns red, and its plate's crossed count
## goes up, if its centre ends up below the plate while still over it (one that
## slides off the far end falls past legitimately and does not count).
##
## Controls: Activate fires a fresh pair now (upstream's Fire button); the
## toggle is upstream's Auto Fire; the dials are its Radius, Speed and Lateral
## sliders, used from the next shot. Upstream's Clear Counts button is folded
## into the dials: changing one starts the tallies over.
##
## Differences from upstream:
##  * The hull plate is the node's BOX collider (Box3D builds it with the same
##    b3MakeBoxHull) placed with its top face at y = 1, rather than a hull
##    offset below the body origin. Same world geometry.
##  * A 1 cm sphere is a speck at this zoom, so each bullet is drawn as a
##    marker at least 3 cm across, like upstream's 10 pixel DrawPoint. The
##    collider is the true radius.

const PLATE_Y := 1.0
const PLATE_HALF_THICKNESS := 0.0125
const PLATE_HALF_LENGTH := 5.0
const PLATE_HALF_WIDTH := 0.5
const DROP_HEIGHT := 2.0
const FIRE_INTERVAL := 60
const MARKER_MIN_RADIUS := 0.015
const RADIUS_RANGE := Vector2(0.005, 0.1)
const SPEED_RANGE := Vector2(10.0, 1000.0)
const LATERAL_RANGE := Vector2(0.0, 100.0)
## Upstream's b3_colorLime and b3_colorRed.
const OK_COLOR := Color(0.0, 1.0, 0.0)
const CROSSED_COLOR := Color(1.0, 0.0, 0.0)
const NAMES := ["hull", "mesh"]

## Upstream SetView(30, 20, 6, {0, plateY, 0}).
var camera_home := Vector3(0.0, PLATE_Y, 0.0) + 6.0 * Vector3(
		sin(deg_to_rad(30.0)) * cos(deg_to_rad(20.0)),
		sin(deg_to_rad(20.0)),
		cos(deg_to_rad(30.0)) * cos(deg_to_rad(20.0)))
var camera_look_at := Vector3(0.0, PLATE_Y, 0.0)

var radius := 0.01
var speed := 300.0
var lateral_speed := 30.0
var auto_fire := true

var _world: Box3DWorld
var _bullets: Array = [null, null]
var _materials: Array[StandardMaterial3D] = []
var _shot_count := [0, 0]
var _cross_count := [0, 0]
var _crossed := [false, false]
var _steps_since_fire := 0
var _fired_radius := 0.01
var _label: Label3D


func _ready() -> void:
	_world = $Box3DWorld
	process_physics_priority = 1  # read after the world's step, as upstream's Step

	var plate_mat := StandardMaterial3D.new()
	plate_mat.albedo_color = Color(0.55, 0.6, 0.7)
	plate_mat.roughness = 0.6

	var hull_plate := Box3DBody.new()
	hull_plate.name = "HullPlate"
	hull_plate.body_type = Box3DBody.STATIC
	hull_plate.friction = 0.0
	hull_plate.box_size = Vector3(2.0 * PLATE_HALF_LENGTH, 2.0 * PLATE_HALF_THICKNESS, 2.0 * PLATE_HALF_WIDTH)
	hull_plate.position = Vector3(0.0, PLATE_Y - PLATE_HALF_THICKNESS, -1.0)
	var hv := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = hull_plate.box_size
	hv.mesh = hm
	hv.material_override = plate_mat
	hull_plate.add_child(hv)
	_world.add_child(hull_plate)

	# b3CreateBoxMesh({0, -h, 0}, {L, h, W}, true): the top face at the body origin.
	var box_mesh: Dictionary = Box3DGeometry.create_box_mesh(
			Vector3(0.0, -PLATE_HALF_THICKNESS, 0.0),
			Vector3(PLATE_HALF_LENGTH, PLATE_HALF_THICKNESS, PLATE_HALF_WIDTH), true)
	var mesh_plate := Box3DBody.new()
	mesh_plate.name = "MeshPlate"
	mesh_plate.body_type = Box3DBody.STATIC
	mesh_plate.shape_type = Box3DBody.MESH
	mesh_plate.friction = 0.0
	mesh_plate.mesh_indices = box_mesh["indices"]
	mesh_plate.mesh_vertices = box_mesh["vertices"]
	mesh_plate.position = Vector3(0.0, PLATE_Y, 1.0)
	var mv := MeshInstance3D.new()
	mv.mesh = Box3DGeometry.make_array_mesh(box_mesh)
	mv.material_override = plate_mat
	mesh_plate.add_child(mv)
	_world.add_child(mesh_plate)

	for i in 2:
		var m := StandardMaterial3D.new()
		m.albedo_color = OK_COLOR
		m.emission_enabled = true
		m.emission = OK_COLOR * 0.4
		_materials.append(m)

	_label = Label3D.new()
	_label.name = "Status"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 28
	_label.outline_size = 8
	_label.no_depth_test = true
	_label.modulate = Color(1.0, 0.95, 0.4)
	_label.position = Vector3(0.0, PLATE_Y + 1.4, 0.0)
	add_child(_label)

	fire()


## Upstream's Fire(): replaces both bullets with fresh ones at the drop point.
func fire() -> void:
	for i in 2:
		if _bullets[i] != null:
			(_bullets[i] as Box3DBody).free()
		var b := Box3DBody.new()
		b.name = "Bullet%s" % NAMES[i].capitalize()
		b.shape_type = Box3DBody.SPHERE
		b.sphere_radius = radius
		b.density = 1000.0  # b3DefaultShapeDef
		b.angular_damping = 0.0  # b3DefaultBodyDef
		b.friction = 0.0
		b.continuous = true  # bodyDef.isBullet
		b.can_sleep = false
		b.position = Vector3(-PLATE_HALF_LENGTH + 1.0, PLATE_Y + DROP_HEIGHT, -1.0 if i == 0 else 1.0)
		var v := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := maxf(radius, MARKER_MIN_RADIUS)
		sm.radius = r
		sm.height = 2.0 * r
		v.mesh = sm
		v.material_override = _materials[i]
		b.add_child(v)
		_world.add_child(b)
		b.set_linear_velocity(Vector3(lateral_speed, -speed, 0.0))
		_bullets[i] = b
		_shot_count[i] += 1
		_crossed[i] = false
		_set_color(i)
	_fired_radius = radius
	_steps_since_fire = 0
	_refresh()


func _physics_process(_delta: float) -> void:
	var plate_bottom := PLATE_Y - 2.0 * PLATE_HALF_THICKNESS
	for i in 2:
		var p: Vector3 = (_bullets[i] as Box3DBody).global_position
		# A sphere that slid off the far end falls past the plate legitimately.
		if not _crossed[i] and p.x < PLATE_HALF_LENGTH and p.y + _fired_radius < plate_bottom:
			_crossed[i] = true
			_cross_count[i] += 1
			_set_color(i)
	_steps_since_fire += 1
	if auto_fire and _steps_since_fire >= FIRE_INTERVAL:
		fire()
	else:
		_refresh()


func _set_color(i: int) -> void:
	var c := CROSSED_COLOR if _crossed[i] else OK_COLOR
	_materials[i].albedo_color = c
	_materials[i].emission = c * 0.4


func _refresh() -> void:
	var lines := PackedStringArray()
	for i in 2:
		lines.append("%s plate: %s, crossed %d of %d shots" % [NAMES[i],
				"CROSSED" if _crossed[i] else "ok", _cross_count[i], _shot_count[i]])
	var substep_time := 1.0 / (Engine.physics_ticks_per_second * _world.substep_count)
	lines.append("plate thickness %.3f m, travel per substep %.3f m"
			% [2.0 * PLATE_HALF_THICKNESS, speed * substep_time])
	_label.text = "\n".join(lines)


## [shots, crossings] per plate, hull first.
func tallies() -> Array:
	return [[_shot_count[0], _cross_count[0]], [_shot_count[1], _cross_count[1]]]


func bullets() -> Array:
	return _bullets


func clear_counts() -> void:
	_shot_count = [0, 0]
	_cross_count = [0, 0]


## Upstream's Fire button.
func activate() -> void:
	fire()


func get_toggle_label() -> String:
	return "Auto Fire"


func get_toggle_initial() -> bool:
	return auto_fire


func set_toggled(on: bool) -> void:
	auto_fire = on


# --- Sidebar dials: upstream's Radius, Speed and Lateral sliders -----------

func sample_size_dials() -> Array:
	return [
		{
			"key": "radius", "label": "Radius", "value": radius,
			"min": RADIUS_RANGE.x, "max": RADIUS_RANGE.y, "step": 0.005,
			"tooltip": "Bullet sphere radius in metres, from the next shot.",
		},
		{
			"key": "speed", "label": "Speed", "value": speed,
			"min": SPEED_RANGE.x, "max": SPEED_RANGE.y, "step": 10.0,
			"tooltip": "Downward speed of each shot in m/s.",
		},
		{
			"key": "lateral", "label": "Lateral", "value": lateral_speed,
			"min": LATERAL_RANGE.x, "max": LATERAL_RANGE.y, "step": 1.0,
			"tooltip": "Sideways speed along the plate in m/s.",
		},
	]


func sample_size_hint(key: String, value: float) -> String:
	match key:
		"radius":
			return "Bullet radius %.3f m" % value
		"speed":
			return "Shot speed %.0f m/s" % value
		_:
			return "Lateral speed %.0f m/s" % value


func set_sample_size(key: String, value: float) -> void:
	match key:
		"radius":
			radius = clampf(value, RADIUS_RANGE.x, RADIUS_RANGE.y)
		"speed":
			speed = clampf(value, SPEED_RANGE.x, SPEED_RANGE.y)
		"lateral":
			lateral_speed = clampf(value, LATERAL_RANGE.x, LATERAL_RANGE.y)
	clear_counts()
	_refresh()
