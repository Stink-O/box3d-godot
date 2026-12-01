extends Node3D

## Motion Lock Joint -- a port of upstream's "Joints / Motion Lock Joint"
## sample (samples/sample_joint.cpp, MotionLockJoint). Upstream #236 replaced
## per-body motion locks with this joint: it holds a body to a frame (here the
## world) along chosen axes, measured in the joint node's own frame.
##
## Four 2 x 1 x 0.5 m boxes hang at 4 m, one per lock preset, each with a
## Box3DMotionLockJoint whose body_b is empty (anchored to the world):
##  * "point-point": all three linear axes locked, so it can only rotate;
##  * "point-line x": free to slide along X only;
##  * "point-plane xz": free to move in the XZ plane;
##  * "planar xy": X and Y free, Z locked, rotation only about Z (2D motion).
## Behind them a 1 kg plank is locked in place except for spin about Z, with
## a 10 kg ball dropped on it: the readout is the gap the light plank keeps
## under a body ten times its mass, which is the case the joint is for.
##
## Activate is upstream's L key, held for one second: every physics tick it
## gives all four boxes upstream's per-step linear and angular impulse.

const PUSH_LINEAR := Vector3(5.0, 5.0, 5.0)
const PUSH_ANGULAR := Vector3(2.0, 2.0, 2.0)
const BOX_HALF := Vector3(1.0, 0.5, 0.25)
## Ticks of push left; upstream pushes on every step the key is down.
const PUSH_TICKS := 60
var _push_left := 0

## Upstream SetView(0, 20, 30, {0, 3, 0}).
var camera_home := Vector3(0.0, 3.0 + 30.0 * sin(deg_to_rad(20.0)), 30.0 * cos(deg_to_rad(20.0)))
var camera_look_at := Vector3(0.0, 3.0, 0.0)

var _world: Box3DWorld
var _boxes: Array[Box3DBody] = []
var _joints: Array[Box3DMotionLockJoint] = []
var _sphere: Box3DBody
var _plank: Box3DBody

const PRESETS := [
	{"name": "PointPoint", "x": true, "y": true, "z": true, "rotation": false},
	{"name": "PointLineX", "x": false, "y": true, "z": true, "rotation": false},
	{"name": "PointPlaneXZ", "x": false, "y": true, "z": false, "rotation": false},
	{"name": "PlanarXY", "x": false, "y": false, "z": true, "rotation": true},
]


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

	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.85, 0.55, 0.3)
	box_mat.roughness = 0.5

	for i in PRESETS.size():
		var preset: Dictionary = PRESETS[i]
		var pos := Vector3(-9.0 + 6.0 * i, 4.0, 0.0)
		var body := Box3DBody.new()
		body.name = preset["name"]
		body.box_size = 2.0 * BOX_HALF
		body.density = 1000.0  # b3DefaultShapeDef
		body.angular_damping = 0.0  # b3DefaultBodyDef
		body.can_sleep = false
		body.position = pos
		body.add_child(_box_visual(body.box_size, box_mat))
		_world.add_child(body)
		_boxes.append(body)

		var joint := Box3DMotionLockJoint.new()
		joint.name = String(preset["name"]) + "Lock"
		joint.position = pos
		joint.collide_connected = true
		joint.lock_linear_x = preset["x"]
		joint.lock_linear_y = preset["y"]
		joint.lock_linear_z = preset["z"]
		joint.lock_angular_xy = preset["rotation"]
		joint.body_a = NodePath("../" + String(body.name))
		_world.add_child(joint)
		_joints.append(joint)

	# "spin z": a thin plank locked everywhere but its Z spin, given a 1 kg
	# mass, with a 10 kg ball on top.
	var plank_half := Vector3(2.0, 0.05, 0.5)
	_plank = Box3DBody.new()
	_plank.name = "SpinZ"
	_plank.box_size = 2.0 * plank_half
	_plank.angular_damping = 0.0
	_plank.can_sleep = false
	_plank.position = Vector3(0.0, 8.0, 6.0)
	var plank_mat := StandardMaterial3D.new()
	plank_mat.albedo_color = Color(0.45, 0.55, 0.75)
	_plank.add_child(_box_visual(_plank.box_size, plank_mat))
	_world.add_child(_plank)
	_set_mass(_plank, 1.0, _box_inertia(1.0, plank_half))

	var plank_lock := Box3DMotionLockJoint.new()
	plank_lock.name = "SpinZLock"
	plank_lock.position = _plank.position
	plank_lock.lock_linear_x = true
	plank_lock.lock_linear_y = true
	plank_lock.lock_linear_z = true
	plank_lock.lock_angular_xy = true
	plank_lock.body_a = NodePath("../SpinZ")
	_world.add_child(plank_lock)

	_sphere = Box3DBody.new()
	_sphere.name = "Ball"
	_sphere.shape_type = Box3DBody.SPHERE
	_sphere.sphere_radius = 0.5
	_sphere.angular_damping = 0.0
	_sphere.can_sleep = false
	_sphere.position = Vector3(0.0, 9.0, 6.0)
	var sv := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sv.mesh = sm
	var ball_mat := StandardMaterial3D.new()
	ball_mat.albedo_color = Color(0.8, 0.3, 0.3)
	sv.material_override = ball_mat
	_sphere.add_child(sv)
	_world.add_child(_sphere)
	var r := 0.5
	var i_ball := 0.4 * 10.0 * r * r
	_set_mass(_sphere, 10.0, Basis.from_scale(Vector3(i_ball, i_ball, i_ball)))


func _box_visual(size: Vector3, mat: Material) -> MeshInstance3D:
	var v := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	v.mesh = m
	v.material_override = mat
	return v


## Solid box inertia about its centre for half extents h.
func _box_inertia(mass: float, h: Vector3) -> Basis:
	return Basis.from_scale(Vector3(
		mass * (h.y * h.y + h.z * h.z) / 3.0,
		mass * (h.x * h.x + h.z * h.z) / 3.0,
		mass * (h.x * h.x + h.y * h.y) / 3.0))


func _set_mass(body: Box3DBody, mass: float, inertia: Basis) -> void:
	body.set_mass_data(mass, Vector3.ZERO, inertia)


## Upstream's L key, on the shell's Activate button.
func activate() -> void:
	_push_left = PUSH_TICKS


func _physics_process(_delta: float) -> void:
	if _push_left <= 0:
		return
	_push_left -= 1
	for body in _boxes:
		body.apply_central_impulse(PUSH_LINEAR)
		body.apply_angular_impulse(PUSH_ANGULAR)


## Upstream's readout: the gap between the ball and the plank's top face.
func plank_gap() -> float:
	return _sphere.global_position.y - 8.55


func lock_joints() -> Array[Box3DMotionLockJoint]:
	return _joints
