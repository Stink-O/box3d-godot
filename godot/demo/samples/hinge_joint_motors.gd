extends Node3D

## Hinge Joint Motors -- a port of upstream's "Robustness / Hinge Joint
## Motors" sample (samples/sample_robustness.cpp, HingeJointMotors), itself
## PEEL's motor chain test. Gravity is off. A static 2 m cube anchors a chain
## of boxes, each joined to the one before by a hinge about world X with its
## motor at the same speed and a 1,000,000 N m budget. Every box is 1.5x
## longer than the last and body i weighs 100 x (i + 1) kg, so the chain is
## a stack of mass ratios and growing lever arms. Since each motor adds its
## speed to the one below it, body i should turn at (i + 1) x speed about X;
## the readout lists each body's angular velocity, as upstream's text lines
## do. Watch it: the budget is a real limit. Spinning the chain up from rest,
## and again whenever the links fold into a shape whose inertia about the
## hinges changes fast, the motors near the root sit at exactly 1,000,000
## N m and fall behind (the root link can briefly turn backwards), then catch
## up. Away from those moments each hinge holds its 1 rad/s.
##
## The joints use a 240 Hz constraint stiffness, which upstream gets
## unclamped by running 16 substeps (final_hz = min(hz, 0.25 x substeps /
## dt) = 240 at 60 Hz); the world here runs the same 16 substeps.
##
## Dials are upstream's sliders: Count (rebuilds the chain), Speed and
## Torque (applied live to every motor). Activate is upstream's Reset button.

const MAX_COUNT := 10
const SUBSTEPS := 16
const CONSTRAINT_HERTZ := 240.0

## Upstream SetView(0, 22, 31, {4.5, 1, 13}).
var camera_home := Vector3(4.5, 1.0 + 31.0 * sin(deg_to_rad(22.0)), 13.0 + 31.0 * cos(deg_to_rad(22.0)))
var camera_look_at := Vector3(4.5, 1.0, 13.0)

var count := 5
var motor_speed := 1.0
var motor_torque := 1000000.0

var _world: Box3DWorld
var _ground: Box3DBody
var _bodies: Array[Box3DBody] = []
var _joints: Array[Box3DHingeJoint] = []
var _readout: Label3D
var _materials: Array[StandardMaterial3D] = []


func _ready() -> void:
	_world = $Box3DWorld
	_world.substep_count = SUBSTEPS
	_world.gravity = Vector3.ZERO

	# Upstream's ground is a static 2 m cube at (0, 1, 0); there is no floor.
	_ground = Box3DBody.new()
	_ground.name = "Ground"
	_ground.body_type = Box3DBody.STATIC
	_ground.box_size = Vector3(2.0, 2.0, 2.0)
	_ground.position = Vector3(0.0, 1.0, 0.0)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.45, 0.47, 0.5)
	_ground.add_child(_box_visual(_ground.box_size, gmat))
	_world.add_child(_ground)

	for i in MAX_COUNT:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.from_hsv(0.08 + 0.09 * i, 0.55, 0.85)
		mat.roughness = 0.5
		_materials.append(mat)

	_readout = Label3D.new()
	_readout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_readout.font_size = 40
	_readout.outline_size = 12
	_readout.position = Vector3(-4.0, 6.0, 0.0)
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(_readout)

	create_chain()


func _box_visual(size: Vector3, mat: Material) -> MeshInstance3D:
	var v := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	v.mesh = m
	v.material_override = mat
	return v


## Upstream's CreateChain: drops the old chain and builds `count` links.
func create_chain() -> void:
	for j in _joints:
		_world.remove_child(j)
		j.free()
	for b in _bodies:
		_world.remove_child(b)
		b.free()
	_joints.clear()
	_bodies.clear()

	# b3ComputeQuatBetweenUnitVectors(axisZ, axisX): the hinge's Z on world X.
	var axis := Basis(Quaternion(Vector3.BACK, Vector3.RIGHT))
	var ex := 1.0
	var ey := 1.0
	var ez := 1.0
	var x := 0.0
	var y := 1.0
	var z := 0.0
	var prev: Box3DBody = _ground

	for i in count:
		x += 2.0 * ex
		z += ez
		var anchor_a := Vector3(ex, 0.0, ez)
		ez *= 1.5
		z += ez

		var body := Box3DBody.new()
		body.name = "Link%d" % i
		body.box_size = 2.0 * Vector3(ex, ey, ez)
		# PEEL assigns mass i + 1 (x 100 here, as upstream).
		body.density = 100.0 * (i + 1.0) / (8.0 * ex * ey * ez)
		body.angular_damping = 0.0  # b3DefaultBodyDef
		body.position = Vector3(x, y, z)
		body.add_child(_box_visual(body.box_size, _materials[i]))
		_world.add_child(body)

		var joint := Box3DHingeJoint.new()
		joint.name = "Hinge%d" % i
		joint.transform = Transform3D(axis, prev.position + anchor_a)
		joint.draw_scale = 2.0
		joint.constraint_hertz = CONSTRAINT_HERTZ
		joint.motor_enabled = true
		joint.max_motor_torque = motor_torque
		joint.motor_speed = motor_speed
		joint.body_a = NodePath("../" + String(prev.name))
		joint.body_b = NodePath("../" + String(body.name))
		_world.add_child(joint)

		_bodies.append(body)
		_joints.append(joint)
		prev = body


func _physics_process(_delta: float) -> void:
	var lines := PackedStringArray()
	for i in _bodies.size():
		var w := _bodies[i].get_angular_velocity()
		lines.append("w%d = (%.2f, %.2f, %.2f)" % [i, w.x, w.y, w.z])
	_readout.text = "\n".join(lines)


## Upstream's Reset button.
func activate() -> void:
	create_chain()


# --- Shell dials: upstream's three sliders ----------------------------------

func sample_size_dials() -> Array:
	return [
		{"key": "count", "label": "Count", "value": count, "min": 1, "max": MAX_COUNT,
			"tooltip": "Links in the chain. Changing it rebuilds the chain."},
		{"key": "speed", "label": "Speed", "value": motor_speed, "min": -5.0, "max": 5.0,
			"step": 0.1, "tooltip": "Every hinge motor's speed, rad/s."},
		{"key": "torque", "label": "Torque", "value": motor_torque, "min": 0.0, "max": 10000000.0,
			"step": 1.0, "tooltip": "Every hinge motor's torque budget, N m."},
	]


func sample_size_hint(key: String, value: Variant) -> String:
	var n := clampi(int(value), 1, MAX_COUNT) if key == "count" else count
	var s := float(value) if key == "speed" else motor_speed
	return "%d links; the last should turn at %.1f rad/s" % [n, n * s]


func set_sample_size(key: String, value: Variant) -> void:
	match key:
		"count":
			count = clampi(int(value), 1, MAX_COUNT)
			create_chain()
			return
		"speed":
			motor_speed = clampf(float(value), -5.0, 5.0)
		"torque":
			motor_torque = clampf(float(value), 0.0, 10000000.0)
	for j in _joints:
		j.motor_speed = motor_speed
		j.max_motor_torque = motor_torque
		j.wake_bodies()


func bodies() -> Array[Box3DBody]:
	return _bodies


func joints() -> Array[Box3DHingeJoint]:
	return _joints
