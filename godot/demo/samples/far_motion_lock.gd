extends Node3D

## Far Motion Lock -- a port of upstream's "World / Far Motion Lock" sample
## (samples/sample_world.cpp:129-274). Four 1 m boxes are each held to the
## world by a Box3DMotionLockJoint, and every step a bounded back and forth
## force, 2 cos(step / 60) N along +X and -Z, pushes them along whatever axes
## their lock leaves free. The readout is each joint's worst linear
## separation so far, which is how far the lock has let its body drift off
## the line, plane or point it holds.
##
## The four locks, left to right (upstream's presets):
##  * "line": X and Y locked, so the box slides along Z only;
##  * "plane": Y locked, so it moves in the XZ plane;
##  * "point at corner": all three linear axes locked at the box's
##    (0.5, 0.5, 0.5) corner, so it can only turn about that corner;
##  * "planar": Z locked plus lock_angular_xy, so it moves in the XY plane and
##    turns only about Z. Gravity is free on that axis, so it falls away.
##
## Upstream's point is precision: the whole scene can be built far from the
## origin, and with BOX3D_DOUBLE_PRECISION the locks hold there as well as at
## the origin. The Offset dial is upstream's four buttons (origin, 10 km,
## 1000 km, 10000 km); every coordinate is a whole number of metres so the
## world anchors are exact. Upstream starts at 10000 km on a double build and
## at the origin otherwise. Every binary this project ships is single
## precision (Box3DWorld.is_double_precision() says so on the first line), so
## this starts at the origin; far out, single precision runs out of bits and
## the boxes and their lock errors visibly degrade, which is the honest
## single-precision answer, and Godot's own float32 transforms and rendering
## degrade alongside.
##
## Upstream's numbers are kept: density 1000, sleep off, angular damping 0,
## gravity -10, the boxes 4 m apart from x = -6, camera SetView(0, 20, 30)
## about a pivot 2 m below the scene. Differences: upstream's text lines are
## one Label3D; changing the offset rebuilds the four bodies and joints here
## rather than the whole world (there is nothing else in it).

const BOX_HALF := 0.5
const OFFSETS_KM: Array[float] = [0.0, 10.0, 1000.0, 10000.0]
const OFFSET_LABELS: Array[String] = ["origin", "10 km", "1000 km", "10000 km"]
const NAMES: Array[String] = ["line", "plane", "point at corner", "planar"]
const PRESETS := [
	{"x": true, "y": true, "z": false, "rotation": false, "anchor": Vector3.ZERO},
	{"x": false, "y": true, "z": false, "rotation": false, "anchor": Vector3.ZERO},
	{"x": true, "y": true, "z": true, "rotation": false, "anchor": Vector3(0.5, 0.5, 0.5)},
	{"x": false, "y": false, "z": true, "rotation": true, "anchor": Vector3.ZERO},
]

var camera_home := Vector3.ZERO
var camera_look_at := Vector3.ZERO

var _offset_index := 0
var _world: Box3DWorld
var _boxes: Array[Box3DBody] = []
var _joints: Array[Box3DMotionLockJoint] = []
var _max_separation: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _step_index := 0
var _label: Label3D
var _material := StandardMaterial3D.new()


func _init() -> void:
	_update_view()


func _ready() -> void:
	_world = $Box3DWorld
	_material.albedo_color = Color(0.85, 0.55, 0.3)
	_material.roughness = 0.5

	_label = Label3D.new()
	_label.name = "Status"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 48
	_label.outline_size = 12
	add_child(_label)

	_build_scene()


func _base() -> Vector3:
	var offset := 1000.0 * OFFSETS_KM[_offset_index]
	return Vector3(offset, offset, offset)


## Upstream SetView(0, 20, 30) about a pivot 2 m below the base: eye = pivot +
## distance * (sin yaw cos pitch, sin pitch, cos yaw cos pitch).
func _update_view() -> void:
	camera_look_at = _base() + Vector3(0.0, -2.0, 0.0)
	camera_home = camera_look_at + 30.0 * Vector3(0.0, sin(deg_to_rad(20.0)), cos(deg_to_rad(20.0)))


