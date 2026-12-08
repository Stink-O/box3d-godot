extends Node3D

## Dynamic Mover: a port of upstream's "Character / Dynamic Mover" sample
## (samples/sample_character.cpp, DynamicMoverSample). The character is a
## Box3DDynamicCharacter, which IS upstream's DynamicMover
## (samples/dynamic_mover.cpp): a rotation-locked dynamic capsule driven by a
## mover joint and held up by a pogo spring on a downward ray. Because it is a
## real body it rides the rope bridge, tips the seesaw, shoves the door and the
## big ball, gets swatted by the sweeper and is thrown by explosions.
##
## The level is upstream's, piece for piece and at upstream's coordinates:
## stairs and a ramp up to an 18 plank suspension bridge, two ledges joined by
## a vertical and a horizontal moving platform (kinematic, tagged with the
## platform material id so the mover rides them), a seesaw, a sprung door, a
## 400 ball pit of springy welded spheres, a pressure plate that fires an
## explosion and launches the mover, 3072 skittles hanging asleep above the
## plate, a big rolling ball, a motorised sweeper, a pillar jump puzzle, four
## slope tests (wall, ramp, steep, curb) and a 100 box planar pyramid. Gold
## gems are sensors the mover collects.
##
## Controls: W A S D move (relative to the camera), Space jumps (a fresh press
## each time), Shift sprints (1.5x), Ctrl walks (0.25x), V toggles the probe
## rays. The shell's switch is upstream's third-person camera; hold right mouse
## in it to orbit. Activate puts the mover back at the start.
##
## Left out: upstream's ImGui sliders (the most useful ones are the sidebar
## dials below instead), its box-shaped mover swap, the camera "align for
## video" key, and the shoulder launcher (aim with right mouse, shoot with left)
## because the shell already owns those mouse buttons and its own F / click
## shot throws balls into the scene.

const START_POSITION := Vector3(0.0, 1.5, 0.0)

## Upstream's filter bits (sample_character.cpp:1830-1836).
const STATIC_BIT := 0x1
const MOVER_BIT := 0x2
const GEM_BIT := 0x4
const DYNAMIC_BIT := 0x10
const PROJECTILE_BIT := 0x20
const DEBRIS_BIT := 0x40

const PLATFORM_MATERIAL := 7
const PLATFORM_COUNT := 2
const PILLAR_COUNT := 6
const SWEEPER_CENTER := Vector3(0.0, 0.0, -16.0)
const PLATE_CENTER := Vector3(0.0, 0.05, 26.5)
const PLATE_TRAVEL := 0.1

const GEM_POSITIONS := [
	Vector3(0.0, 1.2, 5.0), Vector3(-6.0, 2.2, 6.0), Vector3(-6.0, 3.2, 11.0),
	Vector3(0.0, 3.2, 11.0), Vector3(6.0, 3.2, 11.0), Vector3(6.0, 2.2, 6.0),
	Vector3(18.0, 5.2, 0.0), Vector3(25.0, 5.2, 0.0), Vector3(32.0, 5.2, 0.0),
	Vector3(-17.0, 2.2, 0.0), Vector3(-10.0, 4.4, -8.0), Vector3(6.0, 1.2, -9.5),
	Vector3(3.0, 1.2, -16.0), Vector3(-3.0, 1.2, -16.0), Vector3(0.0, 1.2, -19.0),
	Vector3(0.0, 1.2, -13.0),
	# The last gem sits on the top pillar (replaced in _build_gems).
	Vector3(-20.0, 0.0, 0.0),
]

## Upstream's speed modifiers (sample_character.cpp:1730-1738).
const WALK_SCALE := 0.25
const SPRINT_SCALE := 1.5

## Sidebar dial ranges.
const PYRAMID_RANGE := Vector2i(0, 100)
const JUMP_RANGE := Vector2(0.0, 20.0)
const SPEED_RANGE := Vector2(0.0, 20.0)
const GRAVITY_RANGE := Vector2(0.0, 4.0)

## Upstream frames this with SetView(180, 20, 6, start) in third person. The
## opening shot is an establishing view from behind the start, looking down the
## course at the bridge; the switch gives upstream's chase camera.
var camera_home := Vector3(0.0, 6.0, -9.0)
var camera_look_at := Vector3(0.0, 1.5, 8.0)

## Upstream's large pyramid (100 boxes a side, 5050 bodies). A dial.
var _pyramid_base := 100
var _jump_speed := 7.0
var _max_speed := 6.0
var _gravity_scale := 1.5

