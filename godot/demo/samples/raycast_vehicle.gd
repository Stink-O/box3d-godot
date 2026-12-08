extends Node3D

## Raycast Vehicle -- a port of upstream's "Vehicle / Raycast Vehicle" sample
## (samples/sample_issues.cpp, RaycastVehicle). The chassis is the ONLY body:
## the wheels are rays. Each physics tick, before the world steps, every
## wheel casts from its mount down through the suspension travel plus the
## wheel radius, and wherever it finds ground it pushes the chassis with:
##  * a spring-damper suspension force along the ground normal (it only
##    pushes, so the car can leave the ground over the ramp);
##  * a lateral tyre force that cancels the contact's sideways slide;
##  * a rolling force that gives its share of the mass the driver's
##    acceleration (or the brake's deceleration);
##  * both tyre forces clipped to a friction circle of friction x load.
## The wheels are drawn where the rays put them and spun at ground speed.
## Compare the Car sample, where the wheels are real bodies on wheel joints.
##
## Drive with the ARROW KEYS (or W A S D while not flying the camera):
## Up/Down = throttle, Left/Right = steer, SPACE = brake. "Third Person"
## on the top bar follows the car. The chassis' centre of mass is lowered
## to near the floor, as upstream does, so it slides before it rolls.

const WHEEL_COUNT := 4
const VEHICLE_LAYER := 2  # upstream m_vehicleBit; the rays skip it
const HALF := Vector3(2.2, 0.7, 0.9)  # chassis half length, height, width

var suspension_hertz := 1.5
var suspension_damping_ratio := 0.45
var friction := 1.0
var wheel_radius := 0.35
var suspension_travel := 0.3
var engine_acceleration := 5.0
var brake_deceleration := 8.0
var max_steering_angle := 0.15 * PI

## Upstream SetView(25, 20, 12, {0, 1, 0}).
var camera_home := Vector3(0.0, 1.0, 0.0) + 12.0 * Vector3(
		sin(deg_to_rad(25.0)) * cos(deg_to_rad(20.0)),
		sin(deg_to_rad(20.0)),
		cos(deg_to_rad(25.0)) * cos(deg_to_rad(20.0)))
var camera_look_at := Vector3(0.0, 1.0, 0.0)

var _world: Box3DWorld
var _chassis: Box3DBody
var _wheels: Array[Dictionary] = []
var _wheel_visuals: Array[MeshInstance3D] = []
var _steering_angle := 0.0
var _speedo: Label3D
var _cam: Camera3D
## Scripted controls for tests: [throttle, brake, steer] or empty for keys.
var _autopilot: Array = []


func _ready() -> void:
	_world = $Box3DWorld
	_cam = get_viewport().get_camera_3d()

	var ground := Box3DBody.new()
	ground.name = "Ground"
	ground.body_type = Box3DBody.STATIC
	ground.box_size = Vector3(300.0, 2.0, 300.0)
	ground.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(_box_visual(ground.box_size, preload("res://common/ground_grid.tres")))
	_world.add_child(ground)

	# A ramp to show the suspension working.
	var ramp := Box3DBody.new()
	ramp.name = "Ramp"
	ramp.body_type = Box3DBody.STATIC
	ramp.box_size = Vector3(12.0, 1.0, 8.0)
	ramp.position = Vector3(15.0, -0.5, 0.0)
	ramp.rotation = Vector3(0.0, 0.0, 0.1)
	var ramp_mat := StandardMaterial3D.new()
	ramp_mat.albedo_color = Color(0.55, 0.6, 0.65)
	ramp.add_child(_box_visual(ramp.box_size, ramp_mat))
	_world.add_child(ramp)

	# The chassis has its own layer so the wheel rays can skip it.
	_chassis = Box3DBody.new()
	_chassis.name = "Chassis"
	_chassis.box_size = 2.0 * HALF
	_chassis.density = 130.0
	_chassis.angular_damping = 0.0  # b3DefaultBodyDef
	_chassis.collision_layer = VEHICLE_LAYER
	_chassis.position = Vector3(0.0, 1.2, 0.0)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.8, 0.25, 0.2)
	body_mat.roughness = 0.4
	_chassis.add_child(_box_visual(_chassis.box_size, body_mat))
	_world.add_child(_chassis)

	# A car tips over when its lateral acceleration exceeds half the track
	# divided by the height of its centre of mass. Lower the centre to near
	# the floor, where the heavy parts of a car are.
	var md: Dictionary = _chassis.get_mass_data()
	_chassis.set_mass_data(md["mass"], Vector3(0.0, -0.45, 0.0), md["inertia"])

	# Mounts: the top of each wheel's travel, inside the chassis at the sides.
	# +X is forward.
	var axle := 0.75 * HALF.x
	var mount_height := -0.3
	for i in WHEEL_COUNT:
		var front := i < 2
		var side := HALF.z if i % 2 == 0 else -HALF.z
		_wheels.append({
			"mount": Vector3(axle if front else -axle, mount_height, side),
			"steered": front,
			"length": suspension_travel,
			"grounded": false,
			"spin_angle": 0.0,
			"spin_speed": 0.0,
		})
	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color(0.18, 0.18, 0.2)
	tyre_mat.roughness = 0.9
	for i in WHEEL_COUNT:
		var v := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = wheel_radius
		cyl.bottom_radius = wheel_radius
		cyl.height = 0.25
		cyl.radial_segments = 12
		v.mesh = cyl
		v.material_override = tyre_mat
		RenderPose.per_frame(v)
		add_child(v)
		_wheel_visuals.append(v)

	_speedo = Label3D.new()
	_speedo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_speedo.font_size = 48
	_speedo.outline_size = 12
	RenderPose.per_frame(_speedo)
	add_child(_speedo)


