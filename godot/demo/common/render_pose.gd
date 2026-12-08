class_name RenderPose
extends RefCounted

## Where a physics-driven node is DRAWN this frame.
##
## The project renders with physics interpolation on: bodies move in 60 Hz
## physics ticks and Godot draws each one blended between its last two ticks,
## so it glides at any refresh rate. `global_position` / `global_transform`
## read in _process still return the last physics tick. Anything drawn every
## frame from those (a label over a character, a rope between two bodies, a
## wheel on a chassis, a debug ray) then hops at tick rate while the body it
## belongs to glides, and on a 120 Hz+ screen it reads as a ghost or a smear
## trailing the motion. Read poses for drawing through here instead, and mark
## the node you move per frame with per_frame().

## The node's rendered global transform for this frame.
static func of(node: Node3D) -> Transform3D:
	if node.is_physics_interpolated_and_enabled():
		return node.get_global_transform_interpolated()
	return node.global_transform


## The node's rendered global position for this frame.
static func origin(node: Node3D) -> Vector3:
	return of(node).origin


## How far the drawn node is from its last physics pose. Add it to points that
## were recorded at the physics pose (probe rays, contact points) so they stay
## attached to the node on screen.
static func lag(node: Node3D) -> Vector3:
	return of(node).origin - node.global_position


## For a node a script moves every frame from _process: Godot must not blend
## it again between physics ticks, or it trails behind where it was put.
static func per_frame(node: Node) -> void:
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