var _world: Box3DWorld
var _ground: Box3DBody
var _mover: Box3DDynamicCharacter
var _cam: Camera3D
var _platforms: Array[Box3DBody] = []
var _gems: Array[Box3DBody] = []
var _gem_tilt := Basis()
var _pyramid: Box3DMultiMeshRenderer
var _plate_joint: Box3DSliderJoint
var _plate_armed := true
## How many times the plate has gone off. Read by the selftest.
var plate_fired := 0
var gems_collected := 0
var _time := 0.0
var _jump_released := true
var _draw_probes := true
var _probe_held := false
var _keys_moving := false

var _skittles: Array[Box3DBody] = []
var _skittle_mm: MultiMesh
var _hud: Label3D
var _overlay: ImmediateMesh


func _ready() -> void:
	_world = $Box3DWorld
	_cam = get_viewport().get_camera_3d()
	_build_ground()
	_build_mover()
	_build_stairs()
	var towers := _build_towers()
	_build_bridge(towers)
	_add_ramp(Vector3(6.0, 2.0, 9.0), Vector3(6.0, 0.0, 3.5), 1.5, Color.OLIVE_DRAB)
	# Wall, ramp, steep and curb.
	_add_ramp(Vector3(20.0, 3.0, -40.0), Vector3(20.0, -0.5, -40.0), 5.0, Color.LIGHT_STEEL_BLUE)
	_add_ramp(Vector3(35.0, 3.0, -46.0), Vector3(35.0, -0.5, -39.5), 5.0, Color.LIGHT_STEEL_BLUE)
	_add_ramp(Vector3(50.0, 3.0, -42.5), Vector3(50.0, -0.5, -39.5), 5.0, Color.LIGHT_STEEL_BLUE)
	_add_ramp(Vector3(65.0, 0.25, -40.0), Vector3(65.0, -0.5, -40.0), 5.0, Color.LIGHT_STEEL_BLUE)
	_build_ledges()
	_build_platforms()
	_build_seesaw()
	_build_pyramid()
	_build_door()
	_build_ball_pit()
	_build_pressure_plate()
	_build_skittles()
	_build_big_ball()
	_build_sweeper()
	_build_pillars()
	_build_gems()
	_build_hud()
	_build_overlay()


## The shell's Activate button: back to the start, at rest.
func activate() -> void:
	_mover.teleport(Transform3D(Basis(), START_POSITION))
	_mover.set_linear_velocity(Vector3.ZERO)
	_mover.move_input = Vector3.ZERO


# --- Shell toggle: upstream's third-person camera ----------------------------

func get_toggle_label() -> String:
	return "Third Person"


func set_toggled(on: bool) -> void:
	if _cam == null or not _cam.has_method("set_follow"):
		return
	if on:
		# Upstream's SetView(180, 20, 6): a 6 m boom pitched 20 degrees.
		_cam.set_follow(_mover, Vector3(-6.0 * cos(deg_to_rad(20.0)), 6.0 * sin(deg_to_rad(20.0)), 0.0), 0.5)
	else:
		_cam.clear_follow()


# --- Sidebar dials: upstream's sliders and the pyramid size ------------------

func sample_size_dials() -> Array:
	return [
		{
			"key": "pyramid", "label": "Pyramid base", "value": _pyramid_base,
			"min": PYRAMID_RANGE.x, "max": PYRAMID_RANGE.y, "step": 1,
			"tooltip": "Boxes along the bottom row of the pyramid past the seesaw. Upstream's is 100 (5050 boxes).",
		},
		{
			"key": "jump", "label": "Jump speed", "value": _jump_speed,
			"min": JUMP_RANGE.x, "max": JUMP_RANGE.y, "step": 0.1,
			"tooltip": "Upward speed a jump gives the mover, in m/s.",
		},
		{
			"key": "speed", "label": "Max speed", "value": _max_speed,
			"min": SPEED_RANGE.x, "max": SPEED_RANGE.y, "step": 0.5,
			"tooltip": "Top walking speed in m/s, before sprint or walk.",
		},
		{
			"key": "gravity", "label": "Gravity scale", "value": _gravity_scale,
			"min": GRAVITY_RANGE.x, "max": GRAVITY_RANGE.y, "step": 0.1,
			"tooltip": "The mover's own gravity scale. Heavier falls snap down faster.",
		},
	]


func sample_size_hint(key: String, value: float) -> String:
	match key:
		"pyramid":
			var n := int(value)
			return "%d boxes in the pyramid (rebuilds it)" % (n * (n + 1) / 2)
		"jump":
			return "Jump speed %.1f m/s" % value
		"speed":
			return "Max speed %.1f m/s" % value
		_:
			return "Mover gravity scale %.1f" % value


func set_sample_size(key: String, value: float) -> void:
	match key:
		"pyramid":
			_pyramid_base = clampi(int(value), PYRAMID_RANGE.x, PYRAMID_RANGE.y)
			if is_inside_tree():
				_build_pyramid()
		"jump":
			_jump_speed = clampf(value, JUMP_RANGE.x, JUMP_RANGE.y)
		"speed":
			_max_speed = clampf(value, SPEED_RANGE.x, SPEED_RANGE.y)
		"gravity":
			_gravity_scale = clampf(value, GRAVITY_RANGE.x, GRAVITY_RANGE.y)
	if _mover != null:
		_apply_tuning()


