extends Node3D

## Rolling Deck -- a port of upstream's "Issues / Rolling Deck" sample
## (samples/sample_issues.cpp:2104-2365). A kinematic deck, 4 x 0.5 x 20 m,
## rolls back and forth about the world X axis through its centre, like a
## ship's deck in a swell. Two crates rest on it 8 m either side of the roll
## axis. The orange crate recycles its contact with the deck, the blue crate
## has contact_recycling off; both stay awake.
##
## A recycled contact keeps the normal and anchors it was made with while
## each body turns less than Box3D's recycle angle (10 degrees). Recycled,
## the crate only moves straight up and down by offset * (1 - cos(roll));
## once that passes the world's contact recycle distance the contact is made
## again tilted, and the crate walks off across the deck. With deck recycling
## off (upstream's default and this one's) neither crate recycles and both
## stay put; the sample switch turns deck recycling on to show the walk.
##
## Upstream's numbers are kept: friction 1 on every shape, 1 m crates, the
## roll still for the first second while the crates settle, then eased in
## over the first quarter period (smoothstep) and swinging 8 degrees each way
## every 6 s. The white lines are the deck's up from each crate centre, the
## coloured ones the crate's contact normal; the outline on the deck is where
## the crate settled and the arrow from it is its slide drawn 10x longer.
##
## Controls: upstream's Roll and Period sliders are sidebar dials, its Deck
## Recycling checkbox is the sample switch and its Reset button is Activate.
## Each rebuilds the scene with the deck level, as upstream's do.
##
## Differences: upstream's text lines are one Label3D. Nothing else.

const DECK_HALF := Vector3(2.0, 0.25, 10.0)
const CRATE_HALF := 0.5
const CRATE_OFFSET := 8.0
const FRICTION := 1.0
const SETTLE_TIME := 1.0
const SLIDE_SCALE := 10.0
const ROLL_RANGE := Vector2(0.0, 15.0)
const PERIOD_RANGE := Vector2(2.0, 12.0)

const COLOR_SLATE := Color8(0x70, 0x80, 0x90)
const COLOR_ORANGE := Color8(0xFF, 0xA5, 0x00)
const COLOR_BLUE := Color8(0x1E, 0x90, 0xFF)

## Upstream SetView(75, 15, 32, {0, 0.5, 0}): eye = pivot + distance *
## (sin yaw cos pitch, sin pitch, cos yaw cos pitch).
var camera_home := Vector3(0.0, 0.5, 0.0) + 32.0 * Vector3(
		sin(deg_to_rad(75.0)) * cos(deg_to_rad(15.0)),
		sin(deg_to_rad(15.0)),
		cos(deg_to_rad(75.0)) * cos(deg_to_rad(15.0)))
var camera_look_at := Vector3(0.0, 0.5, 0.0)

var _roll_degrees := 8.0
var _period := 6.0
var _deck_recycling := false

var _world: Box3DWorld
var _deck: Box3DBody
var _crates: Array[Box3DBody] = []
var _start: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _slide: Array[float] = [0.0, 0.0]
var _max_slide: Array[float] = [0.0, 0.0]
var _normal_error: Array[float] = [0.0, 0.0]
var _max_normal_error: Array[float] = [0.0, 0.0]
var _time := 0.0
var _started := false
var _lines: ImmediateMesh
var _label: Label3D


func _ready() -> void:
	_world = $Box3DWorld

	_lines = ImmediateMesh.new()
	var overlay := MeshInstance3D.new()
	overlay.name = "Overlay"
	overlay.mesh = _lines
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.vertex_color_use_as_albedo = true
	line_mat.no_depth_test = true
	overlay.material_override = line_mat
	add_child(overlay)

	_label = Label3D.new()
	_label.name = "Status"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 64
	_label.outline_size = 16
	_label.position = Vector3(0.0, 6.0, 0.0)
	add_child(_label)

	_create_scene()


