// SPDX-FileCopyrightText: 2026 box3d-godot contributors
// SPDX-License-Identifier: MIT
//
// Port of upstream's samples/dynamic_mover.cpp (SPDX: 2026 Erin Catto, MIT).
// The control law is upstream's line for line; what differs is plumbing:
// the capsule is this node's own Box3DBody capsule, the mover joint's static
// base is the world's shared lock-ground body, input arrives as a world-space
// move_input vector instead of forward/right/throttle, and the update runs in
// this node's physics process, after its Box3DWorld parent has stepped.

#include "box3d_dynamic_character.h"
#include "box3d_conversions.h"
#include "box3d_world.h"

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <box3d/math_functions.h>

#include <cfloat>
#include <cmath>

using namespace godot;

namespace {

struct CastContext {
	b3Pos point = {};
	b3Vec3 normal = {};
	b3BodyId body_id = b3_nullBodyId;
	uint64_t user_material_id = 0;
	float fraction = 1.0f;
	bool hit = false;
	b3BodyId mover_id = b3_nullBodyId;
};

// Upstream's CastCallback: closest hit that is neither the mover itself (the
// probes start inside the capsule) nor a sensor (sensors cannot hold it up).
float cast_callback(b3ShapeId p_shape, b3Pos p_point, b3Vec3 p_normal, float p_fraction,
		uint64_t p_material, int, int, void *p_context) {
	CastContext *ctx = (CastContext *)p_context;
	b3BodyId body = b3Shape_GetBody(p_shape);
	if (B3_ID_EQUALS(body, ctx->mover_id) || b3Shape_IsSensor(p_shape)) {
		return -1.0f;
	}
	ctx->point = p_point;
	ctx->normal = p_normal;
	ctx->body_id = body;
	ctx->user_material_id = p_material;
	ctx->fraction = p_fraction;
	ctx->hit = true;
	return p_fraction;
}

} // namespace

Box3DDynamicCharacter::Box3DDynamicCharacter() {
	// DynamicMoverDef: a 0.3 m radius capsule with 1 m between its centres
	// (1.6 m tall), density 200, gravity scale 1.5, no sleeping, rotation
	// locked, and no surface friction or bounce: the two joints do all the
	// moving, friction would fight them.
	set_shape_type(CAPSULE);
	set_capsule_radius(0.3);
	set_capsule_height(1.6);
	set_density(200.0);
	set_friction(0.0);
	set_restitution(0.0);
	set_gravity_scale(1.5);
	set_can_sleep(false);
	set_lock_angular_x(true);
	set_lock_angular_y(true);
	set_lock_angular_z(true);
}

void Box3DDynamicCharacter::reset_state() {
	surface_body_id = b3_nullBodyId;
	mover_joint_id = b3_nullJointId;
	pogo_joint_id = b3_nullJointId;
	mover_base_id = b3_nullBodyId;
	cast_result = CastResult();
	probe_count = 0;
	selected_probe = 0;
	velocity = { 0.0f, 0.0f, 0.0f };
	time_sliding = 0.0f;
	on_ground = false;
	walkable = false;
	jumping = false;
	jump_ticks = 0;
	pogo_impulse = 0.0f;
	pogo_velocity = 0.0f;
	pogo_length = 0.0f;
}

void Box3DDynamicCharacter::_notification(int p_what) {
	switch (p_what) {
		case NOTIFICATION_READY: {
			if (!Engine::get_singleton()->is_editor_hint()) {
				set_physics_process(true);
			}
		} break;
		case NOTIFICATION_EXIT_TREE: {
			// Box3DBody destroys the body, and the joints die with it.
			reset_state();
		} break;
		case NOTIFICATION_PHYSICS_PROCESS: {
			update_mover((float)get_physics_process_delta_time());
		} break;
	}
}