func _apply_tuning() -> void:
	_mover.jump_speed = _jump_speed
	_mover.max_speed = _max_speed
	_mover.gravity_scale = _gravity_scale


# --- Per tick -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	# Upstream's Step (sample_character.cpp:1703-1745): drive the platforms to
	# where they should be after this step, then feed the mover its input.
	_time += delta
	for i in _platforms.size():
		_platforms[i].set_target_transform(Transform3D(Basis(), _platform_position(i, _time)), delta)
	for gem in _gems:
		if is_instance_valid(gem):
			gem.set_target_transform(Transform3D(Basis(Vector3.UP, 2.0 * _time) * _gem_tilt,
					gem.global_position), delta)

	var throttle := Vector2.ZERO
	var jump := false
	var walk := false
	var sprint := false
	var steering: bool = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			or (_cam != null and _cam.has_method("is_following") and _cam.is_following())
	if steering:
		if Input.is_key_pressed(KEY_W): throttle.x += 1.0
		if Input.is_key_pressed(KEY_S): throttle.x -= 1.0
		if Input.is_key_pressed(KEY_A): throttle.y -= 1.0
		if Input.is_key_pressed(KEY_D): throttle.y += 1.0
		jump = Input.is_key_pressed(KEY_SPACE)
		walk = Input.is_key_pressed(KEY_CTRL)
		sprint = Input.is_key_pressed(KEY_SHIFT)

	# Jumping again needs a fresh press.
	if jump:
		if _jump_released and _mover.jump():
			_jump_released = false
	else:
		_jump_released = true

	_mover.speed_scale = WALK_SCALE if walk else (SPRINT_SCALE if sprint else 1.0)
	if throttle != Vector2.ZERO:
		var forward := Vector3.FORWARD
		var right := Vector3.RIGHT
		if _cam != null:
			forward = -_cam.global_transform.basis.z
			right = _cam.global_transform.basis.x
		forward.y = 0.0
		right.y = 0.0
		var move := forward.normalized() * throttle.x + right.normalized() * throttle.y
		_mover.move_input = move.limit_length(1.0)
		_keys_moving = true
	elif _keys_moving:
		# Only the release clears it, so a script can drive move_input too.
		_mover.move_input = Vector3.ZERO
		_keys_moving = false

	var probe_now := Input.is_key_pressed(KEY_V)
	if probe_now and not _probe_held:
		_draw_probes = not _draw_probes
	_probe_held = probe_now

	_update_pressure_plate()


## UpdatePressurePlate (sample_character.cpp:1439-1459): when the plate
## bottoms out it fires an explosion under itself and launches the mover; it
## re-arms once it springs back to the top.
func _update_pressure_plate() -> void:
	var translation := _plate_joint.get_translation()
	if _plate_armed and translation < -PLATE_TRAVEL + 0.01:
		_world.explode(PLATE_CENTER + Vector3(0.0, -0.1, 0.0), 10.0, 3000.0, 10.0)
		_mover.launch()
		_plate_armed = false
		plate_fired += 1
	elif not _plate_armed and translation > -0.01:
		_plate_armed = true


func _process(_delta: float) -> void:
	_update_skittles()
	_update_hud()
	_draw_overlay()


func _platform_position(index: int, time: float) -> Vector3:
	if index == 0:
		# Vertical
		return Vector3(14.0, 1.95 - 1.95 * cos(0.6 * time), 0.0)
	# Horizontal
	return Vector3(25.0 - 3.5 * cos(0.5 * time), 3.9, 0.0)


func _pillar_top(index: int) -> Vector3:
	return Vector3(-20.0, 0.5 + 0.6 * index, -3.0 - 5.0 * index)


# --- Level ---------------------------------------------------------------------

func _build_ground() -> void:
	_ground = Box3DBody.new()
	_ground.name = "Ground"
	_ground.body_type = Box3DBody.STATIC
	_ground.box_size = Vector3(300.0, 2.0, 300.0)
	_ground.position = Vector3(0.0, -1.0, 0.0)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = _ground.box_size
	visual.mesh = mesh
	visual.material_override = preload("res://common/ground_grid.tres")
	_ground.add_child(visual)
	_world.add_child(_ground)


func _build_mover() -> void:
	_mover = Box3DDynamicCharacter.new()
	_mover.name = "Mover"
	_mover.position = START_POSITION
	_mover.collision_layer = MOVER_BIT
	_mover.collision_mask = ~DEBRIS_BIT
	_mover.platform_material_id = PLATFORM_MATERIAL
	var visual := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.3
	mesh.height = 1.6
	visual.mesh = mesh
	visual.material_override = _material(Color(0.35, 0.55, 0.95), 0.4)
	_mover.add_child(visual)
	_world.add_child(_mover)
	_apply_tuning()


