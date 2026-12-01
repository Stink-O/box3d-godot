extends Node3D

## Spherical Motor Frame -- a port of upstream's "Joints / Spherical Motor
## Frame" sample (samples/sample_joint.cpp, SphericalMotorFrame). A kinematic
## neck (a 2.8 m post) carries a weightless 1 m head on a ball joint whose
## motor is enabled. The point is the frame the motor velocity lives in: the
## target angular velocity is expressed in the joint's frame A, which rides
## on the base, NOT in world space. Spin the base and the head's angular
## velocity relative to the base, read in the base's own frame, still equals
## the target. The readout above the head shows both, as upstream's text
## lines do.
##
## Both bodies are built with upstream's rotation taking local Y onto world X
## (so the neck's long local X axis stands vertical and the head's nose points
## along world Z). The head carries a small nose box so its spin is visible.
##
## Dials are upstream's sliders: Base Speed (rad/s about world Y), Max Torque,
## and the three components of the motor's target velocity.
##
## Difference from upstream: upstream gives its kinematic base an angular
## velocity directly. A kinematic Box3DBody here is driven by its node
## transform (the binding turns each tick's node move into the solver
## velocity), so the script turns the base node by Base Speed x delta every
## physics tick, which gives the base the same angular velocity.

const NECK_HALF := Vector3(1.4, 0.3, 0.3)
const HEAD_HALF := 0.5
const NOSE_HALF := Vector3(0.1, 0.1, 0.25)
const NOSE_OFFSET := Vector3(0.0, 0.0, 0.75)
const DENSITY := 1000.0  # b3DefaultShapeDef

## Upstream SetView(45, 25, 12, {0, 3, 0}).
var camera_home := Vector3(0.0, 3.0, 0.0) + 12.0 * Vector3(
		sin(deg_to_rad(45.0)) * cos(deg_to_rad(25.0)),
		sin(deg_to_rad(25.0)),
		cos(deg_to_rad(45.0)) * cos(deg_to_rad(25.0)))
var camera_look_at := Vector3(0.0, 3.0, 0.0)

var motor_velocity := Vector3(0.0, 0.0, 1.0)
var base_speed := 0.0
var motor_torque := 1000.0

var _world: Box3DWorld
var _base: Box3DBody
var _head: Box3DBody
var _joint: Box3DBallJoint
var _readout: Label3D


func _ready() -> void:
	_world = $Box3DWorld

	var ground := Box3DBody.new()
	ground.name = "Ground"
	ground.body_type = Box3DBody.STATIC
	ground.box_size = Vector3(300.0, 2.0, 300.0)
	ground.position = Vector3(0.0, -1.0, 0.0)
	var gv := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = ground.box_size
	gv.mesh = gm
	gv.material_override = preload("res://common/ground_grid.tres")
	ground.add_child(gv)
	_world.add_child(ground)

	# b3ComputeQuatBetweenUnitVectors(axisY, axisX).
	var rot := Basis(Quaternion(Vector3.UP, Vector3.RIGHT))

	_base = Box3DBody.new()
	_base.name = "Base"
	_base.body_type = Box3DBody.KINEMATIC
	_base.box_size = 2.0 * NECK_HALF
	_base.density = DENSITY
	_base.angular_damping = 0.0
	_base.transform = Transform3D(rot, Vector3(0.0, 2.0, 0.0))
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.55, 0.6, 0.7)
	_base.add_child(_box_visual(_base.box_size, Vector3.ZERO, base_mat))
	_world.add_child(_base)

	_head = Box3DBody.new()
	_head.name = "Head"
	_head.gravity_scale = 0.0
	_head.angular_damping = 0.0  # b3DefaultBodyDef
	_head.transform = Transform3D(rot, Vector3(0.0, 4.0, 0.0))
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.85, 0.55, 0.3)
	var nose_mat := StandardMaterial3D.new()
	nose_mat.albedo_color = Color(0.8, 0.3, 0.3)
	var cube := Box3DCollisionShape.new()
	cube.name = "Cube"
	cube.box_size = Vector3.ONE * 2.0 * HEAD_HALF
	cube.density = DENSITY
	_head.add_child(cube)
	var nose := Box3DCollisionShape.new()
	nose.name = "Nose"
	nose.box_size = 2.0 * NOSE_HALF
	nose.density = DENSITY
	nose.position = NOSE_OFFSET
	_head.add_child(nose)
	_head.add_child(_box_visual(cube.box_size, Vector3.ZERO, head_mat))
	_head.add_child(_box_visual(nose.box_size, NOSE_OFFSET, nose_mat))
	_world.add_child(_head)

	# Frame A sits 2 m along the base's local -X, which lands on the head's
	# centre; both frames share the bodies' rotation, as upstream's do.
	_joint = Box3DBallJoint.new()
	_joint.name = "Joint"
	_joint.transform = Transform3D(rot, Vector3(0.0, 4.0, 0.0))
	_joint.draw_scale = 1.5
	_joint.motor_enabled = true
	_joint.max_motor_torque = motor_torque
	_joint.motor_velocity = motor_velocity
	_joint.body_a = NodePath("../Base")
	_joint.body_b = NodePath("../Head")
	_world.add_child(_joint)

	_readout = Label3D.new()
	_readout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_readout.font_size = 40
	_readout.outline_size = 12
	_readout.position = Vector3(0.0, 5.6, 0.0)
	add_child(_readout)