b3Vec3 Box3DDynamicCharacter::capsule_bottom_center() const {
	// The node's capsule runs along local Y, centred on the body origin;
	// upstream's center1 is the lower sphere centre.
	float half_segment = (float)MAX(0.0, 0.5 * get_capsule_height() - get_capsule_radius());
	return { 0.0f, -half_segment, 0.0f };
}

void Box3DDynamicCharacter::create_mover_joint(b3BodyId p_base) {
	b3MoverJointDef def = b3DefaultMoverJointDef();
	def.linearVelocity = velocity;
	def.maxForce = (float)max_ground_force;
	def.base.bodyIdA = p_base;
	def.base.bodyIdB = get_body_id();
	def.base.collideConnected = true;
	mover_joint_id = b3CreateMoverJoint(b3Body_GetWorld(get_body_id()), &def);
	mover_base_id = p_base;
}

bool Box3DDynamicCharacter::jump() {
	if (!on_ground || !walkable || !body_live()) {
		return false;
	}
	b3BodyId mover = get_body_id();
	if (!b3Body_IsValid(mover)) {
		return false;
	}
	float surface_velocity = 0.0f;
	if (b3Body_IsValid(cast_result.body_id)) {
		surface_velocity = b3Body_GetWorldPointVelocity(cast_result.body_id, cast_result.point).y;
	}
	float mass = b3Body_GetMass(mover);
	float vy = b3Body_GetLinearVelocity(mover).y;
	// Remove the pogo constraint velocity but add the surface velocity.
	float dv = b3MaxFloat(0.0f, (float)jump_speed - vy) + surface_velocity;
	b3Body_ApplyLinearImpulseToCenter(mover, { 0.0f, mass * dv, 0.0f }, true);
	launch();
	return true;
}

void Box3DDynamicCharacter::launch() {
	on_ground = false;
	walkable = false;
	jumping = true;
	jump_ticks = 0;
	body_live(); // joins an in-flight async step before touching the joint
	// Upstream calls Jump() and then Update() before the world steps, so the
	// pogo has already lost its pull-down force when the impulse is solved.
	// Here the world steps before this node's next update, so release the
	// tension now or the spring cancels the jump.
	if (b3Joint_IsValid(pogo_joint_id)) {
		b3PogoJoint_SetMaxTensionForce(pogo_joint_id, 0.0f);
	}
}

