extends Node3D

## Bricard Linkage -- a port of upstream's "Robustness / Bricard Linkage"
## sample (samples/sample_robustness.cpp, BricardLinkage). Six bars in a
## closed loop joined by six hinges. Counting mobility (6 bodies x 6 DOF
## minus 6 hinges x 5) gives zero degrees of freedom, yet the loop moves with
## one: the joint constraints are redundant, which is hard on a solver. This
## is the orthogonal Bricard built on a 2 m cube: the bars run along a skew
## hexagon of cube edges and each hinge axis is perpendicular to both of its
## bars. Bar 0 is static, the rest fold under gravity.
##
## The readout follows upstream's: hinge 1's angle, and the worst linear and
## angular separation over all six hinges, which stay small while the loop
## swings if the solver handles the redundancy. The bars share a negative
## collision group so they never collide with each other, and the world runs
## upstream's 16 substeps with a 240 Hz joint stiffness.
##
## Difference from upstream: the angular number. Upstream prints
## b3Joint_GetAngularSeparation, which for a hinge strips the Z part of the
## two BODIES' relative rotation (src/joint.c), not the part about the hinge
## axis. These hinges turn about X and Y in body space, so that number reads
## the hinge angle itself (up to 2 pi) while the loop swings. The readout
## here measures the real error instead: the angle between the hinge axis as
## each of its two bars carries it.
##
## Upstream sets a 1000 N m motor torque on each hinge but leaves the motor
## disabled; that is carried over as is, so it has no effect here either.

const A := 2.0  # cube edge
const H := 0.1  # bar half thickness
const SUBSTEPS := 16
const CONSTRAINT_HERTZ := 240.0
const ORIGIN := Vector3(-0.5 * A, 4.0, -0.5 * A)

const VERTICES := [
	Vector3(0.0, 0.0, 0.0), Vector3(A, 0.0, 0.0), Vector3(A, A, 0.0),
	Vector3(A, A, A), Vector3(0.0, A, A), Vector3(0.0, 0.0, A),
]
const AXES := [
	Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0),
	Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0),
]

## Upstream SetView(35, 25, 12, {0, 3, 0}).
var camera_home := Vector3(0.0, 3.0, 0.0) + 12.0 * Vector3(
		sin(deg_to_rad(35.0)) * cos(deg_to_rad(25.0)),
		sin(deg_to_rad(25.0)),
		cos(deg_to_rad(35.0)) * cos(deg_to_rad(25.0)))
var camera_look_at := Vector3(0.0, 3.0, 0.0)

var _world: Box3DWorld
var _bars: Array[Box3DBody] = []
var _joints: Array[Box3DHingeJoint] = []
var _readout: Label3D


func _ready() -> void:
	_world = $Box3DWorld
	_world.substep_count = SUBSTEPS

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

	var static_mat := StandardMaterial3D.new()
	static_mat.albedo_color = Color(0.45, 0.47, 0.5)
	var bar_mat := StandardMaterial3D.new()
	bar_mat.albedo_color = Color(0.85, 0.55, 0.3)
	bar_mat.roughness = 0.5

	var centers: Array[Vector3] = []
	for i in 6:
		var p1: Vector3 = VERTICES[i]
		var p2: Vector3 = VERTICES[(i + 1) % 6]
		var c := 0.5 * (p1 + p2)
		centers.append(c)
		var d := p2 - p1
		var extents := Vector3(
			0.5 * A + H if d.x != 0.0 else H,
			0.5 * A + H if d.y != 0.0 else H,
			0.5 * A + H if d.z != 0.0 else H)

		var bar := Box3DBody.new()
		bar.name = "Bar%d" % i
		bar.body_type = Box3DBody.STATIC if i == 0 else Box3DBody.DYNAMIC
		bar.box_size = 2.0 * extents
		bar.density = 1000.0  # b3DefaultShapeDef
		bar.angular_damping = 0.0  # b3DefaultBodyDef
		bar.collision_group = -1
		bar.position = ORIGIN + c
		var v := MeshInstance3D.new()
		var m := BoxMesh.new()
		m.size = bar.box_size
		v.mesh = m
		v.material_override = static_mat if i == 0 else bar_mat
		bar.add_child(v)
		_world.add_child(bar)
		_bars.append(bar)

	# Hinge i sits at vertex i between the bar ending there and the bar
	# starting there, its Z axis on AXES[i].
	for i in 6:
		var prev := (i + 5) % 6
		var joint := Box3DHingeJoint.new()
		joint.name = "Hinge%d" % i
		joint.transform = Transform3D(
			Basis(Quaternion(Vector3.BACK, AXES[i])), ORIGIN + VERTICES[i])
		joint.draw_scale = 0.5
		joint.constraint_hertz = CONSTRAINT_HERTZ
		joint.motor_enabled = false
		joint.max_motor_torque = 1000.0
		joint.body_a = NodePath("../Bar%d" % prev)
		joint.body_b = NodePath("../Bar%d" % i)
		_world.add_child(joint)
		_joints.append(joint)

	_readout = Label3D.new()
	_readout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_readout.font_size = 40
	_readout.outline_size = 12
	_readout.position = Vector3(0.0, 7.5, 0.0)
	add_child(_readout)


func _physics_process(_delta: float) -> void:
	var sep := max_separation()
	_readout.text = "angle = %.1f deg\nmax separation: linear = %.4f m, hinge axis = %.4f rad" % [
		rad_to_deg(hinge_angle()), sep.x, sep.y]


## Upstream's first readout line: hinge 1's angle, radians.
func hinge_angle() -> float:
	return _joints[1].get_angle()


## Upstream's second line: (worst linear separation, worst hinge axis
## misalignment) over the six hinges.
func max_separation() -> Vector2:
	var linear := 0.0
	var angular := 0.0
	for i in 6:
		var j := _joints[i]
		linear = maxf(linear, j.get_linear_separation())
		var a := _bars[(i + 5) % 6]
		var b := _bars[i]
		var axis_a := (a.global_basis.orthonormalized() * j.get_local_frame_a().basis).z
		var axis_b := (b.global_basis.orthonormalized() * j.get_local_frame_b().basis).z
		angular = maxf(angular, axis_a.angle_to(axis_b))
	return Vector2(linear, angular)


func bars() -> Array[Box3DBody]:
	return _bars


func joints() -> Array[Box3DHingeJoint]:
	return _joints