## Stairs up to the bridge: ten boxes in one static body.
func _build_stairs() -> void:
	var stairs := _static_body("Stairs", Vector3.ZERO)
	var mat := _material(Color.OLIVE_DRAB)
	for i in range(10):
		var half_height := 0.1 * (i + 1)
		_add_box_shape(stairs, Vector3(1.5, half_height, 0.3),
				Transform3D(Basis(), Vector3(-6.0, half_height, 3.3 + 0.6 * i)), mat)
	_world.add_child(stairs)


func _build_towers() -> Array[Box3DBody]:
	var towers: Array[Box3DBody] = []
	var mat := _material(Color.SLATE_GRAY)
	for i in range(2):
		var tower := _static_body("Tower%d" % i, Vector3(-6.0 if i == 0 else 6.0, 1.0, 11.0))
		_add_box_shape(tower, Vector3(1.5, 1.0, 2.0), Transform3D(), mat)
		_world.add_child(tower)
		towers.append(tower)
	return towers


## Suspension bridge: 18 planks on hinges across the bridge (local Z), each
## hinge motor a little joint friction.
func _build_bridge(towers: Array[Box3DBody]) -> void:
	var plank_count := 18
	var plank_length := 9.0 / plank_count
	var x_base := -4.5
	var y := 1.95
	var z := 11.0
	var mat := _material(Color.BURLYWOOD)
	var prev: Box3DBody = towers[0]
	for i in range(plank_count):
		var plank := Box3DBody.new()
		plank.name = "Plank%d" % i
		plank.position = Vector3(x_base + plank_length * (i + 0.5), y, z)
		plank.angular_damping = 0.5
		plank.density = 300.0
		plank.box_size = 2.0 * Vector3(0.5 * plank_length - 0.01, 0.05, 0.75)
		plank.add_child(_box_visual(plank.box_size, mat))
		_world.add_child(plank)
		_bridge_hinge(prev, plank, Vector3(x_base + plank_length * i, y, z))
		prev = plank
	_bridge_hinge(prev, towers[1], Vector3(x_base + plank_length * plank_count, y, z))


func _bridge_hinge(a: Box3DBody, b: Box3DBody, pivot: Vector3) -> void:
	var joint := Box3DHingeJoint.new()
	joint.name = "%s_%s" % [a.name, b.name]
	joint.position = pivot
	joint.motor_enabled = true
	joint.max_motor_torque = 50.0
	joint.body_a = NodePath("../" + String(a.name))
	joint.body_b = NodePath("../" + String(b.name))
	_world.add_child(joint)


## AddRamp (sample_character.cpp:1361-1381): a 0.2 m slab whose top face runs
## from low to high.
func _add_ramp(high: Vector3, low: Vector3, half_width: float, color: Color) -> void:
	var axis := high - low
	var length := axis.length()
	axis /= length
	var rotation := Basis(Quaternion(Vector3.BACK, axis))
	var normal := rotation * Vector3.UP
	var half_thickness := 0.1
	var center := low.lerp(high, 0.5) - half_thickness * normal
	var ramp := _static_body("Ramp%d" % _world.get_child_count(), Vector3.ZERO)
	_add_box_shape(ramp, Vector3(half_width, half_thickness, 0.5 * length),
			Transform3D(rotation, center), _material(color))
	_world.add_child(ramp)


func _build_ledges() -> void:
	var mat := _material(Color.DARK_SLATE_GRAY)
	for i in range(2):
		var ledge := _static_body("Ledge%d" % i, Vector3(18.0 if i == 0 else 32.0, 2.0, 0.0))
		_add_box_shape(ledge, Vector3(2.0, 2.0, 2.0), Transform3D(), mat)
		_world.add_child(ledge)


## Two kinematic platforms tagged with the platform material, so the mover
## rides them.
func _build_platforms() -> void:
	var mat := _material(Color.GOLDENROD)
	for i in range(PLATFORM_COUNT):
		var platform := Box3DBody.new()
		platform.name = "Platform%d" % i
		platform.body_type = Box3DBody.KINEMATIC
		platform.position = _platform_position(i, 0.0)
		platform.box_size = Vector3(3.0, 0.2, 3.0)
		platform.collision_layer = DYNAMIC_BIT
		platform.user_material_id = PLATFORM_MATERIAL
		platform.add_child(_box_visual(platform.box_size, mat))
		_world.add_child(platform)
		_platforms.append(platform)


