extends Node3D

## Bollard Twist Spring -- a port of upstream's "Issues / Bollard Twist Spring"
## sample (samples/sample_issues.cpp, BollardTwistSpring). A bollard is a
## capsule on a sprung spherical joint whose spring target is "upright, no
## twist". Upstream built it to chase a report that a bollard pinned at a large
## twist does not spring back up as well as one with little twist.
##
## Upstream's sample is mid-investigation, and this port runs exactly what it
## runs today: the bollard loop stops after ONE bollard (`i < 1`), whose twist
## is computed with a literal 10 in place of the loop index, so it starts
## twisted 180 * (1 - 10 / 18) = 80 degrees about its own axis. The joint is a
## spherical joint (the weld branch is `#if 0`) with a 1.5 Hz, 0.3 damping
## spring toward the identity and a twist limit of -80 .. +80 degrees, so the
## spring has to turn the bollard back to zero twist while holding it up
## against gravity. The car that was to drive over a row of 19 bollards is
## commented out upstream, and so are the sliders and the tilt/twist labels.
##
## Differences from upstream:
##  * The joint's bodies are swapped. Upstream's body A is a static anchor and
##    body B the bollard; here body_a is the bollard and the empty body_b is the
##    world anchor. Frame A is the bollard's own frame and frame B is
##    re-seated after creation to upstream's frame A (the X -90 degree turn
##    that makes the bollard's Z axis world up). The relative rotation is
##    therefore the inverse of upstream's: the twist reads with the opposite
##    sign, which the symmetric limit and the identity spring target do not
##    care about, and the readout flips it back.
##  * Upstream has no ground (AddGroundBox is commented out). The grid floor
##    here is a visual only, with no collider, so it changes nothing.
##  * Upstream's disabled controls come back as dials: Hertz and Damping set
##    the joint spring live. Activate stands in for the disabled car: it gives
##    the bollard a sideways angular impulse that tips it about 45 degrees, so
##    the spring's recovery can be watched.
##  * The label shows upstream's disabled Render() readout, twist and tilt.

## Upstream's e_maxBollards / s_count / m_spacing.
const COUNT := 19
const SPACING := 1.8
const FIRST_X := -0.5 * SPACING * (COUNT - 1)
const PIVOT := Vector3(FIRST_X, 0.15, 0.0)
const CAPSULE_RADIUS := 0.15
const CAPSULE_LENGTH := 0.9  # centre to centre, along the body Z from the pivot
const HERTZ_RANGE := Vector2(0.5, 10.0)
const DAMPING_RANGE := Vector2(0.0, 2.0)
## A shove about world Z, in N m s, that tips the 78 kg bollard about 45 degrees.
const SHOVE := Vector3(0.0, 0.0, -110.0)

## Upstream SetView(20, 20, 0.9 * spacing * count + 10, {0, 0.5, 0}).
const VIEW_DISTANCE := 0.9 * SPACING * COUNT + 10.0
var camera_home := Vector3(0.0, 0.5, 0.0) + VIEW_DISTANCE * Vector3(
		sin(deg_to_rad(20.0)) * cos(deg_to_rad(20.0)),
		sin(deg_to_rad(20.0)),
		cos(deg_to_rad(20.0)) * cos(deg_to_rad(20.0)))
var camera_look_at := Vector3(0.0, 0.5, 0.0)

var _hertz := 1.5
var _damping := 0.3
var _twist_degrees := 0.0
var _world: Box3DWorld
var _bollard: Box3DBody
var _joint: Box3DBallJoint
var _label: Label3D
var _material := StandardMaterial3D.new()