// Movement follows the Quake ground and air model (upstream cites
// id-Software/Quake QW/client/pmove.c). on_ground controls friction, the
// mover's force budget and the pogo's step-down reach; walkable controls air
// steer; jumping stops the pogo pulling down.
void Box3DDynamicCharacter::update_mover(float p_time_step) {
	Box3DWorld *w = get_world();
	if (w == nullptr || get_body_type() != DYNAMIC) {
		return;
	}
	w->join_async_step();
	b3BodyId mover = get_body_id();
	if (!b3Body_IsValid(mover) || p_time_step <= 0.0f) {
		return;
	}
	b3WorldId world_id = b3Body_GetWorld(mover);
	const float rest_length = (float)pogo_rest_length;
	const float min_ground_normal_y = cosf((float)floor_max_angle);
	const b3Vec3 center1 = capsule_bottom_center();

	// Reach further while grounded so the spring can find the ground over a step.
	float ray_length = on_ground ? 2.0f * rest_length : rest_length;
	b3Vec3 translation = { 0.0f, -ray_length, 0.0f };

	b3Pos position = b3Body_GetPosition(mover);
	b3Pos origin = b3OffsetPos(position, center1);

	uint64_t layer = (uint64_t)(uint32_t)get_collision_layer() | ((uint64_t)(uint32_t)get_collision_layer_high() << 32);
	uint64_t mask = (uint64_t)(uint32_t)get_collision_mask() | ((uint64_t)(uint32_t)get_collision_mask_high() << 32);
	b3QueryFilter filter = b3DefaultQueryFilter();
	filter.categoryBits = layer;
	filter.maskBits = mask;

	CastContext ctx;
	ctx.mover_id = mover;
	b3World_CastRay(world_id, origin, translation, filter, cast_callback, &ctx);
	cast_result.point = ctx.point;
	cast_result.normal = ctx.normal;
	cast_result.body_id = ctx.body_id;
	cast_result.user_material_id = ctx.user_material_id;
	cast_result.fraction = ctx.fraction;
	cast_result.hit = ctx.hit;

	probes[0] = { origin, translation, cast_result.hit ? cast_result.fraction : 1.0f, cast_result.hit };
	probe_count = 1;
	selected_probe = 0;

	b3Vec3 pogo_offset = { 0.0f, 0.0f, 0.0f };

	bool center_walkable = cast_result.hit && cast_result.normal.y >= min_ground_normal_y;
	if (!center_walkable && skirt_probes) {
		// The skirt turns with the direction of travel so ties go to the leading probe.
		b3Vec3 v = b3Body_GetLinearVelocity(mover);
		b3Vec3 heading = { v.x, 0.0f, v.z };
		if (b3LengthSquared(heading) < FLT_EPSILON) {
			heading = b3Vec3_axisX;
		}
		heading = b3Normalize(heading);
		b3Vec3 side = { -heading.z, 0.0f, heading.x };
		const float radius = (float)get_capsule_radius();

		float best_displacement = FLT_MAX;
		for (int i = 0; i < SKIRT_COUNT; ++i) {
			b3CosSin cs = b3ComputeCosSin(2.0f * B3_PI * i / SKIRT_COUNT);
			b3Vec3 offset = b3MulSV(radius, b3Add(b3MulSV(cs.cosine, heading), b3MulSV(cs.sine, side)));
			b3Pos skirt_origin = b3OffsetPos(origin, offset);
			CastContext sk;
			sk.mover_id = mover;
			b3World_CastRay(world_id, skirt_origin, translation, filter, cast_callback, &sk);
			probes[probe_count] = { skirt_origin, translation, sk.hit ? sk.fraction : 1.0f, sk.hit };

			// Use the walkable result that causes the least movement. With none
			// the mover keeps the central hit and slides off the steep surface.
			if (sk.hit && sk.normal.y >= min_ground_normal_y) {
				float displacement = b3AbsFloat(sk.fraction * ray_length - rest_length);
				if (displacement < best_displacement) {
					best_displacement = displacement;
					cast_result.point = sk.point;
					cast_result.normal = sk.normal;
					cast_result.body_id = sk.body_id;
					cast_result.user_material_id = sk.user_material_id;
					cast_result.fraction = sk.fraction;
					cast_result.hit = true;
					selected_probe = probe_count;
					pogo_offset = offset;
				}
			}
			probe_count += 1;
		}
	}

	// Should jumping end? The tick count gives the jump time to leave the
	// ground; after that it ends once the character approaches the ground.
	if (jumping) {
		jump_ticks += 1;
		if (jump_ticks > 2 && cast_result.hit && b3Dot(velocity, cast_result.normal) <= 0.0f) {
			jumping = false;
		}
	}

	if (cast_result.hit) {
		walkable = cast_result.normal.y >= min_ground_normal_y;
		on_ground = !jumping;
		if (on_ground) {
			if (walkable) {
				time_sliding = b3MaxFloat(time_sliding - p_time_step, 0.0f);
			} else {
				time_sliding = b3MinFloat(time_sliding + p_time_step, (float)slide_duration);
			}
		}
	} else {
		on_ground = false;
		walkable = false;
		time_sliding = b3MaxFloat(time_sliding - p_time_step, 0.0f);
	}

	// Attach the mover joint to a moving platform (acts like friction).
	b3BodyId base = w->get_lock_ground();
	if (cast_result.hit && platform_material_id != 0 &&
			cast_result.user_material_id == (uint64_t)platform_material_id &&
			b3Body_GetType(cast_result.body_id) == b3_kinematicBody) {
		base = cast_result.body_id;
	}

	// The mover joint can be destroyed with a platform it was attached to.
	bool mover_valid = b3Joint_IsValid(mover_joint_id);
	if (!mover_valid || !B3_ID_EQUALS(b3Joint_GetBodyA(mover_joint_id), base)) {
		if (mover_valid) {
			b3DestroyJoint(mover_joint_id, false);
		}
		create_mover_joint(base);
	}

	velocity = b3Sub(b3Body_GetLinearVelocity(mover), b3Body_GetLinearVelocity(base));

	// Friction acts in the horizontal plane; the pogo owns vertical motion.
	if (on_ground) {
		float speed = sqrtf(velocity.x * velocity.x + velocity.z * velocity.z);
		if (speed < (float)min_speed) {
			velocity.x = 0.0f;
			velocity.z = 0.0f;
		} else {
			// Linear damping above stop_speed, fixed reduction below it.
			float control = speed < (float)stop_speed ? (float)stop_speed : speed;
			float drop = control * (float)ground_friction * p_time_step;
			float new_speed = b3MaxFloat(0.0f, speed - drop);
			float ratio = new_speed / speed;
			velocity.x *= ratio;
			velocity.z *= ratio;
		}
	}

	float max_force;
	if (on_ground) {
		if (slide_duration > 0.0) {
			float scale = b3ClampFloat(1.0f - time_sliding / (float)slide_duration, 0.0f, 1.0f);
			max_force = scale * (float)max_ground_force;
		} else {
			max_force = walkable ? (float)max_ground_force : 0.0f;
		}
	} else {
		max_force = (float)max_air_force;
	}
	b3MoverJoint_SetMaxVelocityForce(mover_joint_id, max_force);

	// move_input stands in for upstream's forward/right/throttle: its
	// horizontal direction is the heading, its length (clamped to 1) the
	// throttle.
	float max_speed_now = (float)(speed_scale * max_speed);
	Vector3 input = move_input;
	input.y = 0.0;
	if (input.length_squared() > 1.0) {
		input = input.normalized();
	}
	b3Vec3 desired_velocity = b3MulSV(max_speed_now, to_b3(input));
	float desired_speed;
	b3Vec3 desired_direction = b3GetLengthAndNormalize(&desired_speed, desired_velocity);
	if (desired_speed > max_speed_now) {
		desired_speed = max_speed_now;
	}

	float current_speed = b3Dot(velocity, desired_direction);
	float add_speed = desired_speed - current_speed;
	if (add_speed > 0.0f) {
		float steer = walkable ? 1.0f : (float)air_steer;
		float accel_speed = steer * (float)acceleration * max_speed_now * p_time_step;
		if (accel_speed > add_speed) {
			accel_speed = add_speed;
		}
		velocity.x += accel_speed * desired_direction.x;
		velocity.z += accel_speed * desired_direction.z;
	}

	if (cast_result.hit && b3IsNormalized(cast_result.normal)) {
		pogo_length = cast_result.fraction * ray_length;
		float mover_mass = b3Body_GetMass(mover);
		float gravity = b3Length(b3World_GetGravity(world_id));
		float mover_weight = (float)get_gravity_scale() * gravity * mover_mass;
		float tension = jumping ? 0.0f : (float)pogo_tension_scale * mover_weight;
		b3Vec3 frame_b = b3Add(center1, pogo_offset);

		bool pogo_valid = b3Joint_IsValid(pogo_joint_id);
		if (!B3_ID_EQUALS(cast_result.body_id, surface_body_id) || !pogo_valid) {
			if (pogo_valid) {
				// Warm start the replacement from the joint being destroyed.
				pogo_impulse = b3PogoJoint_GetImpulse(pogo_joint_id);
				pogo_velocity = b3PogoJoint_GetCurrentSpeed(pogo_joint_id);
				b3DestroyJoint(pogo_joint_id, false);
				pogo_joint_id = b3_nullJointId;
			}
			surface_body_id = cast_result.body_id;

			b3PogoJointDef def = b3DefaultPogoJointDef();
			def.base.localFrameA.p = b3Body_GetLocalPoint(surface_body_id, cast_result.point);
			def.base.localFrameB.p = frame_b;
			def.normal = cast_result.normal;
			def.base.bodyIdA = surface_body_id;
			def.base.bodyIdB = mover;
			def.base.collideConnected = true;
			def.restLength = rest_length;
			def.hertz = (float)pogo_hertz;
			def.dampingRatio = (float)pogo_damping_ratio;
			def.maxCompressionForce = (float)pogo_compression_scale * mover_weight;
			def.maxTensionForce = tension;
			def.impulse = pogo_impulse;
			def.velocity = pogo_velocity;
			pogo_joint_id = b3CreatePogoJoint(world_id, &def);
		} else {
			// Keep the joint and move its frames (cheaper than recreating it).
			b3Transform frame_a_xf;
			frame_a_xf.p = b3Body_GetLocalPoint(surface_body_id, cast_result.point);
			frame_a_xf.q = b3Quat_identity;
			b3Joint_SetLocalFrameA(pogo_joint_id, frame_a_xf);
			b3Transform frame_b_xf;
			frame_b_xf.p = frame_b;
			frame_b_xf.q = b3Quat_identity;
			b3Joint_SetLocalFrameB(pogo_joint_id, frame_b_xf);
			b3PogoJoint_SetNormal(pogo_joint_id, cast_result.normal);
			b3PogoJoint_SetMaxTensionForce(pogo_joint_id, tension);
			b3PogoJoint_SetMaxCompressionForce(pogo_joint_id, (float)pogo_compression_scale * mover_weight);
			b3PogoJoint_SetSpringHertz(pogo_joint_id, (float)pogo_hertz);
			b3PogoJoint_SetSpringDampingRatio(pogo_joint_id, (float)pogo_damping_ratio);
		}
	} else {
		if (b3Joint_IsValid(pogo_joint_id)) {
			b3DestroyJoint(pogo_joint_id, false);
		}
		pogo_joint_id = b3_nullJointId;
		surface_body_id = b3_nullBodyId;
		pogo_impulse = 0.0f;
		pogo_velocity = 0.0f;
		pogo_length = 0.0f;
	}

	b3MoverJoint_SetLinearVelocity(mover_joint_id, velocity);
}

