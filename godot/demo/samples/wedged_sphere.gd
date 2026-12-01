extends Node3D

## Wedged Sphere -- a port of upstream's "Mesh / Wedged Sphere" sample
## (samples/sample_mesh.cpp, WedgedSphere). A static triangle mesh shaped as an
## icosphere of radius 1, wound so every triangle faces the centre, with a
## dynamic sphere fitted inside it. The sphere is a few millimetres LARGER
## than the cavity, so it touches every triangle at once, and since every
## contact normal is different the manifolds cannot be merged: from a voxel
## cavity filled with wedged debris. The sphere should stay inside and go to
## sleep, and the readout says how many contact points it carries, how fast it
## moves, how far its centre strays, and when it falls asleep.
##
## The cavity's flat faces sit inside the unit sphere, and the closest one
## bounds the largest sphere that fits ("cavity radius"). The ball's radius is
## that plus Fit millimetres. If its centre ever strays farther than the
## cavity radius it has tunnelled, and the readout says FAIL.
##
## Controls: Activate is upstream's Kick (6, 7, 3.9 m/s). The dials are its
## triangle count radio buttons (2, 3 or 4 subdivisions: 320, 1280 or 5120
## triangles) and its Fit slider; changing either rebuilds, which also stands
## in for upstream's Reset button.
##
## Differences from upstream: the binding's contact poll does not expose
## b3ContactData.manifoldCount, so the readout counts manifold POINTS instead.
## While the ball is wedged each manifold holds one point and the count sits at
## Box3D's cap of 8 manifolds per shape pair, the number upstream shows; a
## loose ball rolling about can carry more points than manifolds. The cavity is
## drawn through Box3DGeometry.make_array_mesh, which shows the inward-facing
## side, so from outside the near half is see-through.

const SUBDIV_RANGE := Vector2(2.0, 4.0)
const FIT_RANGE := Vector2(-20.0, 20.0)
const KICK := Vector3(6.0, 7.0, 3.9)

## Upstream SetView(45, 20, 4, origin).
var camera_home := 4.0 * Vector3(
		sin(deg_to_rad(45.0)) * cos(deg_to_rad(20.0)),
		sin(deg_to_rad(20.0)),
		cos(deg_to_rad(45.0)) * cos(deg_to_rad(20.0)))
var camera_look_at := Vector3.ZERO

var subdivisions := 3
var fit := 5.0  # millimetres; positive is a sphere larger than the cavity

var _world: Box3DWorld
var _cavity: Box3DBody
var _ball: Box3DBody
var _label: Label3D
var _triangle_count := 0
var _inscribed_radius := 1.0
var _radius := 1.0
var _build_step := 0
var _step_count := 0
var _sleep_step := -1
var _manifold_count := 0
var _max_manifold_count := 0
var _max_offset := 0.0
var _max_speed := 0.0
var _speed := 0.0
var _offset := 0.0


func _ready() -> void:
	_world = $Box3DWorld
	process_physics_priority = 1  # read after the world's step, as upstream's Step

	_label = Label3D.new()
	_label.name = "Status"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 24
	_label.outline_size = 8
	_label.no_depth_test = true
	_label.modulate = Color(1.0, 0.95, 0.4)
	_label.position = Vector3(0.0, 1.6, 0.0)
	add_child(_label)

	build()


static func _subdivide(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, depth: int) -> void:
	if depth == 0:
		out.append(a)
		out.append(b)
		out.append(c)
		return
	var ab := (a + b).normalized()
	var bc := (b + c).normalized()
	var ca := (c + a).normalized()
	_subdivide(out, a, ab, ca, depth - 1)
	_subdivide(out, ab, b, bc, depth - 1)
	_subdivide(out, ca, bc, c, depth - 1)
	_subdivide(out, ab, bc, ca, depth - 1)


