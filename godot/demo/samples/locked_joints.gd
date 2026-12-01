extends Node3D

## Locked Joints -- a port of upstream's "Joints / Locked Joints" sample
## (samples/sample_joint.cpp, LockedJoints). Six 2 x 2 x 1 m boxes hang at
## 10 m, each held to the ground by one joint type (distance, motor, slider,
## hinge, fixed, wheel) AND held to the world by a motion lock joint anchored
## at its centre. The sample exists to show the solver coping when a joint
## and a motion lock fight over the same body: by default every box has all
## three linear axes locked with rotation free, so each joint is partly or
## fully redundant with its lock and nothing should drift or jitter.
##
## The dials are upstream's checkboxes and rotation combo. Changing any of
## them rebuilds every lock at the box's CURRENT centre, as upstream's
## ApplyLocks does: "Lock X/Y/Z" (0 or 1) lock the world axes, and
## "Rotation" picks 0 free, 1 spin x, 2 spin y, 3 spin z, 4 fixed. Spin locks
## are a motion lock with lock_angular_xy whose frame Z is aimed along the
## free world axis (and whose linear locks are carried to the frame axes that
## land on each world axis), exactly upstream's CreateMotionLock. Fixed is
## the body's own fixed rotation (all three lock_angular_* on the body).
##
## Activate is upstream's L key, held for one second: a 100 N s impulse along
## +X on the distance box every physics tick.
##
## Differences from upstream: upstream joins each box to a shapeless ground
## body at the origin; here the joints use the 300 m floor body (also
## static), with the joint frames set to the same world points. The binding
## anchors a distance joint at body origins and derives a wheel joint's
## frame A from the node, so both are re-seated after creation with
## set_local_frame_a/b to upstream's exact frames. Upstream's 20000 N /
## 10000 N m joint event thresholds are kept, though nothing here reads the
## events.

const BOX_HALF := Vector3(1.0, 1.0, 0.5)
const FORCE_THRESHOLD := 20000.0
const TORQUE_THRESHOLD := 10000.0
const PUSH := Vector3(100.0, 0.0, 0.0)
const PUSH_TICKS := 60
const ROTATIONS := ["free", "spin x", "spin y", "spin z", "fixed"]
enum { ROT_FREE, ROT_SPIN_X, ROT_SPIN_Y, ROT_SPIN_Z, ROT_FIXED }

const KINDS := ["Distance", "Motor", "Prismatic", "Revolute", "Weld", "Wheel"]
const COLORS := [
	Color(0.85, 0.55, 0.3), Color(0.45, 0.7, 0.45), Color(0.4, 0.6, 0.85),
	Color(0.8, 0.4, 0.4), Color(0.75, 0.65, 0.35), Color(0.6, 0.45, 0.8),
]

## Upstream SetView(0, 30, 40, {0, 5, 0}).
var camera_home := Vector3(0.0, 5.0 + 40.0 * sin(deg_to_rad(30.0)), 40.0 * cos(deg_to_rad(30.0)))
var camera_look_at := Vector3(0.0, 5.0, 0.0)

var lock_x := true
var lock_y := true
var lock_z := true
var rotation_mode := ROT_FREE

var _world: Box3DWorld
var _ground: Box3DBody
var _boxes: Array[Box3DBody] = []
var _joints: Array[Box3DJoint] = []
var _locks: Array = []  # Box3DMotionLockJoint or null, one per box
var _push_left := 0


func _ready() -> void:
	_world = $Box3DWorld

	_ground = Box3DBody.new()
	_ground.name = "Ground"
	_ground.body_type = Box3DBody.STATIC
	_ground.box_size = Vector3(300.0, 2.0, 300.0)
	_ground.position = Vector3(0.0, -1.0, 0.0)
	var gv := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = _ground.box_size
	gv.mesh = gm
	gv.material_override = preload("res://common/ground_grid.tres")
	_ground.add_child(gv)
	_world.add_child(_ground)

	var at := Vector3(-12.5, 10.0, 0.0)
	for i in KINDS.size():
		var body := _make_box(KINDS[i], at, COLORS[i])
		_boxes.append(body)
		_joints.append(_make_joint(i, body, at))
		_locks.append(null)
		at.x += 5.0

	apply_locks()


func _make_box(box_name: String, pos: Vector3, color: Color) -> Box3DBody:
	var body := Box3DBody.new()
	body.name = box_name
	body.box_size = 2.0 * BOX_HALF
	body.density = 1.0  # upstream shapeDef.density = 1
	body.angular_damping = 0.5  # upstream sets it on the shared bodyDef
	body.can_sleep = false
	body.position = pos
	var v := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = body.box_size
	v.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.5
	v.material_override = mat
	body.add_child(v)
	_world.add_child(body)
	return body