func _box_visual(size: Vector3, mat: Material) -> MeshInstance3D:
	var v := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	v.mesh = m
	v.material_override = mat
	return v


# --- Shell toggle: third-person chase camera, as in the Car sample ---

func get_toggle_label() -> String:
	return "Third Person"


func set_toggled(on: bool) -> void:
	if _cam == null or not _cam.has_method("set_follow"):
		return
	if on:
		_cam.set_follow(_chassis, Vector3(-9.0, 3.2, 0.0), 0.6)
	else:
		_cam.clear_follow()


## Scripted driving (tests): hold these controls instead of the keyboard.
## An empty call goes back to the keys.
func autopilot(throttle := 0.0, brake := 0.0, steer := 0.0, on := true) -> void:
	_autopilot = [throttle, brake, steer] if on else []


func wheel_states() -> Array[Dictionary]:
	return _wheels


func forward_speed() -> float:
	return _chassis.get_linear_velocity().dot(_chassis.global_transform.basis.x)


func _read_controls() -> Array:
	if not _autopilot.is_empty():
		return _autopilot
	var driving: bool = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			or (_cam != null and _cam.has_method("is_following") and _cam.is_following())
	var throttle := 0.0
	if Input.is_key_pressed(KEY_UP) or (driving and Input.is_key_pressed(KEY_W)):
		throttle += 1.0
	if Input.is_key_pressed(KEY_DOWN) or (driving and Input.is_key_pressed(KEY_S)):
		throttle -= 1.0
	var steer := 0.0
	if Input.is_key_pressed(KEY_LEFT) or (driving and Input.is_key_pressed(KEY_A)):
		steer += 1.0
	if Input.is_key_pressed(KEY_RIGHT) or (driving and Input.is_key_pressed(KEY_D)):
		steer -= 1.0
	var brake := 1.0 if Input.is_key_pressed(KEY_SPACE) else 0.0
	return [throttle, brake, steer]


# This node is the world's parent, so its physics process runs before the
# world steps: the forces land on the coming step, as upstream's Step() does.
func _physics_process(delta: float) -> void:
	if delta <= 0.0:
		return
	var c := _read_controls()
	_steering_angle = max_steering_angle * float(c[2])
	_update_wheels(delta, float(c[0]), float(c[1]), _steering_angle)


func _update_wheels(time_step: float, throttle: float, brake: float, steer: float) -> void:
	var xf := _chassis.global_transform
	var forward := xf.basis.x
	# The acceleration the driver asks for along the nose. The brake opposes
	# the motion and is capped at what stops it this step.
	var speed := _chassis.get_linear_velocity().dot(forward)
	var acceleration := engine_acceleration * throttle
	var stopping := minf(brake_deceleration * brake, absf(speed) / time_step)
	acceleration -= stopping if speed > 0.0 else -stopping
	for wheel in _wheels:
		_update_wheel(wheel, xf, time_step, acceleration, steer)