## Upstream's Build(): the inward icosphere mesh and the fitted ball.
func build() -> void:
	if _ball != null:
		_ball.free()
		_cavity.free()

	var t := 0.5 * (1.0 + sqrt(5.0))
	var corners := [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1),
	]
	var faces := [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4],
		[11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8],
		[3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]
	var vertices := PackedVector3Array()
	for f in faces:
		_subdivide(vertices, (corners[f[0]] as Vector3).normalized(),
				(corners[f[1]] as Vector3).normalized(),
				(corners[f[2]] as Vector3).normalized(), subdivisions)
	_triangle_count = vertices.size() / 3

	# The flat faces sit inside the unit sphere; the closest bounds the ball.
	_inscribed_radius = 1.0
	var indices := PackedInt32Array()
	indices.resize(vertices.size())
	for i in _triangle_count:
		var a := vertices[3 * i]
		var b := vertices[3 * i + 1]
		var c := vertices[3 * i + 2]
		var n := (b - a).cross(c - a).normalized()
		_inscribed_radius = minf(_inscribed_radius, absf(n.dot(a)))
		# Reverse the winding so the triangles face the centre.
		indices[3 * i] = 3 * i
		indices[3 * i + 1] = 3 * i + 2
		indices[3 * i + 2] = 3 * i + 1

	_cavity = Box3DBody.new()
	_cavity.name = "Cavity"
	_cavity.body_type = Box3DBody.STATIC
	_cavity.shape_type = Box3DBody.MESH
	_cavity.mesh_weld_tolerance = 1.0e-4
	_cavity.mesh_indices = indices
	_cavity.mesh_vertices = vertices
	var cv := MeshInstance3D.new()
	cv.name = "Visual"
	cv.mesh = Box3DGeometry.make_array_mesh({"vertices": vertices, "indices": indices})
	var cavity_mat := StandardMaterial3D.new()
	cavity_mat.albedo_color = Color(0.45, 0.5, 0.58)
	cavity_mat.roughness = 0.85
	cv.material_override = cavity_mat
	_cavity.add_child(cv)
	_world.add_child(_cavity)

	_radius = _inscribed_radius + 0.001 * fit
	_ball = Box3DBody.new()
	_ball.name = "Ball"
	_ball.shape_type = Box3DBody.SPHERE
	_ball.sphere_radius = _radius
	_ball.density = 1000.0  # b3DefaultShapeDef
	_ball.angular_damping = 0.0  # b3DefaultBodyDef
	var bv := MeshInstance3D.new()
	bv.name = "Visual"
	var sm := SphereMesh.new()
	sm.radius = _radius
	sm.height = 2.0 * _radius
	bv.mesh = sm
	var ball_mat := StandardMaterial3D.new()
	ball_mat.albedo_color = Color(0.85, 0.55, 0.3)
	ball_mat.roughness = 0.4
	bv.material_override = ball_mat
	_ball.add_child(bv)
	# A band so the spin shows.
	var band := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.02 * _radius, 0.08, 0.08)
	band.mesh = bm
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = Color(0.2, 0.2, 0.25)
	band.material_override = band_mat
	_ball.add_child(band)
	_world.add_child(_ball)

	_build_step = _step_count
	_sleep_step = -1
	_manifold_count = 0
	_max_manifold_count = 0
	_max_offset = 0.0
	_max_speed = 0.0
	_refresh()


func _physics_process(_delta: float) -> void:
	_step_count += 1
	_manifold_count = 0
	for c in _ball.get_contacts():
		if c["collider"] == _cavity:
			_manifold_count += (c["points"] as Array).size()
	# Surface speed counts spin.
	_speed = _ball.get_linear_velocity().length() + _radius * _ball.get_angular_velocity().length()
	_offset = _ball.global_position.length()
	_max_manifold_count = maxi(_max_manifold_count, _manifold_count)
	_max_offset = maxf(_max_offset, _offset)
	_max_speed = maxf(_max_speed, _speed)
	if _ball.is_awake():
		_sleep_step = -1
	elif _sleep_step < 0:
		_sleep_step = _step_count - _build_step
	_refresh()


func _refresh() -> void:
	var lines := PackedStringArray([
		"triangles = %d, sphere radius = %.4f m, cavity radius = %.4f m" % [_triangle_count, _radius, _inscribed_radius],
		"manifold points = %d, max %d" % [_manifold_count, _max_manifold_count],
		"speed = %.3f m/s, max %.3f" % [_speed, _max_speed],
		"center offset = %.1f mm, max %.1f" % [1000.0 * _offset, 1000.0 * _max_offset],
	])
	if _sleep_step < 0:
		lines.append("awake for %d steps" % (_step_count - _build_step))
	else:
		lines.append("asleep after %d steps" % _sleep_step)
	if _max_offset > _inscribed_radius:
		lines.append("FAIL: tunneled")
	_label.text = "\n".join(lines)


## Readout for tests: the same numbers the label shows.
func stats() -> Dictionary:
	return {
		"triangles": _triangle_count, "radius": _radius, "cavity_radius": _inscribed_radius,
		"manifolds": _manifold_count, "max_manifolds": _max_manifold_count,
		"max_speed": _max_speed, "max_offset": _max_offset, "sleep_step": _sleep_step,
		"tunneled": _max_offset > _inscribed_radius,
	}


func ball() -> Box3DBody:
	return _ball


## Upstream's Kick button.
func activate() -> void:
	_ball.set_linear_velocity(KICK)
	_ball.set_awake(true)
	_sleep_step = -1


# --- Sidebar dials: upstream's triangle count and Fit controls -------------

func sample_size_dials() -> Array:
	return [
		{
			"key": "subdivisions", "label": "Subdivisions", "value": subdivisions,
			"min": SUBDIV_RANGE.x, "max": SUBDIV_RANGE.y, "step": 1,
			"tooltip": "Icosphere subdivisions: 2, 3 or 4 is 320, 1280 or 5120 triangles. Rebuilds.",
		},
		{
			"key": "fit", "label": "Fit (mm)", "value": fit,
			"min": FIT_RANGE.x, "max": FIT_RANGE.y, "step": 1,
			"tooltip": "Ball radius minus cavity radius, in millimetres. Positive is a ball larger than the cavity. Rebuilds.",
		},
	]


func sample_size_hint(key: String, value: float) -> String:
	if key == "subdivisions":
		return "%d triangles (rebuilds)" % (20 * int(pow(4.0, int(value))))
	return "Ball %+.0f mm against the cavity (rebuilds)" % value


func set_sample_size(key: String, value: float) -> void:
	if key == "subdivisions":
		subdivisions = clampi(int(value), int(SUBDIV_RANGE.x), int(SUBDIV_RANGE.y))
	elif key == "fit":
		fit = clampf(value, FIT_RANGE.x, FIT_RANGE.y)
	build()