PackedStringArray Box3DDynamicCharacter::_get_configuration_warnings() const {
	PackedStringArray w = Box3DBody::_get_configuration_warnings();
	if (get_body_type() != DYNAMIC) {
		w.push_back("A dynamic character must be a DYNAMIC body; it does nothing as a static or kinematic one.");
	}
	if (get_shape_type() != CAPSULE) {
		w.push_back("The dynamic character casts its ground probes from a capsule; set Shape Type to Capsule.");
	}
	return w;
}

bool Box3DDynamicCharacter::is_on_ground() const { return on_ground; }
bool Box3DDynamicCharacter::is_on_walkable_ground() const { return on_ground && walkable; }
bool Box3DDynamicCharacter::is_jumping() const { return jumping; }
Vector3 Box3DDynamicCharacter::get_ground_normal() const {
	return cast_result.hit ? to_gd(cast_result.normal) : Vector3();
}
Vector3 Box3DDynamicCharacter::get_ground_point() const {
	return cast_result.hit ? to_gd_pos(cast_result.point) : Vector3();
}
Object *Box3DDynamicCharacter::get_ground_body() const {
	if (!cast_result.hit || !b3Body_IsValid(cast_result.body_id)) {
		return nullptr;
	}
	return (Object *)b3Body_GetUserData(cast_result.body_id);
}
double Box3DDynamicCharacter::get_pogo_length() const { return pogo_length; }

