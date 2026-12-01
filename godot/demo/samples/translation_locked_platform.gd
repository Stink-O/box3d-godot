extends Node3D

## Translation Locked Platform -- a port of upstream's "Issues / Translation
## Locked Platform" sample (samples/sample_issues.cpp:3399-3484). Two thin
## platforms, 4 x 0.1 x 1 m, float 2 m up with gravity off, and a 10 kg ball
## is dropped from 0.1 m onto each. The left platform is static. The right
## one is a dynamic body of 1 kg held by a Box3DMotionLockJoint to the world
## with every linear axis locked and only spin about Z free (upstream's
## LockMotion with e_spinZ).
##
## The question the sample asks: does a translation-locked light body hold up
## a body ten times its mass as well as a static one does? Both readouts are
## the gap between the ball and where it would rest exactly on the platform's
## top; both should settle near zero, and a negative gap is penetration.
##
## Upstream's numbers are kept: gravity -20, platform density 2.5 (so 1 kg),
## ball radius 0.5 given 10 kg with its inertia scaled to match, sleep off on
## everything, on AddGroundBox(20) (the 300 m grid floor here).
##
## Differences: upstream runs this sample at 50 Hz with 4 substeps. The
## substeps match (the world default); the step rate is the project's 60 Hz,
## because the tick rate is engine-wide and a sample must not change it for
## the rest of the demo. There are no controls, as upstream has none.

const PLATFORM_Y := 2.0
const PLATFORM_HALF := Vector3(2.0, 0.05, 0.5)
const RADIUS := 0.5
const DENSITY := 2.5
const BALL_MASS := 10.0

## Upstream SetView(0, 10, 10, {0, 0.5, 0}): eye = pivot + distance *
## (sin yaw cos pitch, sin pitch, cos yaw cos pitch).
var camera_home := Vector3(0.0, 0.5, 0.0) + 10.0 * Vector3(
		0.0, sin(deg_to_rad(10.0)), cos(deg_to_rad(10.0)))
var camera_look_at := Vector3(0.0, 0.5, 0.0)

var _world: Box3DWorld
var _spheres: Array[Box3DBody] = []
var _platforms: Array[Box3DBody] = []
var _label: Label3D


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

	var platform_mat := StandardMaterial3D.new()
	platform_mat.albedo_color = Color(0.45, 0.55, 0.75)
	var ball_mat := StandardMaterial3D.new()
	ball_mat.albedo_color = Color(0.85, 0.55, 0.3)

	for i in 2:
		var x := -3.0 if i == 0 else 3.0
		var platform := Box3DBody.new()
		platform.name = "StaticPlatform" if i == 0 else "LockedPlatform"
		platform.body_type = Box3DBody.STATIC if i == 0 else Box3DBody.DYNAMIC
		platform.box_size = 2.0 * PLATFORM_HALF
		platform.density = DENSITY
		platform.gravity_scale = 0.0
		platform.angular_damping = 0.0
		platform.can_sleep = false
		platform.position = Vector3(x, PLATFORM_Y, 0.0)
		var pv := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = platform.box_size
		pv.mesh = pm
		pv.material_override = platform_mat
		platform.add_child(pv)
		_world.add_child(platform)
		_platforms.append(platform)

		if i == 1:
			# LockMotion(linearX, linearY, linearZ, e_spinZ): held to the world
			# along every linear axis, turning only about Z.
			var lock := Box3DMotionLockJoint.new()
			lock.name = "PlatformLock"
			lock.position = platform.position
			lock.lock_linear_x = true
			lock.lock_linear_y = true
			lock.lock_linear_z = true
			lock.lock_angular_xy = true
			lock.body_a = NodePath("../" + String(platform.name))
			_world.add_child(lock)

		var ball := Box3DBody.new()
		ball.name = "StaticBall" if i == 0 else "LockedBall"
		ball.shape_type = Box3DBody.SPHERE
		ball.sphere_radius = RADIUS
		ball.density = DENSITY
		ball.angular_damping = 0.0
		ball.can_sleep = false
		ball.position = Vector3(x, PLATFORM_Y + PLATFORM_HALF.y + RADIUS + 0.1, 0.0)
		var bv := MeshInstance3D.new()
		var bm := SphereMesh.new()
		bm.radius = RADIUS
		bm.height = 2.0 * RADIUS
		bv.mesh = bm
		bv.material_override = ball_mat
		ball.add_child(bv)
		_world.add_child(ball)
		# Upstream scales the shape's mass data to 10 kg, inertia with it.
		var data: Dictionary = ball.get_mass_data()
		var mass_scale := BALL_MASS / float(data["mass"])
		var inertia: Basis = data["inertia"]
		ball.set_mass_data(BALL_MASS, Vector3.ZERO, Basis(inertia.x * mass_scale, inertia.y * mass_scale, inertia.z * mass_scale))
		_spheres.append(ball)

	_label = Label3D.new()
	_label.name = "Status"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 32
	_label.outline_size = 10
	_label.position = Vector3(0.0, 4.5, 0.0)
	add_child(_label)


func _physics_process(_delta: float) -> void:
	_label.text = "10 kg spheres dropped onto 0.1 m thick platforms\n" \
		+ "right platform: 1 kg, translation locked, rotation about Z free\n" \
		+ "expected: both gaps settle near zero, negative is penetration\n" \
		+ "left  (static): gap = %.3f m\n" % gap(0) \
		+ "right (locked): gap = %.3f m" % gap(1)


## Upstream's GetGap: the ball's height above resting exactly on the top face.
func gap(index: int) -> float:
	var rest_y := PLATFORM_Y + PLATFORM_HALF.y + RADIUS
	return _spheres[index].get_center_of_mass().y - rest_y


## Mass of the locked platform, for the test (upstream's 1 kg).
func locked_platform_mass() -> float:
	return _platforms[1].get_mass()