func _box_visual(size: Vector3, offset: Vector3, mat: Material) -> MeshInstance3D:
	var v := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	v.mesh = m
	v.position = offset
	v.material_override = mat
	return v


func _physics_process(delta: float) -> void:
	if base_speed != 0.0:
		_base.global_basis = Basis(Vector3.UP, base_speed * delta) * _base.global_basis
	var rel := relative_velocity_in_base()
	_readout.text = "target = (%.2f, %.2f, %.2f)\nrelative in base frame = (%.2f, %.2f, %.2f)" % [
		motor_velocity.x, motor_velocity.y, motor_velocity.z, rel.x, rel.y, rel.z]


## Upstream's readout: the head's angular velocity relative to the base,
## rotated into the base's frame.
func relative_velocity_in_base() -> Vector3:
	var rel := _head.get_angular_velocity() - _base.get_angular_velocity()
	return _base.global_basis.orthonormalized().inverse() * rel


# --- Shell dials: upstream's five sliders -----------------------------------

func sample_size_dials() -> Array:
	return [
		{"key": "base_speed", "label": "Base Speed", "value": base_speed,
			"min": -5.0, "max": 5.0, "step": 0.1, "tooltip": "Spin of the kinematic base about world Y, rad/s."},
		{"key": "torque", "label": "Max Torque", "value": motor_torque,
			"min": 0.0, "max": 1000.0, "step": 1.0, "tooltip": "The ball joint motor's torque budget, N m."},
		{"key": "vx", "label": "Velocity X", "value": motor_velocity.x,
			"min": -5.0, "max": 5.0, "step": 0.1, "tooltip": "Motor target, rad/s, in the base's frame."},
		{"key": "vy", "label": "Velocity Y", "value": motor_velocity.y,
			"min": -5.0, "max": 5.0, "step": 0.1, "tooltip": "Motor target, rad/s, in the base's frame."},
		{"key": "vz", "label": "Velocity Z", "value": motor_velocity.z,
			"min": -5.0, "max": 5.0, "step": 0.1, "tooltip": "Motor target, rad/s, in the base's frame."},
	]


func sample_size_hint(key: String, value: Variant) -> String:
	var v := motor_velocity
	match key:
		"vx":
			v.x = float(value)
		"vy":
			v.y = float(value)
		"vz":
			v.z = float(value)
	var s := float(value) if key == "base_speed" else base_speed
	return "Head spins at (%.1f, %.1f, %.1f) rad/s relative to a base turning at %.1f rad/s" % [
		v.x, v.y, v.z, s]


func set_sample_size(key: String, value: Variant) -> void:
	match key:
		"base_speed":
			base_speed = clampf(float(value), -5.0, 5.0)
		"torque":
			motor_torque = clampf(float(value), 0.0, 1000.0)
			_joint.max_motor_torque = motor_torque
		"vx":
			motor_velocity.x = clampf(float(value), -5.0, 5.0)
		"vy":
			motor_velocity.y = clampf(float(value), -5.0, 5.0)
		"vz":
			motor_velocity.z = clampf(float(value), -5.0, 5.0)
	_joint.motor_velocity = motor_velocity
	_joint.wake_bodies()


func head() -> Box3DBody:
	return _head


func base() -> Box3DBody:
	return _base