## Upstream's ground is body A and the box body B for every joint.
func _make_joint(kind: int, body: Box3DBody, pos: Vector3) -> Box3DJoint:
	var joint: Box3DJoint
	var pivot := Vector3(pos.x - 1.0, pos.y, 0.0)
	match kind:
		0:
			var d := Box3DDistanceJoint.new()
			d.length = 2.0
			joint = d
			pivot = Vector3(pos.x, pos.y + 1.0 + 2.0, 0.0)
		1:
			var m := Box3DMotorJoint.new()
			# b3DefaultMotorJointDef zeroes everything this sample leaves alone;
			# the node's own defaults differ (1000 velocity budgets, damping 1).
			m.max_force = 0.0
			m.max_torque = 0.0
			m.linear_hertz = 0.0
			m.angular_hertz = 0.0
			m.linear_damping = 0.0
			m.angular_damping = 0.0
			m.max_spring_force = 1000.0
			m.max_spring_torque = 20.0
			joint = m
			pivot = pos
		2:
			joint = Box3DSliderJoint.new()
		3:
			joint = Box3DHingeJoint.new()
		4:
			var f := Box3DFixedJoint.new()
			f.angular_hertz = 2.0
			f.angular_damping = 0.5
			joint = f
		5:
			var w := Box3DWheelJoint.new()
			w.suspension_hertz = 1.0
			w.suspension_damping = 0.7
			w.lower_suspension_limit = -1.0
			w.upper_suspension_limit = 1.0
			w.suspension_limit_enabled = true
			w.spin_motor_enabled = true
			w.max_spin_torque = 10.0
			w.spin_motor_speed = 1.0
			joint = w
	joint.name = String(KINDS[kind]) + "Joint"
	joint.position = pivot
	joint.force_threshold = FORCE_THRESHOLD
	joint.torque_threshold = TORQUE_THRESHOLD
	joint.collide_connected = true
	joint.body_a = NodePath("../Ground")
	joint.body_b = NodePath("../" + String(body.name))
	_world.add_child(joint)
	# Re-seat the frames the binding derives differently from upstream.
	if kind == 0:
		joint.set_local_frame_a(Transform3D(Basis(), pivot - _ground.position))
		joint.set_local_frame_b(Transform3D(Basis(), Vector3(0.0, 1.0, 0.0)))
	elif kind == 5:
		joint.set_local_frame_a(Transform3D(Basis(), pivot - _ground.position))
	return joint


## Upstream's ApplyLocks: drop every lock and make a fresh one at each box's
## current centre of mass.
func apply_locks() -> void:
	for i in _boxes.size():
		var old: Node = _locks[i]
		if old != null:
			_world.remove_child(old)
			old.free()
		_locks[i] = _create_lock(_boxes[i])
		_boxes[i].set_awake(true)


## Upstream's CreateMotionLock (samples/sample.cpp).
func _create_lock(body: Box3DBody) -> Box3DMotionLockJoint:
	var fixed := rotation_mode == ROT_FIXED
	body.lock_angular_x = fixed
	body.lock_angular_y = fixed
	body.lock_angular_z = fixed

	var lx := lock_x
	var ly := lock_y
	var lz := lock_z
	var spin := rotation_mode in [ROT_SPIN_X, ROT_SPIN_Y, ROT_SPIN_Z]
	var frame := Basis()
	if rotation_mode == ROT_SPIN_X:
		frame = Basis(Vector3.UP, 0.5 * PI)
		lx = lock_z
		lz = lock_x
	elif rotation_mode == ROT_SPIN_Y:
		frame = Basis(Vector3.RIGHT, -0.5 * PI)
		ly = lock_z
		lz = lock_y
	if not (lx or ly or lz or spin):
		return null

	var lock := Box3DMotionLockJoint.new()
	lock.name = String(body.name) + "Lock"
	lock.transform = Transform3D(frame, body.get_center_of_mass())
	lock.lock_linear_x = lx
	lock.lock_linear_y = ly
	lock.lock_linear_z = lz
	lock.lock_angular_xy = spin
	lock.body_a = NodePath("../" + String(body.name))
	_world.add_child(lock)
	return lock


## Upstream's L key, on the shell's Activate button.
func activate() -> void:
	_push_left = PUSH_TICKS


func _physics_process(_delta: float) -> void:
	if _push_left <= 0:
		return
	_push_left -= 1
	_boxes[0].apply_central_impulse(PUSH)


# --- Shell dials: upstream's three checkboxes and the rotation combo --------

func sample_size_dials() -> Array:
	return [
		{"key": "lock_x", "label": "Lock Linear X", "value": int(lock_x), "min": 0, "max": 1,
			"tooltip": "1 locks movement along world X."},
		{"key": "lock_y", "label": "Lock Linear Y", "value": int(lock_y), "min": 0, "max": 1,
			"tooltip": "1 locks movement along world Y."},
		{"key": "lock_z", "label": "Lock Linear Z", "value": int(lock_z), "min": 0, "max": 1,
			"tooltip": "1 locks movement along world Z."},
		{"key": "rotation", "label": "Rotation", "value": rotation_mode, "min": 0, "max": 4,
			"tooltip": "0 free, 1 spin x, 2 spin y, 3 spin z, 4 fixed."},
	]


func sample_size_hint(key: String, value: Variant) -> String:
	var x := (int(value) != 0) if key == "lock_x" else lock_x
	var y := (int(value) != 0) if key == "lock_y" else lock_y
	var z := (int(value) != 0) if key == "lock_z" else lock_z
	var r := clampi(int(value), 0, 4) if key == "rotation" else rotation_mode
	var axes := []
	if x:
		axes.append("X")
	if y:
		axes.append("Y")
	if z:
		axes.append("Z")
	return "Linear locks: %s; rotation: %s" % [
		"none" if axes.is_empty() else ", ".join(axes), ROTATIONS[r]]


func set_sample_size(key: String, value: Variant) -> void:
	match key:
		"lock_x":
			lock_x = int(value) != 0
		"lock_y":
			lock_y = int(value) != 0
		"lock_z":
			lock_z = int(value) != 0
		"rotation":
			rotation_mode = clampi(int(value), 0, 4)
	apply_locks()


func boxes() -> Array[Box3DBody]:
	return _boxes


func joints() -> Array[Box3DJoint]:
	return _joints


func locks() -> Array:
	return _locks