Array Box3DDynamicCharacter::get_probes() const {
	Array out;
	for (int i = 0; i < probe_count; ++i) {
		const Probe &p = probes[i];
		Dictionary d;
		d["origin"] = to_gd_pos(p.origin);
		d["end"] = to_gd_pos(b3OffsetPos(p.origin, b3MulSV(p.fraction, p.translation)));
		d["hit"] = p.hit;
		d["selected"] = p.hit && i == selected_probe;
		out.push_back(d);
	}
	return out;
}

#define B3_DC_PROP(m_type, m_name)                                                      \
	void Box3DDynamicCharacter::set_##m_name(m_type p_v) { m_name = p_v; }             \
	m_type Box3DDynamicCharacter::get_##m_name() const { return m_name; }

void Box3DDynamicCharacter::set_move_input(const Vector3 &p_v) { move_input = p_v; }
Vector3 Box3DDynamicCharacter::get_move_input() const { return move_input; }
B3_DC_PROP(double, speed_scale)
B3_DC_PROP(double, jump_speed)
B3_DC_PROP(double, max_speed)
B3_DC_PROP(double, min_speed)
B3_DC_PROP(double, stop_speed)
B3_DC_PROP(double, acceleration)
B3_DC_PROP(double, air_steer)
B3_DC_PROP(double, ground_friction)
B3_DC_PROP(double, max_ground_force)
B3_DC_PROP(double, max_air_force)
B3_DC_PROP(double, pogo_rest_length)
B3_DC_PROP(double, pogo_hertz)
B3_DC_PROP(double, pogo_damping_ratio)
B3_DC_PROP(double, pogo_compression_scale)
B3_DC_PROP(double, pogo_tension_scale)
B3_DC_PROP(double, floor_max_angle)
B3_DC_PROP(double, slide_duration)
B3_DC_PROP(bool, skirt_probes)
B3_DC_PROP(int64_t, platform_material_id)
#undef B3_DC_PROP