func _update_wheel(wheel: Dictionary, xf: Transform3D, time_step: float, acceleration: float, steer: float) -> void:
	var up := xf.basis.y
	var forward := xf.basis.x
	var reach := suspension_travel + wheel_radius
	var mount: Vector3 = xf * (wheel["mount"] as Vector3)
	var hit := _world.raycast(mount, mount - reach * up, ~VEHICLE_LAYER, VEHICLE_LAYER)
	var grounded: bool = hit.get("hit", false)
	wheel["grounded"] = grounded
	var fraction: float = hit["fraction"] if grounded else 1.0
	wheel["length"] = fraction * reach - wheel_radius
	# A wheel turns at the speed of the ground under it, and keeps it in the air.
	wheel["spin_angle"] = wrapf(wheel["spin_angle"] + wheel["spin_speed"] * time_step, -PI, PI)
	if not grounded:
		return
	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]

	# Each wheel carries an equal share of the mass; the spring rate gives
	# that share the requested natural frequency.
	var share := _chassis.get_mass() / WHEEL_COUNT
	var omega := TAU * suspension_hertz
	var stiffness := share * omega * omega
	var damping := 2.0 * suspension_damping_ratio * share * omega

	# Suspension. It only pushes: a negative load would pull the chassis
	# onto the ground and hold it there through a jump.
	var compression := (1.0 - fraction) * reach
	var compression_speed := -_chassis.get_point_velocity(mount).dot(up)
	var load := maxf(stiffness * compression + damping * compression_speed, 0.0)
	_chassis.apply_force_at_point(load * normal, point)

	# Rolling direction in the contact plane, and the direction across it.
	var heading := forward
	if wheel["steered"]:
		heading = forward.rotated(up, steer)
	var rolling := (heading - heading.dot(normal) * normal).normalized()
	var lateral := normal.cross(rolling)

	# Lateral force cancels the sideways slide in one step; the rolling force
	# gives this wheel's share the requested acceleration, resolved onto the
	# wheel, so a steered wheel puts less of it into the nose direction.
	var contact_velocity := _chassis.get_point_velocity(point)
	var lateral_force := -share * contact_velocity.dot(lateral) / time_step
	var rolling_force := share * acceleration * forward.dot(rolling)

	# Rolling along +X turns the wheel backwards about its axle, the chassis' +Z.
	wheel["spin_speed"] = -contact_velocity.dot(rolling) / wheel_radius

	# Friction circle: the tyre cannot give more than friction times its load.
	var max_force := friction * load
	var magnitude := sqrt(lateral_force * lateral_force + rolling_force * rolling_force)
	if magnitude > max_force:
		lateral_force *= max_force / magnitude
		rolling_force *= max_force / magnitude
	_chassis.apply_force_at_point(rolling_force * rolling + lateral_force * lateral, point)


func _process(_delta: float) -> void:
	# Drawn from the chassis' rendered pose, or the wheels would hop at tick
	# rate against the smoothly drawn body. The suspension lengths are
	# per-tick, which is how far the springs really are.
	var xf := RenderPose.of(_chassis)
	var down := -xf.basis.y
	# CylinderMesh runs along Y; this turns it onto the axle, the chassis' Z.
	var cylinder_to_axle := Basis(Vector3.RIGHT, 0.5 * PI)
	for i in WHEEL_COUNT:
		var wheel: Dictionary = _wheels[i]
		var mount: Vector3 = xf * (wheel["mount"] as Vector3)
		var center: Vector3 = mount + float(wheel["length"]) * down
		var steer := _steering_angle if wheel["steered"] else 0.0
		var b := xf.basis * Basis(Vector3.UP, steer) * Basis(Vector3.BACK, float(wheel["spin_angle"])) * cylinder_to_axle
		_wheel_visuals[i].global_transform = Transform3D(b, center)
	_speedo.text = "%.1f m/s" % forward_speed()
	_speedo.global_position = xf.origin + Vector3(0, 1.9, 0)
