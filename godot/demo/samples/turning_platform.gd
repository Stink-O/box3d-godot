extends Node3D

## Turning Platform -- a port of upstream's "Issues / Turning Platform" sample
## (samples/sample_issues.cpp:2380-2577, upstream issue #215). Two 25 kg
## boxes rest on a kinematic platform spinning about the vertical axis at a
## constant rate, one each side of the axis. The orange box recycles its
## contact with the platform, the blue box has contact_recycling off.
##
## A box keeps a constant pose relative to the platform, so its contact is
## recycled until either body turns past Box3D's recycle angle (10 degrees).
## The recycled anchors keep the world orientation they were made with, so
## friction holds the box to the platform's velocity at a point up to 10
## degrees behind on the arc, and the box spirals outward at about
## omega * r * sin(5 deg). The fix is to turn recycling off on the platform,
## which stops both boxes from recycling; that is upstream's default and
## this one's, and the sidebar switch turns platform recycling back on to
## show the drift.
##
## Upstream's numbers are kept: an 8 x 0.5 x 3 m slate platform, 0.5 m boxes
## of 25 kg at 1.75 m from the axis starting with the platform's surface
## velocity, sleep off, 0.12 rad/s spin, measuring from 1 s after start.
## Upstream's Spin and Radius sliders are sidebar dials, its Platform
## Recycling checkbox is the sample switch, and its Reset button is
## Activate; every change rebuilds the scene as upstream's controls do.
##
## Differences: upstream gives the kinematic platform a fixed angular
## velocity once. Here a kinematic body follows its node every tick unless
## script drives it, so the platform is driven with set_target_transform to
## the pose spin * t, which gives Box3D the same constant angular velocity.
## Upstream's per-step text lines are one Label3D; the settle outline and the
## arrow back to it are drawn the same way on the platform top.

const PLATFORM_HALF := Vector3(4.0, 0.25, 1.5)
const BOX_HALF := 0.25
const BOX_MASS := 25.0
const SETTLE_TIME := 1.0
const SPIN_RANGE := Vector2(0.0, 0.5)
const RADIUS_RANGE := Vector2(0.0, 3.5)

const COLOR_SLATE := Color8(0x70, 0x80, 0x90)
const COLOR_ORANGE := Color8(0xFF, 0xA5, 0x00)
const COLOR_BLUE := Color8(0x1E, 0x90, 0xFF)

## Upstream SetView(30, 40, 14, {0, 0, 0}): eye = pivot + distance *
## (sin yaw cos pitch, sin pitch, cos yaw cos pitch).
var camera_home := 14.0 * Vector3(
		sin(deg_to_rad(30.0)) * cos(deg_to_rad(40.0)),
		sin(deg_to_rad(40.0)),
		cos(deg_to_rad(30.0)) * cos(deg_to_rad(40.0)))
var camera_look_at := Vector3.ZERO

var _spin_rate := 0.12
var _radius := 1.75
var _platform_recycling := false

var _world: Box3DWorld
var _platform: Box3DBody
var _boxes: Array[Box3DBody] = []
var _start: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _slide: Array[float] = [0.0, 0.0]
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
	_label.font_size = 40
	_label.outline_size = 12
	_label.position = Vector3(0.0, 3.5, 0.0)
	add_child(_label)

	_create_scene()


## Upstream's CreateScene: the platform and both boxes, built fresh.
func _create_scene() -> void:
	if not is_inside_tree() or _world == null:
		return
	if _platform != null:
		_platform.free()
	for b in _boxes:
		b.free()
	_boxes.clear()

	var omega := Vector3(0.0, _spin_rate, 0.0)

	_platform = Box3DBody.new()
	_platform.name = "Platform"
	_platform.body_type = Box3DBody.KINEMATIC
	_platform.box_size = 2.0 * PLATFORM_HALF
	_platform.contact_recycling = _platform_recycling
	_platform.can_sleep = false
	_platform.angular_damping = 0.0
	_platform.add_child(_box_visual(_platform.box_size, COLOR_SLATE))
	_world.add_child(_platform)

	for i in 2:
		# Start with the platform's surface velocity so there is no initial slip.
		var start := Vector3(-_radius if i == 0 else _radius, PLATFORM_HALF.y + BOX_HALF, 0.0)
		var box := Box3DBody.new()
		box.name = "OrangeBox" if i == 0 else "BlueBox"
		box.box_size = Vector3.ONE * 2.0 * BOX_HALF
		box.density = BOX_MASS / (8.0 * BOX_HALF * BOX_HALF * BOX_HALF)
		box.angular_damping = 0.0  # b3DefaultBodyDef
		box.contact_recycling = i == 0
		box.can_sleep = false
		box.position = start
		box.add_child(_box_visual(box.box_size, COLOR_ORANGE if i == 0 else COLOR_BLUE))
		_world.add_child(box)
		box.set_linear_velocity(omega.cross(start))
		box.set_angular_velocity(omega)
		_boxes.append(box)
		_start[i] = Vector3.ZERO
		_slide[i] = 0.0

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