func _build_seesaw() -> void:
	var fulcrum := _static_body("Fulcrum", Vector3(-14.0, 0.4, 0.0))
	_add_box_shape(fulcrum, Vector3(0.25, 0.4, 0.75), Transform3D(), _material(Color.SLATE_GRAY))
	_world.add_child(fulcrum)

	var plank := Box3DBody.new()
	plank.name = "Seesaw"
	plank.position = Vector3(-14.0, 0.9, 0.0)
	plank.angular_damping = 0.0
	plank.box_size = Vector3(7.0, 0.2, 1.6)
	plank.density = 200.0
	plank.collision_layer = DYNAMIC_BIT
	plank.add_child(_box_visual(plank.box_size, _material(Color.BURLYWOOD)))
	_world.add_child(plank)

	var joint := Box3DHingeJoint.new()
	joint.name = "SeesawHinge"
	joint.position = Vector3(-14.0, 0.8, 0.0)
	joint.limit_enabled = true
	joint.lower_limit = -0.3
	joint.upper_limit = 0.3
	joint.body_a = NodePath("../Fulcrum")
	joint.body_b = NodePath("../Seesaw")
	_world.add_child(joint)


## Large pyramid past the seesaw, standing in the yz plane, drawn as one
## MultiMesh. Rebuilt when its dial moves.
func _build_pyramid() -> void:
	if _pyramid != null:
		_pyramid.free()
		_pyramid = null
	if _pyramid_base <= 0:
		return
	var h := 0.25
	# Built detached: the renderer collects its children in its own _ready.
	_pyramid = Box3DMultiMeshRenderer.new()
	_pyramid.name = "Pyramid"
	for i in range(_pyramid_base):
		var y := (2.0 * i + 1.0) * h
		for j in range(i, _pyramid_base):
			var z := (i + 1.0) * h + 2.0 * (j - i) * h - h * _pyramid_base
			var box := Box3DBody.new()
			box.position = Vector3(-50.0, y, z)
			box.box_size = Vector3(2.0 * h, 2.0 * h, 2.0 * h)
			box.density = 50.0
			box.angular_damping = 0.0
			box.collision_layer = DYNAMIC_BIT
			_pyramid.add_child(box)
	_world.add_child(_pyramid)


## A sprung door that fits its frame tightly; the hinge keeps the two from
## colliding (sample_character.cpp:1043-1109).
func _build_door() -> void:
	var door_position := Vector3(-10.0, 1.6, -8.0)
	var door_half_width := 0.75
	var door_half_height := 1.5

	var frame := _static_body("DoorFrame", door_position)
	var frame_mat := _material(Color.SLATE_GRAY)
	var frame_half_width := 0.3
	var post_bottom := -door_position.y
	var post_half_height := 0.5 * (door_half_height - post_bottom)
	var post_offset := door_half_width + frame_half_width
	for side in [-1.0, 1.0]:
		_add_box_shape(frame, Vector3(frame_half_width, post_half_height, 0.2),
				Transform3D(Basis(), Vector3(side * post_offset, post_bottom + post_half_height, 0.0)),
				frame_mat)
	_add_box_shape(frame, Vector3(post_offset + frame_half_width, frame_half_width, 0.2),
			Transform3D(Basis(), Vector3(0.0, door_half_height + frame_half_width, 0.0)), frame_mat)
	_world.add_child(frame)

	var door := Box3DBody.new()
	door.name = "Door"
	door.position = door_position
	door.gravity_scale = 2.0
	door.angular_damping = 0.0
	door.density = 100.0
	door.box_size = 2.0 * Vector3(door_half_width, door_half_height, 0.1)
	door.collision_layer = DYNAMIC_BIT
	door.add_child(_box_visual(door.box_size, _material(Color.PERU)))
	_world.add_child(door)

	# The hinge axis is the joint's local Z, turned upright, on the door's edge.
	var joint := Box3DHingeJoint.new()
	joint.name = "DoorHinge"
	joint.transform = Transform3D(Basis(Quaternion(Vector3.BACK, Vector3.UP)),
			door_position + Vector3(-door_half_width, 0.0, 0.0))
	joint.limit_enabled = true
	joint.lower_limit = deg_to_rad(-90.0)
	joint.upper_limit = deg_to_rad(90.0)
	joint.spring_enabled = true
	joint.spring_hertz = 1.0
	joint.spring_damping = 0.5
	joint.body_a = NodePath("../DoorFrame")
	joint.body_b = NodePath("../Door")
	_world.add_child(joint)


