// SPDX-FileCopyrightText: 2026 box3d-godot contributors
// SPDX-License-Identifier: MIT

#pragma once

#include "box3d_body.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <box3d/box3d.h>

namespace godot {

// A port of upstream's Dynamic Mover (samples/dynamic_mover.cpp, #202): a
// character that is a real dynamic capsule body, so it collides, is pushed
// and pushes like everything else. Rotation is locked. Each physics tick a
// downward ray finds the ground; a b3MoverJoint drives the capsule toward the
// desired horizontal velocity (Quake-style ground friction and acceleration)
// and a b3PogoJoint spring holds the capsule above the ground, so it rides
// over steps and bumps without the capsule touching them. When the centre ray
// misses or finds a slope too steep to stand on, an octagon "skirt" of rays
// around the capsule finds a ledge or rail to stand on.
//
// Unlike Box3DCharacterBody (the geometric mover, which is not simulated),
// this node is driven by setting move_input each frame and calling jump().
// Upstream says the mover is meant to be vendored and tuned per game; every
// tuning value of DynamicMoverDef is a property here.
class Box3DDynamicCharacter : public Box3DBody {
	GDCLASS(Box3DDynamicCharacter, Box3DBody)

public:
	static constexpr int SKIRT_COUNT = 8;

private:
	// DynamicMoverDef defaults (samples/dynamic_mover.h).
	double jump_speed = 7.0;
	double max_speed = 6.0;
	double min_speed = 0.1;
	double stop_speed = 3.0;
	double acceleration = 20.0;
	double air_steer = 0.25;
	double ground_friction = 8.0; // 1/time
	double max_ground_force = 6000.0;
	double max_air_force = 1500.0;
	double pogo_rest_length = 0.9;
	double pogo_hertz = 3.0;
	double pogo_damping_ratio = 0.8;
	double pogo_compression_scale = 100.0;
	double pogo_tension_scale = 100.0;
	double floor_max_angle = 0.7953988301841436; // acos(0.7), upstream's m_minGroundNormalY
	double slide_duration = 0.2;
	bool skirt_probes = true;
	int64_t platform_material_id = 0;

	// Input, consumed every tick.
	Vector3 move_input; // world space, horizontal; length is the throttle (clamped to 1)
	double speed_scale = 1.0;

	// Runtime state (DynamicMover members).
	b3BodyId surface_body_id = b3_nullBodyId;
	b3JointId mover_joint_id = b3_nullJointId;
	b3JointId pogo_joint_id = b3_nullJointId;
	b3BodyId mover_base_id = b3_nullBodyId;

	struct CastResult {
		b3Pos point = {};
		b3Vec3 normal = {};
		b3BodyId body_id = b3_nullBodyId;
		uint64_t user_material_id = 0;
		float fraction = 1.0f;
		bool hit = false;
	};
	struct Probe {
		b3Pos origin = {};
		b3Vec3 translation = {};
		float fraction = 1.0f;
		bool hit = false;
	};
	CastResult cast_result;
	Probe probes[SKIRT_COUNT + 1];
	int probe_count = 0;
	int selected_probe = 0;

	b3Vec3 velocity = { 0.0f, 0.0f, 0.0f };
	float time_sliding = 0.0f;
	bool on_ground = false;
	bool walkable = false;
	bool jumping = false;
	int jump_ticks = 0;
	float pogo_impulse = 0.0f;
	float pogo_velocity = 0.0f;
	float pogo_length = 0.0f;

	void update_mover(float p_time_step);
	void create_mover_joint(b3BodyId p_base);
	void reset_state();
	b3Vec3 capsule_bottom_center() const;

protected:
	static void _bind_methods();
	void _notification(int p_what);

public:
	Box3DDynamicCharacter();

	PackedStringArray _get_configuration_warnings() const override;

	// Jump if standing on walkable ground; false when airborne.
	bool jump();
	// Release the ground so an external impulse can carry the character into
	// the air (otherwise the pogo pulls it straight back down).
	void launch();

	bool is_on_ground() const;
	bool is_on_walkable_ground() const;
	bool is_jumping() const;
	Vector3 get_ground_normal() const;
	Vector3 get_ground_point() const;
	Object *get_ground_body() const;
	double get_pogo_length() const;
	// The probes cast on the last tick, for drawing: Array of Dictionaries
	// {origin, end, hit, selected}.
	Array get_probes() const;

	void set_move_input(const Vector3 &p_v);
	Vector3 get_move_input() const;
	void set_speed_scale(double p_v);
	double get_speed_scale() const;

	void set_jump_speed(double p_v);
	double get_jump_speed() const;
	void set_max_speed(double p_v);
	double get_max_speed() const;
	void set_min_speed(double p_v);
	double get_min_speed() const;
	void set_stop_speed(double p_v);
	double get_stop_speed() const;
	void set_acceleration(double p_v);
	double get_acceleration() const;
	void set_air_steer(double p_v);
	double get_air_steer() const;
	void set_ground_friction(double p_v);
	double get_ground_friction() const;
	void set_max_ground_force(double p_v);
	double get_max_ground_force() const;
	void set_max_air_force(double p_v);
	double get_max_air_force() const;
	void set_pogo_rest_length(double p_v);
	double get_pogo_rest_length() const;
	void set_pogo_hertz(double p_v);
	double get_pogo_hertz() const;
	void set_pogo_damping_ratio(double p_v);
	double get_pogo_damping_ratio() const;
	void set_pogo_compression_scale(double p_v);
	double get_pogo_compression_scale() const;
	void set_pogo_tension_scale(double p_v);
	double get_pogo_tension_scale() const;
	void set_floor_max_angle(double p_v);
	double get_floor_max_angle() const;
	void set_slide_duration(double p_v);
	double get_slide_duration() const;
	void set_skirt_probes(bool p_v);
	bool get_skirt_probes() const;
	void set_platform_material_id(int64_t p_v);
	int64_t get_platform_material_id() const;
};

} // namespace godot