## Upstream's CreateScene: the deck and both crates, built fresh and level.
func _create_scene() -> void:
	if not is_inside_tree() or _world == null:
		return
	if _deck != null:
		_deck.free()
	for c in _crates:
		c.free()
	_crates.clear()

	_deck = Box3DBody.new()
	_deck.name = "Deck"
	_deck.body_type = Box3DBody.KINEMATIC
	_deck.box_size = 2.0 * DECK_HALF
	_deck.friction = FRICTION
	_deck.contact_recycling = _deck_recycling
	_deck.can_sleep = false
	_deck.angular_damping = 0.0
	_deck.add_child(_box_visual(_deck.box_size, COLOR_SLATE))
	_world.add_child(_deck)

	for i in 2:
		var crate := Box3DBody.new()
		crate.name = "OrangeCrate" if i == 0 else "BlueCrate"
		crate.box_size = Vector3.ONE * 2.0 * CRATE_HALF
		crate.density = 1000.0  # b3DefaultShapeDef
		crate.friction = FRICTION
		crate.angular_damping = 0.0  # b3DefaultBodyDef
		# Orange recycles its contact with the deck, blue doesn't. Both stay
		# awake, so a small roll can't put them to sleep.
		crate.contact_recycling = i == 0
		crate.can_sleep = false
		crate.position = Vector3(0.0, DECK_HALF.y + CRATE_HALF, CRATE_OFFSET if i == 0 else -CRATE_OFFSET)
		crate.add_child(_box_visual(crate.box_size, COLOR_ORANGE if i == 0 else COLOR_BLUE))
		_world.add_child(crate)
		_crates.append(crate)
		_start[i] = Vector3.ZERO
		_slide[i] = 0.0
		_max_slide[i] = 0.0
		_normal_error[i] = 0.0
		_max_normal_error[i] = 0.0

	_time = 0.0
	_started = false


func _box_visual(size: Vector3, color: Color) -> MeshInstance3D:
	var v := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	v.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	v.material_override = mat
	return v


## Upstream's RollAngle: still while the crates settle, then rolling, eased in
## over the first quarter period so the crates aren't jolted.
func roll_angle(time: float) -> float:
	var t := time - SETTLE_TIME
	if t <= 0.0:
		return 0.0
	var ease_in := 1.0
	if t < 0.25 * _period:
		var u := t / (0.25 * _period)
		ease_in = u * u * (3.0 - 2.0 * u)
	return ease_in * deg_to_rad(_roll_degrees) * sin(TAU * t / _period)


func _physics_process(delta: float) -> void:
	if _deck == null:
		return
	# This runs before the world's step (tree order), so what is read here is
	# the state after the previous step: upstream's post-step measurements.
	_measure()
	_deck.set_target_transform(
		Transform3D(Basis(Vector3.RIGHT, roll_angle(_time + delta)), Vector3.ZERO), delta)
	_time += delta