## Ball pit: 400 weightless spheres, each on a soft weld to the ground.
func _build_ball_pit() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.35
	mesh.height = 0.7
	mesh.radial_segments = 16
	mesh.rings = 8
	var mat := _material(Color.LIGHT_SEA_GREEN, 0.4)
	var grid_count := 20
	for i in range(grid_count):
		for j in range(grid_count):
			var position := Vector3(-9.5 + 1.0 * i, 1.3, 17.0 + 1.0 * j)
			var ball := Box3DBody.new()
			ball.name = "Pit%d_%d" % [i, j]
			ball.shape_type = Box3DBody.SPHERE
			ball.sphere_radius = 0.35
			ball.density = 100.0
			ball.friction = 0.2
			ball.gravity_scale = 0.0
			ball.angular_damping = 0.0
			ball.collision_layer = DYNAMIC_BIT
			ball.position = position
			var visual := MeshInstance3D.new()
			visual.mesh = mesh
			visual.material_override = mat
			ball.add_child(visual)
			_world.add_child(ball)

			var weld := Box3DFixedJoint.new()
			weld.name = "PitWeld%d_%d" % [i, j]
			weld.position = position
			weld.linear_hertz = 0.5
			weld.linear_damping = 0.2
			weld.collide_connected = true
			weld.body_a = NodePath("../Ground")
			weld.body_b = NodePath("../" + String(ball.name))
			_world.add_child(weld)


## Pressure plate: only the mover can press it. The slider motor works like a
## preloaded spring: it holds the plate's weight but gives under the mover.
func _build_pressure_plate() -> void:
	var plate := Box3DBody.new()
	plate.name = "Plate"
	plate.position = PLATE_CENTER
	plate.density = 20.0
	plate.angular_damping = 0.0
	plate.box_size = Vector3(3.0, 0.2, 3.0)
	plate.collision_layer = DYNAMIC_BIT
	plate.collision_mask = MOVER_BIT
	plate.collision_mask_high = 0
	plate.explosion_scale = 0.0
	plate.add_child(_box_visual(plate.box_size, _material(Color.FIREBRICK)))
	_world.add_child(plate)

	var gravity := _world.gravity.length()
	var plate_weight := gravity * plate.get_mass()
	var mover_weight := _mover.gravity_scale * gravity * _mover.get_mass()

	# The slider axis is the joint's local X, turned upright.
	_plate_joint = Box3DSliderJoint.new()
	_plate_joint.name = "PlateSlider"
	_plate_joint.transform = Transform3D(Basis(Vector3.BACK, 0.5 * PI), PLATE_CENTER)
	_plate_joint.limit_enabled = true
	_plate_joint.lower_limit = -PLATE_TRAVEL
	_plate_joint.upper_limit = 0.0
	_plate_joint.motor_enabled = true
	_plate_joint.motor_speed = 0.5
	_plate_joint.max_motor_force = plate_weight + 0.5 * mover_weight
	_plate_joint.body_a = NodePath("../Ground")
	_plate_joint.body_b = NodePath("../Plate")
	_world.add_child(_plate_joint)
	_plate_armed = true


## Skittles: 3 x 32 x 32 six sided bulging pucks hanging asleep 8 m above the
## plate. They are debris: they skip the mover and each other, and wake when
## the plate's blast reaches them.
func _build_skittles() -> void:
	var sides := 6
	var radius := 0.1
	var half_height := 0.05
	var bulge := 1.3
	var points := PackedVector3Array()
	for i in range(sides):
		var a := TAU * i / sides
		var rim := Vector3(radius * cos(a), 0.0, radius * sin(a))
		points.append(Vector3(rim.x, -half_height, rim.z))
		points.append(Vector3(bulge * rim.x, 0.0, bulge * rim.z))
		points.append(Vector3(rim.x, half_height, rim.z))
	var mesh := _skittle_mesh(points, sides)

	var colors := [Color.CRIMSON, Color.DARK_ORANGE, Color.GOLD, Color.LIME_GREEN, Color.REBECCA_PURPLE]
	var grid_count := 32
	var layer_count := 3
	var spacing := 0.5
	var offset := -0.5 * spacing * (grid_count - 1)

	_skittle_mm = MultiMesh.new()
	_skittle_mm.transform_format = MultiMesh.TRANSFORM_3D
	_skittle_mm.use_colors = true
	_skittle_mm.mesh = mesh
	_skittle_mm.instance_count = layer_count * grid_count * grid_count
	var holder := Node3D.new()
	holder.name = "Skittles"
	_world.add_child(holder)
	var index := 0
	for layer in range(layer_count):
		for i in range(grid_count):
			for j in range(grid_count):
				var body := Box3DBody.new()
				body.shape_type = Box3DBody.HULL
				body.collision_mesh = mesh
				body.density = 100.0
				body.angular_damping = 0.0
				body.explosion_scale = 0.05
				body.collision_layer = DEBRIS_BIT
				body.collision_mask = DEBRIS_BIT | PROJECTILE_BIT | DYNAMIC_BIT | STATIC_BIT
				body.collision_mask_high = 0
				body.start_asleep = true
				body.position = Vector3(PLATE_CENTER.x + offset + spacing * i,
						8.0 + spacing * layer, PLATE_CENTER.z + offset + spacing * j)
				holder.add_child(body)
				_skittles.append(body)
				_skittle_mm.set_instance_color(index, colors[(i + 3 * j) % 5])
				_skittle_mm.set_instance_transform(index, body.global_transform)
				index += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "SkittleMesh"
	mmi.multimesh = _skittle_mm
	RenderPose.per_frame(mmi)  # instances are written every frame from rendered poses
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.5
	mmi.material_override = mat
	add_child(mmi)