func _ready() -> void:
	_world = $Box3DWorld
	process_physics_priority = 1  # read after the world's step, as upstream's Render

	var floor_visual := MeshInstance3D.new()
	floor_visual.name = "FloorVisual"
	var fm := BoxMesh.new()
	fm.size = Vector3(300.0, 2.0, 300.0)
	floor_visual.mesh = fm
	floor_visual.position = Vector3(0.0, -1.0, 0.0)
	floor_visual.material_override = preload("res://common/ground_grid.tres")
	add_child(floor_visual)

	# The joint frame z-axis is the bollard's longitudinal axis; frame A turns
	# it to world up, so the spring's identity target is "standing upright".
	var frame_q := Quaternion(Vector3.RIGHT, -0.5 * PI)

	# 180 degrees at the first bollard down to 0 at the last, capped at 176;
	# upstream's single bollard uses a literal 10 for the index.
	_twist_degrees = minf(180.0 * (1.0 - 10.0 / float(COUNT - 1)), 176.0)
	var twist_q := Quaternion(Vector3.BACK, deg_to_rad(_twist_degrees))

	_bollard = Box3DBody.new()
	_bollard.name = "Bollard"
	_bollard.body_type = Box3DBody.DYNAMIC
	_bollard.density = 1000.0  # b3DefaultShapeDef
	_bollard.angular_damping = 0.0  # b3DefaultBodyDef
	_bollard.friction = 0.5
	_bollard.transform = Transform3D(Basis(frame_q * twist_q), PIVOT)

	# Upstream's capsule runs {0,0,0} .. {0,0,0.9} in the body frame. The node's
	# capsule is centred and runs along its own Y, so it sits at the midpoint,
	# turned from Y onto Z.
	var shape := Box3DCollisionShape.new()
	shape.name = "Capsule"
	shape.shape_type = Box3DCollisionShape.CAPSULE
	shape.capsule_radius = CAPSULE_RADIUS
	shape.capsule_height = CAPSULE_LENGTH + 2.0 * CAPSULE_RADIUS
	shape.density = 1000.0
	shape.friction = 0.5
	shape.transform = Transform3D(Basis(Quaternion(Vector3.UP, Vector3.BACK)),
			Vector3(0.0, 0.0, 0.5 * CAPSULE_LENGTH))
	_bollard.add_child(shape)

	_material.albedo_color = Color(0.9, 0.75, 0.2)
	_material.roughness = 0.5
	var visual := MeshInstance3D.new()
	visual.name = "Visual"
	var cm := CapsuleMesh.new()
	cm.radius = CAPSULE_RADIUS
	cm.height = CAPSULE_LENGTH + 2.0 * CAPSULE_RADIUS
	visual.mesh = cm
	visual.transform = shape.transform
	visual.material_override = _material
	_bollard.add_child(visual)
	# A dark stripe up one side, so the twist is visible.
	var stripe := MeshInstance3D.new()
	stripe.name = "Stripe"
	var sm := BoxMesh.new()
	sm.size = Vector3(0.04, 0.02, CAPSULE_LENGTH)
	stripe.mesh = sm
	stripe.position = Vector3(0.0, CAPSULE_RADIUS, 0.5 * CAPSULE_LENGTH)
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.15, 0.15, 0.15)
	stripe.material_override = stripe_mat
	_bollard.add_child(stripe)
	_world.add_child(_bollard)

	_joint = Box3DBallJoint.new()
	_joint.name = "BollardJoint"
	_joint.transform = _bollard.transform  # frame A = the bollard's own frame
	_joint.body_a = NodePath("../Bollard")
	_joint.draw_scale = 0.3
	_joint.spring_enabled = true
	_joint.spring_hertz = _hertz
	_joint.spring_damping = _damping
	_joint.target_rotation = Quaternion.IDENTITY
	_joint.twist_limit_enabled = true
	_joint.twist_lower = -deg_to_rad(_twist_degrees)
	_joint.twist_upper = deg_to_rad(_twist_degrees)
	_world.add_child(_joint)
	# Frame B is on the world anchor, which sits at the joint origin with no
	# rotation: re-seat it to upstream's frame A rotation.
	_joint.set_local_frame_b(Transform3D(Basis(frame_q), Vector3.ZERO))

	_label = Label3D.new()
	_label.name = "Status"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 48
	_label.outline_size = 10
	_label.no_depth_test = true
	_label.position = PIVOT + Vector3(0.0, 1.8, 0.0)
	add_child(_label)
	_refresh()


func _physics_process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	var tilt := tilt_degrees()
	_label.modulate = Color(0.2, 0.8, 0.2) if tilt < 5.0 else Color(1.0, 0.27, 0.0)
	_label.text = "pinned twist %.0f\ntwist %.0f\ntilt %.0f" % [_twist_degrees, twist_degrees(), tilt]


## Angle between the bollard's axis and world up, as upstream's Render.
func tilt_degrees() -> float:
	var axis := _bollard.global_transform.basis.z.normalized()
	return rad_to_deg(acos(clampf(axis.y, -1.0, 1.0)))


## The joint's twist in upstream's sign (the bodies are swapped here).
func twist_degrees() -> float:
	return -rad_to_deg(_joint.get_current_twist_angle())


func pinned_twist_degrees() -> float:
	return _twist_degrees


func bollard() -> Box3DBody:
	return _bollard


func joint() -> Box3DBallJoint:
	return _joint


## Stands in for upstream's disabled car: tips the bollard over sideways.
func activate() -> void:
	_bollard.set_awake(true)
	_bollard.apply_angular_impulse(SHOVE)


# --- Sidebar dials: upstream's disabled Hertz and Damping sliders ----------

func sample_size_dials() -> Array:
	return [
		{
			"key": "hertz", "label": "Hertz", "value": _hertz,
			"min": HERTZ_RANGE.x, "max": HERTZ_RANGE.y, "step": 0.1,
			"tooltip": "Stiffness of the joint spring that pulls the bollard upright.",
		},
		{
			"key": "damping", "label": "Damping", "value": _damping,
			"min": DAMPING_RANGE.x, "max": DAMPING_RANGE.y, "step": 0.1,
			"tooltip": "Damping ratio of the joint spring. 1 is critical.",
		},
	]


func sample_size_hint(key: String, value: float) -> String:
	if key == "hertz":
		return "Spring %.1f Hz" % value
	return "Spring damping ratio %.1f" % value


func set_sample_size(key: String, value: float) -> void:
	if key == "hertz":
		_hertz = clampf(value, HERTZ_RANGE.x, HERTZ_RANGE.y)
		_joint.spring_hertz = _hertz
	elif key == "damping":
		_damping = clampf(value, DAMPING_RANGE.x, DAMPING_RANGE.y)
		_joint.spring_damping = _damping