func _platform_pose(time: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, _spin_rate * time), Vector3.ZERO)


func _physics_process(delta: float) -> void:
	if _platform == null:
		return
	# This runs before the world's step (tree order), so what is read here is
	# the state after the previous step: upstream's post-step measurements.
	_measure()
	# Drive the platform to where its spin puts it after this step.
	_platform.set_target_transform(_platform_pose(_time + delta), delta)
	_time += delta


func _measure() -> void:
	if not _started and _time >= SETTLE_TIME:
		for i in 2:
			_start[i] = _platform.get_local_point(_boxes[i].get_center_of_mass())
		_started = true

	var top := PLATFORM_HALF.y + 0.01
	var radius: Array[float] = [0.0, 0.0]
	_lines.clear_surfaces()
	_lines.surface_begin(Mesh.PRIMITIVE_LINES)
	# A surface needs at least one vertex.
	_lines.surface_set_color(Color.WHITE)
	_lines.surface_add_vertex(Vector3.ZERO)
	_lines.surface_add_vertex(Vector3.ZERO)
	for i in 2:
		var local := _platform.get_local_point(_boxes[i].get_center_of_mass())
		radius[i] = Vector2(local.x, local.z).length()
		if not _started:
			continue
		var offset := local - _start[i]
		offset.y = 0.0
		_slide[i] = offset.length()

		# Where the box settled, outlined on the platform's top, and the path back to it.
		var color := COLOR_ORANGE if i == 0 else COLOR_BLUE
		_lines.surface_set_color(color)
		var mark := Vector3(_start[i].x, top, _start[i].z)
		var corners := [
			mark + Vector3(-BOX_HALF, 0.0, -BOX_HALF),
			mark + Vector3(BOX_HALF, 0.0, -BOX_HALF),
			mark + Vector3(BOX_HALF, 0.0, BOX_HALF),
			mark + Vector3(-BOX_HALF, 0.0, BOX_HALF),
		]
		for j in 4:
			_lines.surface_add_vertex(_platform.get_world_point(corners[j]))
			_lines.surface_add_vertex(_platform.get_world_point(corners[(j + 1) % 4]))
		_lines.surface_add_vertex(_platform.get_world_point(mark))
		_lines.surface_add_vertex(_platform.get_world_point(Vector3(local.x, top, local.z)))
	_lines.surface_end()

	var elapsed := maxf(_time - SETTLE_TIME, 0.0)
	var expected := _spin_rate * _radius * sin(deg_to_rad(5.0))
	var counters := _world.get_counters()
	_label.text = "platform spins %.2f rad/s, boxes %.2f m from the axis, %.0f s since settling\n" % [
			_spin_rate, _radius, elapsed] \
		+ "platform recycling %s, contacts recycled this step: %d\n" % [
			"on" if _platform_recycling else "off", int(counters.get("recycledContactCount", 0))] \
		+ "orange, recycling on : radius %.3f m, slid %.1f cm\n" % [radius[0], 100.0 * _slide[0]] \
		+ "blue,   recycling off: radius %.3f m, slid %.1f cm\n" % [radius[1], 100.0 * _slide[1]] \
		+ "predicted slip omega * r * sin(5 deg) = %.1f mm/s" % (1000.0 * expected)


## How far each box has slid across the platform since it settled, in metres:
## [orange (recycling on), blue (recycling off)].
func slides() -> Array[float]:
	return _slide.duplicate()


## Upstream's Reset button.
func activate() -> void:
	_create_scene()


# --- Shell switch: upstream's Platform Recycling checkbox --------------------

func get_toggle_label() -> String:
	return "Platform Recycling"


func set_toggled(on: bool) -> void:
	_platform_recycling = on
	_create_scene()


# --- Sidebar dials: upstream's Spin and Radius sliders -----------------------

func sample_size_dials() -> Array:
	return [
		{
			"key": "spin", "label": "Spin (rad/s)", "value": _spin_rate,
			"min": SPIN_RANGE.x, "max": SPIN_RANGE.y, "step": 0.01,
			"tooltip": "How fast the platform turns. The orange box's outward slip grows with it.",
		},
		{
			"key": "radius", "label": "Radius (m)", "value": _radius,
			"min": RADIUS_RANGE.x, "max": RADIUS_RANGE.y, "step": 0.05,
			"tooltip": "How far each box starts from the spin axis.",
		},
	]


func sample_size_hint(key: String, value: float) -> String:
	if key == "spin":
		return "Platform spin %.2f rad/s (rebuilds the scene)" % value
	return "Boxes %.2f m from the axis (rebuilds the scene)" % value


func set_sample_size(key: String, value: float) -> void:
	match key:
		"spin":
			_spin_rate = clampf(value, SPIN_RANGE.x, SPIN_RANGE.y)
		"radius":
			_radius = clampf(value, RADIUS_RANGE.x, RADIUS_RANGE.y)
	_create_scene()