## The skittle's hull as a mesh: three rings (bottom rim, bulge, top rim) of
## `sides` points each, plus the two caps.
func _skittle_mesh(points: PackedVector3Array, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(sides):
		var n := (i + 1) % sides
		for ring in range(2):
			var a := points[3 * i + ring]
			var b := points[3 * n + ring]
			var c := points[3 * n + ring + 1]
			var d := points[3 * i + ring + 1]
			# Godot's front faces wind clockwise as seen from outside.
			st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
			st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
		var top := Vector3(0.0, points[2].y, 0.0)
		var bottom := Vector3(0.0, points[0].y, 0.0)
		st.add_vertex(top); st.add_vertex(points[3 * i + 2]); st.add_vertex(points[3 * n + 2])
		st.add_vertex(bottom); st.add_vertex(points[3 * n]); st.add_vertex(points[3 * i])
	st.generate_normals()
	return st.commit()


func _update_skittles() -> void:
	# They hang asleep until something wakes them; nothing to copy before.
	if plate_fired == 0 and not _any_skittle_awake():
		return
	for i in _skittles.size():
		_skittle_mm.set_instance_transform(i, RenderPose.of(_skittles[i]))


## Shell shots can wake the cloud before the plate does. A cheap probe: the
## bottom layer is what a ball from below reaches first.
func _any_skittle_awake() -> bool:
	for i in range(0, _skittles.size(), 37):
		if _skittles[i].is_awake():
			return true
	return false


func _build_big_ball() -> void:
	var ball := Box3DBody.new()
	ball.name = "BigBall"
	ball.shape_type = Box3DBody.SPHERE
	ball.sphere_radius = 1.0
	ball.density = 30.0
	ball.rolling_resistance = 0.05
	ball.angular_damping = 0.0
	ball.collision_layer = DYNAMIC_BIT
	ball.position = Vector3(6.0, 1.0, -6.0)
	var visual := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	visual.mesh = mesh
	visual.material_override = _material(Color.TOMATO, 0.4)
	ball.add_child(visual)
	_world.add_child(ball)


## Sweeper: a post with two 10 m arms, spun about +Y by a hinge motor.
func _build_sweeper() -> void:
	var sweeper := Box3DBody.new()
	sweeper.name = "Sweeper"
	sweeper.position = SWEEPER_CENTER
	sweeper.angular_damping = 0.0
	sweeper.collision_layer = DYNAMIC_BIT
	var mat := _material(Color.CRIMSON)
	_add_box_shape(sweeper, Vector3(0.3, 0.6, 0.3), Transform3D(Basis(), Vector3(0.0, 0.6, 0.0)), mat, 1000.0)
	_add_box_shape(sweeper, Vector3(5.0, 0.25, 0.1), Transform3D(Basis(), Vector3(0.0, 1.0, 0.0)), mat, 1000.0)
	_add_box_shape(sweeper, Vector3(0.1, 0.25, 5.0), Transform3D(Basis(), Vector3(0.0, 1.0, 0.0)), mat, 1000.0)
	_world.add_child(sweeper)

	var joint := Box3DHingeJoint.new()
	joint.name = "SweeperHinge"
	joint.transform = Transform3D(Basis(Vector3.RIGHT, -0.5 * PI), SWEEPER_CENTER)
	joint.motor_enabled = true
	joint.motor_speed = 1.0
	joint.max_motor_torque = 3000.0
	joint.body_a = NodePath("../Ground")
	joint.body_b = NodePath("../Sweeper")
	_world.add_child(joint)


## Jump puzzle: six pillars, each 0.6 m taller and 5 m further than the last.
func _build_pillars() -> void:
	var mat := _material(Color.MEDIUM_PURPLE)
	for i in range(PILLAR_COUNT):
		var top := _pillar_top(i)
		var pillar := Box3DBody.new()
		pillar.name = "Pillar%d" % i
		pillar.body_type = Box3DBody.STATIC
		pillar.shape_type = Box3DBody.CYLINDER
		pillar.capsule_radius = 0.75
		pillar.capsule_height = top.y
		pillar.cylinder_sides = 12
		pillar.position = Vector3(top.x, 0.5 * top.y, top.z)
		var visual := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.75
		mesh.bottom_radius = 0.75
		mesh.height = top.y
		mesh.radial_segments = 12
		visual.mesh = mesh
		visual.material_override = mat
		pillar.add_child(visual)
		_world.add_child(pillar)


## SpawnGems (sample_character.cpp:1405-1437): spinning gold sensors that only
## see the mover.
func _build_gems() -> void:
	_gem_tilt = Basis(Vector3(1.0, 0.0, -1.0).normalized(), 0.9553)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.4, 0.4, 0.4)
	var mat := _material(Color.GOLD, 0.25)
	mat.metallic = 0.6
	for i in GEM_POSITIONS.size():
		var position: Vector3 = GEM_POSITIONS[i]
		if i == GEM_POSITIONS.size() - 1:
			position = _pillar_top(PILLAR_COUNT - 1) + Vector3(0.0, 1.2, 0.0)
		var gem := Box3DBody.new()
		gem.name = "Gem%d" % i
		gem.body_type = Box3DBody.KINEMATIC
		gem.box_size = Vector3(0.4, 0.4, 0.4)
		gem.is_sensor = true
		gem.collision_layer = GEM_BIT
		gem.collision_mask = MOVER_BIT
		gem.collision_mask_high = 0
		gem.transform = Transform3D(_gem_tilt, position)
		var visual := MeshInstance3D.new()
		visual.mesh = mesh
		visual.material_override = mat
		gem.add_child(visual)
		_world.add_child(gem)
		gem.area_entered.connect(_on_gem_entered.bind(gem))
		_gems.append(gem)