func _measure() -> void:
	if not _started and _time >= SETTLE_TIME:
		for i in 2:
			_start[i] = _deck.get_local_point(_crates[i].get_center_of_mass())
		_started = true

	var deck_up := _deck.get_world_vector(Vector3.UP)
	var top := DECK_HALF.y + 0.01
	_lines.clear_surfaces()
	_lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in 2:
		var color := COLOR_ORANGE if i == 0 else COLOR_BLUE
		var center := _crates[i].get_center_of_mass()
		_slide[i] = 0.0
		_normal_error[i] = 0.0

		# The deck's up (white) and the crate's contact normal (its colour).
		_lines.surface_set_color(Color.WHITE)
		_lines.surface_add_vertex(center)
		_lines.surface_add_vertex(center + 2.5 * deck_up)
		var normal := _deck_normal(_crates[i])
		if normal != Vector3.ZERO:
			_lines.surface_set_color(color)
			_lines.surface_add_vertex(center)
			_lines.surface_add_vertex(center + 2.5 * normal)
			_normal_error[i] = rad_to_deg(acos(minf(normal.dot(deck_up), 1.0)))

		if not _started:
			continue

		# Where the crate settled, outlined on the deck, and its slide drawn 10x.
		var local := _deck.get_local_point(center)
		var offset := local - _start[i]
		offset.y = 0.0
		_slide[i] = offset.length()
		var mark := Vector3(_start[i].x, top, _start[i].z)
		var corners := [
			mark + Vector3(-CRATE_HALF, 0.0, -CRATE_HALF),
			mark + Vector3(CRATE_HALF, 0.0, -CRATE_HALF),
			mark + Vector3(CRATE_HALF, 0.0, CRATE_HALF),
			mark + Vector3(-CRATE_HALF, 0.0, CRATE_HALF),
		]
		_lines.surface_set_color(color)
		for j in 4:
			_lines.surface_add_vertex(_deck.get_world_point(corners[j]))
			_lines.surface_add_vertex(_deck.get_world_point(corners[(j + 1) % 4]))
		_lines.surface_add_vertex(_deck.get_world_point(mark))
		_lines.surface_add_vertex(_deck.get_world_point(mark + SLIDE_SCALE * offset))

		_max_slide[i] = maxf(_max_slide[i], _slide[i])
		_max_normal_error[i] = maxf(_max_normal_error[i], _normal_error[i])
	_lines.surface_end()

	var roll := rad_to_deg(roll_angle(_time))
	var expected := CRATE_OFFSET * (1.0 - cos(deg_to_rad(_roll_degrees)))
	var counters := _world.get_counters()
	_label.text = "deck rolls %.1f deg each way every %.1f s (now %+.1f deg), crates %.0f m from the axis\n" % [
			_roll_degrees, _period, roll, CRATE_OFFSET] \
		+ "deck recycling %s, contacts recycled this step: %d\n" % [
			"on" if _deck_recycling else "off", int(counters.get("recycledContactCount", 0))] \
		+ "orange, recycling on : normal %4.1f deg off the deck's up (most %4.1f), slid %5.1f mm (most %5.1f)\n" % [
			_normal_error[0], _max_normal_error[0], 1000.0 * _slide[0], 1000.0 * _max_slide[0]] \
		+ "blue,   recycling off: normal %4.1f deg off the deck's up (most %4.1f), slid %5.1f mm (most %5.1f)\n" % [
			_normal_error[1], _max_normal_error[1], 1000.0 * _slide[1], 1000.0 * _max_slide[1]] \
		+ "recycled, the crate only rises and falls: offset * (1 - cos(roll)) = %.1f mm; past the %.0f cm recycle distance it walks" % [
			1000.0 * expected, 100.0 * _world.contact_recycle_distance]


## The crate's contact normal with the deck, turned to point up the deck, or
## zero when it isn't touching.
func _deck_normal(crate: Box3DBody) -> Vector3:
	for contact: Dictionary in crate.get_contacts():
		if contact.get("collider") == _deck:
			var n: Vector3 = contact["normal"]
			return -n if n.dot(_deck.get_world_vector(Vector3.UP)) < 0.0 else n
	return Vector3.ZERO


## Most each crate has slid across the deck since it settled, in metres:
## [orange (recycling on), blue (recycling off)].
func max_slides() -> Array[float]:
	return _max_slide.duplicate()


## Most each crate's contact normal has leaned off the deck's up, in degrees.
func max_normal_errors() -> Array[float]:
	return _max_normal_error.duplicate()


## Upstream's Reset button.
func activate() -> void:
	_create_scene()


# --- Shell switch: upstream's Deck Recycling checkbox ------------------------

func get_toggle_label() -> String:
	return "Deck Recycling"


func set_toggled(on: bool) -> void:
	_deck_recycling = on
	_create_scene()


# --- Sidebar dials: upstream's Roll and Period sliders -----------------------

func sample_size_dials() -> Array:
	return [
		{
			"key": "roll", "label": "Roll (deg)", "value": _roll_degrees,
			"min": ROLL_RANGE.x, "max": ROLL_RANGE.y, "step": 0.5,
			"tooltip": "How far the deck rolls each way.",
		},
		{
			"key": "period", "label": "Period (s)", "value": _period,
			"min": PERIOD_RANGE.x, "max": PERIOD_RANGE.y, "step": 0.5,
			"tooltip": "Seconds for one full roll back and forth.",
		},
	]


func sample_size_hint(key: String, value: float) -> String:
	if key == "roll":
		return "Deck rolls %.1f deg each way (restarts level)" % value
	return "One roll every %.1f s (restarts level)" % value


func set_sample_size(key: String, value: float) -> void:
	match key:
		"roll":
			_roll_degrees = clampf(value, ROLL_RANGE.x, ROLL_RANGE.y)
		"period":
			_period = clampf(value, PERIOD_RANGE.x, PERIOD_RANGE.y)
	_create_scene()