void Box3DDynamicCharacter::_bind_methods() {
	ClassDB::bind_method(D_METHOD("jump"), &Box3DDynamicCharacter::jump);
	ClassDB::bind_method(D_METHOD("launch"), &Box3DDynamicCharacter::launch);
	ClassDB::bind_method(D_METHOD("is_on_ground"), &Box3DDynamicCharacter::is_on_ground);
	ClassDB::bind_method(D_METHOD("is_on_walkable_ground"), &Box3DDynamicCharacter::is_on_walkable_ground);
	ClassDB::bind_method(D_METHOD("is_jumping"), &Box3DDynamicCharacter::is_jumping);
	ClassDB::bind_method(D_METHOD("get_ground_normal"), &Box3DDynamicCharacter::get_ground_normal);
	ClassDB::bind_method(D_METHOD("get_ground_point"), &Box3DDynamicCharacter::get_ground_point);
	ClassDB::bind_method(D_METHOD("get_ground_body"), &Box3DDynamicCharacter::get_ground_body);
	ClassDB::bind_method(D_METHOD("get_pogo_length"), &Box3DDynamicCharacter::get_pogo_length);
	ClassDB::bind_method(D_METHOD("get_probes"), &Box3DDynamicCharacter::get_probes);

#define B3_DC_BIND(m_name, m_arg)                                                                         \
	ClassDB::bind_method(D_METHOD("set_" #m_name, m_arg), &Box3DDynamicCharacter::set_##m_name);         \
	ClassDB::bind_method(D_METHOD("get_" #m_name), &Box3DDynamicCharacter::get_##m_name);
	B3_DC_BIND(move_input, "input")
	B3_DC_BIND(speed_scale, "scale")
	B3_DC_BIND(jump_speed, "speed")
	B3_DC_BIND(max_speed, "speed")
	B3_DC_BIND(min_speed, "speed")
	B3_DC_BIND(stop_speed, "speed")
	B3_DC_BIND(acceleration, "acceleration")
	B3_DC_BIND(air_steer, "fraction")
	B3_DC_BIND(ground_friction, "friction")
	B3_DC_BIND(max_ground_force, "force")
	B3_DC_BIND(max_air_force, "force")
	B3_DC_BIND(pogo_rest_length, "length")
	B3_DC_BIND(pogo_hertz, "hertz")
	B3_DC_BIND(pogo_damping_ratio, "ratio")
	B3_DC_BIND(pogo_compression_scale, "scale")
	B3_DC_BIND(pogo_tension_scale, "scale")
	B3_DC_BIND(floor_max_angle, "radians")
	B3_DC_BIND(slide_duration, "seconds")
	B3_DC_BIND(skirt_probes, "enabled")
	B3_DC_BIND(platform_material_id, "id")
#undef B3_DC_BIND

	ADD_GROUP("Input", "");
	ADD_PROPERTY(PropertyInfo(Variant::VECTOR3, "move_input"), "set_move_input", "get_move_input");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "speed_scale", PROPERTY_HINT_RANGE, "0,4,0.01,or_greater"), "set_speed_scale", "get_speed_scale");
	ADD_GROUP("Movement", "");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "max_speed", PROPERTY_HINT_RANGE, "0,50,0.1,or_greater,suffix:m/s"), "set_max_speed", "get_max_speed");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "jump_speed", PROPERTY_HINT_RANGE, "0,50,0.1,or_greater,suffix:m/s"), "set_jump_speed", "get_jump_speed");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "acceleration", PROPERTY_HINT_RANGE, "0,100,0.1,or_greater"), "set_acceleration", "get_acceleration");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "air_steer", PROPERTY_HINT_RANGE, "0,1,0.01"), "set_air_steer", "get_air_steer");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "ground_friction", PROPERTY_HINT_RANGE, "0,30,0.1,or_greater,suffix:1/s"), "set_ground_friction", "get_ground_friction");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "stop_speed", PROPERTY_HINT_RANGE, "0,20,0.01,or_greater,suffix:m/s"), "set_stop_speed", "get_stop_speed");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "min_speed", PROPERTY_HINT_RANGE, "0,5,0.01,or_greater,suffix:m/s"), "set_min_speed", "get_min_speed");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "floor_max_angle", PROPERTY_HINT_RANGE, "0,90,0.1,radians_as_degrees"), "set_floor_max_angle", "get_floor_max_angle");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "slide_duration", PROPERTY_HINT_RANGE, "0,2,0.01,or_greater,suffix:s"), "set_slide_duration", "get_slide_duration");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "max_ground_force", PROPERTY_HINT_RANGE, "0,100000,1,or_greater,suffix:N"), "set_max_ground_force", "get_max_ground_force");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "max_air_force", PROPERTY_HINT_RANGE, "0,100000,1,or_greater,suffix:N"), "set_max_air_force", "get_max_air_force");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "platform_material_id"), "set_platform_material_id", "get_platform_material_id");
	ADD_GROUP("Pogo", "pogo_");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "pogo_rest_length", PROPERTY_HINT_RANGE, "0,5,0.01,or_greater,suffix:m"), "set_pogo_rest_length", "get_pogo_rest_length");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "pogo_hertz", PROPERTY_HINT_RANGE, "0,30,0.1,or_greater,suffix:Hz"), "set_pogo_hertz", "get_pogo_hertz");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "pogo_damping_ratio", PROPERTY_HINT_RANGE, "0,5,0.01,or_greater"), "set_pogo_damping_ratio", "get_pogo_damping_ratio");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "pogo_compression_scale", PROPERTY_HINT_RANGE, "0,1000,0.1,or_greater"), "set_pogo_compression_scale", "get_pogo_compression_scale");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "pogo_tension_scale", PROPERTY_HINT_RANGE, "0,1000,0.1,or_greater"), "set_pogo_tension_scale", "get_pogo_tension_scale");
	ADD_GROUP("", "");
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "skirt_probes"), "set_skirt_probes", "get_skirt_probes");
}