func _on_gem_entered(visitor: Box3DBody, gem: Box3DBody) -> void:
	if visitor != _mover or not is_instance_valid(gem) or gem.is_queued_for_deletion():
		return
	gems_collected += 1
	_gems.erase(gem)
	gem.queue_free()


# --- HUD and probe overlay ------------------------------------------------------

func _build_hud() -> void:
	_hud = Label3D.new()
	_hud.name = "Status"
	_hud.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hud.font_size = 20
	_hud.outline_size = 8
	_hud.modulate = Color(0.85, 0.95, 1.0)
	_hud.no_depth_test = true
	RenderPose.per_frame(_hud)
	add_child(_hud)


func _update_hud() -> void:
	var normal_y := _mover.get_ground_normal().y
	_hud.global_position = RenderPose.origin(_mover) + Vector3(0.0, 1.3, 0.0)
	_hud.text = "on ground %d, walkable %d, normal y %.2f\npogo length %.2f / %.2f\ngems %d / %d   probes (V): %s" % [
			int(_mover.is_on_ground()), int(_mover.is_on_walkable_ground()), normal_y,
			_mover.get_pogo_length(), _mover.pogo_rest_length,
			gems_collected, GEM_POSITIONS.size(), "on" if _draw_probes else "off"]


func _build_overlay() -> void:
	_overlay = ImmediateMesh.new()
	var node := MeshInstance3D.new()
	node.name = "ProbeRays"
	node.mesh = _overlay
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	node.material_override = material
	add_child(node)


## DynamicMover::Draw (dynamic_mover.cpp:565-582): grey for a miss, green for
## the probe the pogo is attached to, yellow for the other hits.
func _draw_overlay() -> void:
	_overlay.clear_surfaces()
	if not _draw_probes:
		return
	var probes: Array = _mover.get_probes()
	if probes.is_empty():
		return
	_overlay.surface_begin(Mesh.PRIMITIVE_LINES)
	# The probes were cast from the mover's physics pose; draw them where the
	# mover is drawn this frame.
	var lag := RenderPose.lag(_mover)
	for probe: Dictionary in probes:
		var color := Color.GRAY
		if probe["hit"]:
			color = Color.GREEN if probe["selected"] else Color.YELLOW
		_overlay.surface_set_color(color)
		_overlay.surface_add_vertex(probe["origin"] + lag)
		_overlay.surface_add_vertex(probe["end"] + lag)
	_overlay.surface_end()


# --- Helpers ---------------------------------------------------------------------

func _static_body(body_name: String, position: Vector3) -> Box3DBody:
	var body := Box3DBody.new()
	body.name = body_name
	body.body_type = Box3DBody.STATIC
	body.position = position
	return body


## A box child shape (half extents) with its visual, in the body's frame.
func _add_box_shape(body: Box3DBody, half: Vector3, xform: Transform3D, mat: Material,
		density := 1000.0) -> void:
	var shape := Box3DCollisionShape.new()
	shape.shape_type = Box3DCollisionShape.BOX
	shape.box_size = 2.0 * half
	shape.density = density
	shape.transform = xform
	body.add_child(shape)
	var visual := _box_visual(2.0 * half, mat)
	visual.transform = xform
	body.add_child(visual)


func _box_visual(size: Vector3, mat: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.material_override = mat
	return visual


func _material(color: Color, roughness := 0.75) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material