## Upstream's BuildScene: four boxes, each locked to the world at its anchor.
func _build_scene() -> void:
	if not is_inside_tree() or _world == null:
		return
	for j in _joints:
		j.free()
	for b in _boxes:
		b.free()
	_joints.clear()
	_boxes.clear()

	var base := _base()
	for i in PRESETS.size():
		var preset: Dictionary = PRESETS[i]
		var local_anchor: Vector3 = preset["anchor"]
		var anchor := base + Vector3(-6.0 + 4.0 * i, 0.0, 0.0)

		var body := Box3DBody.new()
		body.name = "Box%d" % i
		body.box_size = Vector3.ONE * 2.0 * BOX_HALF
		body.density = 1000.0  # b3DefaultShapeDef
		body.angular_damping = 0.0  # b3DefaultBodyDef
		body.can_sleep = false
		body.position = anchor - local_anchor
		var v := MeshInstance3D.new()
		var m := BoxMesh.new()
		m.size = body.box_size
		v.mesh = m
		v.material_override = _material
		body.add_child(v)
		_world.add_child(body)
		_boxes.append(body)

		# The joint node sits on the anchor, so its frame lands on the box at
		# local_anchor and on the world at the anchor itself.
		var joint := Box3DMotionLockJoint.new()
		joint.name = "Lock%d" % i
		joint.position = anchor
		joint.lock_linear_x = preset["x"]
		joint.lock_linear_y = preset["y"]
		joint.lock_linear_z = preset["z"]
		joint.lock_angular_xy = preset["rotation"]
		joint.body_a = NodePath("../" + String(body.name))
		_world.add_child(joint)
		_joints.append(joint)
		_max_separation[i] = 0.0

	_step_index = 0
	_label.position = base + Vector3(0.0, 4.0, 0.0)
	_update_view()


func _physics_process(_delta: float) -> void:
	if _boxes.is_empty():
		return
	# Runs before the world's step (tree order): read the step just taken,
	# then push for the next one.
	if _step_index > 0:
		for i in _joints.size():
			_max_separation[i] = maxf(_max_separation[i], _joints[i].get_linear_separation())
	# Bounded back and forth push along the free axes.
	var push := 2.0 * cos(_step_index / 60.0)
	for body in _boxes:
		body.apply_central_force(Vector3(push, 0.0, -push))
	_step_index += 1

	var text := "double precision: %s\nlocks %.0f km from the world origin" % [
		"ON" if Box3DWorld.is_double_precision() else "OFF", OFFSETS_KM[_offset_index]]
	for i in NAMES.size():
		text += "\n%s: max lock error %.4f mm" % [NAMES[i], 1000.0 * _max_separation[i]]
	_label.text = text


## Worst linear separation each lock has shown since the build, in metres, in
## NAMES order.
func max_separations() -> Array[float]:
	return _max_separation.duplicate()


# --- Sidebar dial: upstream's offset buttons ---------------------------------

func sample_size_dials() -> Array:
	return [
		{
			"key": "offset", "label": "Offset", "value": _offset_index,
			"min": 0, "max": OFFSETS_KM.size() - 1, "step": 1,
			"tooltip": "Builds the locks at the origin, 10 km, 1000 km or 10000 km out (upstream's buttons).",
		},
	]


func sample_size_hint(_key: String, value: float) -> String:
	var index := clampi(int(value), 0, OFFSETS_KM.size() - 1)
	return "Locks at %s (rebuilds the scene)" % OFFSET_LABELS[index]


func set_sample_size(key: String, value: float) -> void:
	if key != "offset":
		return
	_offset_index = clampi(int(value), 0, OFFSETS_KM.size() - 1)
	_update_view()
	if not is_inside_tree():
		return
	_build_scene()
	# Follow the scene out: the shell only frames camera_home on load.
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.has_method("frame_view"):
		cam.frame_view(camera_home, camera_look_at)
