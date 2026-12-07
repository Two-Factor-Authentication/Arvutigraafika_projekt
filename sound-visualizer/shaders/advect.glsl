#[compute]
#version 450

layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

struct Particle {
	vec4 pos_age;   // xyz = position q in unit ball (|q| < 1), w = equivalent global age
	vec4 meta;      // x = max_steps, y = rng_state, z = raw_steps, w = unused
};

layout(set = 0, binding = 0, std430) restrict buffer ParticleBuffer {
	Particle particles[];
};

layout(set = 0, binding = 1, std430) restrict buffer GlobalAccumBuffer {
	uint accum[];
};

layout(set = 0, binding = 2, std430) restrict buffer DetailAccumBuffer {
	uint detail_accum[];
};

layout(push_constant, std430) uniform Params {
	vec4 step_time_blend_scale; // x = global_step_len, y = time, z = blend [0..1], w = scale_mult
	vec4 detail_center_radius;  // xyz = detail box center in ball space, w = detail radius
	uvec4 counts_a;             // x = grid_size, y = detail_size, z = particle_count, w = global_particle_count
	uvec4 counts_b;             // x = substeps, y = frame_seed, z = field_a, w = field_b
} params;

uint pcg(inout uint state) {
	state = state * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return (word >> 22u) ^ word;
}

float rand01(inout uint state) {
	return float(pcg(state)) / 4294967295.0;
}

vec3 safe_normalize(vec3 v) {
	float m = max(abs(v.x), max(abs(v.y), abs(v.z)));
	if (m < 1e-6) {
		return vec3(0.0);
	}
	vec3 u = v / m;
	return u / length(u);
}

// Algebraic sphere mapping: q = x / (S + |x|)
vec3 dir_field_preset(uint field_id, vec3 q) {
	vec3 center = vec3(0.0);
	float base_scale = 10.0;

	if (field_id == 0u) {          // Lorenz
		center = vec3(0.0, 0.0, 25.0);
		base_scale = 22.0;
	} else if (field_id == 1u) {   // Aizawa
		center = vec3(0.0, 0.0, 0.35);
		base_scale = 1.35;
	} else if (field_id == 2u) {   // Thomas
		center = vec3(0.0);
		base_scale = 3.2;
	} else if (field_id == 3u) {   // Dadras
		center = vec3(0.0);
		base_scale = 7.5;
	} else {                       // Halvorsen
		center = vec3(-2.5, -2.5, -2.5);
		base_scale = 7.5;
	}

	float qlen = length(q);
	float r = min(qlen, 0.996);
	vec3 q_safe = (qlen > 0.996) ? (q * (0.996 / qlen)) : q;
	float S = base_scale * params.step_time_blend_scale.w;
	vec3 p = center + (S / (1.0 - r)) * q_safe;

	vec3 v = vec3(0.0);
	if (field_id == 0u) {
		v = vec3(
			10.0 * (p.y - p.x),
				 p.x * (28.0 - p.z) - p.y,
				 p.x * p.y - 2.6666667 * p.z
		);
	} else if (field_id == 1u) {
		float r2_xy = p.x * p.x + p.y * p.y;
		v = vec3(
			(p.z - 0.7) * p.x - 3.5 * p.y,
				 3.5 * p.x + (p.z - 0.7) * p.y,
				 0.6 + 0.95 * p.z - (p.z * p.z * p.z) / 3.0
				 - r2_xy * (1.0 + 0.25 * p.z) + 0.1 * p.z * p.x * p.x * p.x
		);
	} else if (field_id == 2u) {
		v = sin(p.yzx) - 0.19 * p;
	} else if (field_id == 3u) {
		v = vec3(
			p.y - 3.0 * p.x + 2.7 * p.y * p.z,
		   1.7 * p.y - p.x * p.z + p.z,
		   2.0 * p.x * p.y - 9.0 * p.z
		);
	} else {
		v = vec3(
			-1.4 * p.x - 4.0 * p.y - 4.0 * p.z - p.y * p.y,
			-1.4 * p.y - 4.0 * p.z - 4.0 * p.x - p.z * p.z,
			-1.4 * p.z - 4.0 * p.x - 4.0 * p.y - p.x * p.x
		);
	}

	vec3 vn = safe_normalize(v);
	vec3 w = (r > 1e-6) ? (vn - (dot(q_safe, vn) / r) * q_safe) : vn;
	return safe_normalize(w);
}

vec3 dir_field_ball(vec3 q) {
	float t = params.step_time_blend_scale.z;
	if (t <= 0.0001 || params.counts_b.z == params.counts_b.w) {
		return dir_field_preset(params.counts_b.z, q);
	}
	if (t >= 0.9999) {
		return dir_field_preset(params.counts_b.w, q);
	}

	vec3 wa = dir_field_preset(params.counts_b.z, q);
	vec3 wb = dir_field_preset(params.counts_b.w, q);
	return safe_normalize(mix(wa, wb, t));
}

vec3 rk4_step(vec3 q, float h, out vec3 out_k1, out vec3 out_k4) {
	vec3 k1 = dir_field_ball(q);
	vec3 k2 = dir_field_ball(q + 0.5 * h * k1);
	vec3 k3 = dir_field_ball(q + 0.5 * h * k2);
	vec3 k4 = dir_field_ball(q + h * k3);
	out_k1 = k1;
	out_k4 = k4;
	return q + (h / 6.0) * (k1 + 2.0 * k2 + 2.0 * k3 + k4);
}

void splat_detail(vec3 q, uint w_amb, uint w_att) {
	vec3 det_c = params.detail_center_radius.xyz;
	float det_r = params.detail_center_radius.w;
	vec3 duvw = ((q - det_c) / det_r) * 0.5 + 0.5;
	if (any(lessThan(duvw, vec3(0.0))) || any(greaterThanEqual(duvw, vec3(1.0)))) {
		return;
	}

	uint ND = params.counts_a.y;
	uvec3 cell = min(uvec3(duvw * float(ND)), uvec3(ND - 1u));
	uint base = (cell.x + cell.y * ND + cell.z * ND * ND) * 2u;
	if (w_amb > 0u) atomicAdd(detail_accum[base], w_amb);
	if (w_att > 0u) atomicAdd(detail_accum[base + 1u], w_att);
}

void respawn_global(inout Particle pt, inout uint rng) {
	float cos_theta = rand01(rng) * 2.0 - 1.0;
	float phi = rand01(rng) * 6.2831853;
	float sin_theta = sqrt(max(0.0, 1.0 - cos_theta * cos_theta));
	vec3 dir = vec3(sin_theta * cos(phi), sin_theta * sin(phi), cos_theta);
	float r = pow(rand01(rng), 0.3333333) * 0.985;

	pt.pos_age.xyz = dir * r;
	pt.pos_age.w = 0.0;
	pt.meta.z = 0.0;

	if (rand01(rng) < 0.70) {
		pt.meta.x = mix(35.0, 95.0, rand01(rng));
	} else {
		pt.meta.x = mix(450.0, 1400.0, rand01(rng));
	}
}

void respawn_detail(inout Particle pt, inout uint rng) {
	vec3 det_c = params.detail_center_radius.xyz;
	float det_r = params.detail_center_radius.w;
	vec3 u = vec3(rand01(rng), rand01(rng), rand01(rng)) * 2.0 - 1.0;
	vec3 p = det_c + u * (det_r * 1.25);

	// Keep spawn point inside the unit ball without clumping on the rim
	float plen = length(p);
	if (plen >= 0.985) {
		p = (p / plen) * mix(max(0.0, 0.985 - det_r), 0.980, rand01(rng));
	}

	pt.pos_age.xyz = p;
	pt.pos_age.w = 0.0;
	pt.meta.z = 0.0;

	if (rand01(rng) < 0.70) {
		pt.meta.x = mix(50.0, 130.0, rand01(rng));
	} else {
		pt.meta.x = mix(280.0, 700.0, rand01(rng));
	}
}

void main() {
	uint id = gl_GlobalInvocationID.x;
	if (id >= params.counts_a.z) {
		return;
	}

	bool is_detail = (id >= params.counts_a.w);
	uint NG = params.counts_a.x;
	uint ND = params.counts_a.y;
	vec3 det_c = params.detail_center_radius.xyz;
	float det_r = params.detail_center_radius.w;

	float h_global = params.step_time_blend_scale.x;
	float h_ratio = det_r * (float(NG) / float(ND));
	float h = is_detail ? (h_global * h_ratio) : h_global;

	Particle pt = particles[id];
	uint rng = floatBitsToUint(pt.meta.y);

	if (pt.meta.x <= 0.0) {
		rng = id * 1664525u + params.counts_b.y * 1013904223u + 1u;
		if (is_detail) {
			respawn_detail(pt, rng);
		} else {
			respawn_global(pt, rng);
		}
	}

	for (uint s = 0u; s < params.counts_b.x; s++) {
		vec3 q = pt.pos_age.xyz;
		vec3 k1, k4;
		vec3 next_q = rk4_step(q, h, k1, k4);

		// Track equivalent global travel distance so detail particles don't trigger white core early
		float eq_age = pt.pos_age.w + (is_detail ? h_ratio : 1.0);
		float raw_steps = pt.meta.z + 1.0;

		bool escaped = dot(next_q, next_q) >= 0.992;
		bool stalled = length(next_q - q) < 1e-6;
		bool left_detail = false;

		if (is_detail) {
			vec3 off = abs(next_q - det_c);
			left_detail = max(off.x, max(off.y, off.z)) > det_r * 1.5;
		}

		if (escaped || stalled || left_detail || raw_steps >= pt.meta.x) {
			if (is_detail) {
				respawn_detail(pt, rng);
			} else {
				respawn_global(pt, rng);
			}
			continue;
		}

		pt.pos_age.xyz = next_q;
		pt.pos_age.w = eq_age;
		pt.meta.z = raw_steps;

		float att_frac = smoothstep(45.0, 220.0, eq_age);
		uint w_att = uint(round(att_frac * 16.0));
		uint w_amb = 16u - w_att;

		if (is_detail) {
			splat_detail(next_q, w_amb, w_att);
		} else {
			// Splat into global 3D volume
			vec3 uvw = next_q * 0.5 + 0.5;
			uvec3 cell = min(uvec3(uvw * float(NG)), uvec3(NG - 1u));
			uint base = (cell.x + cell.y * NG + cell.z * NG * NG) * 2u;
			if (w_amb > 0u) atomicAdd(accum[base], w_amb);
			if (w_att > 0u) atomicAdd(accum[base + 1u], w_att);

			// If this global (often converged attractor) step passes through the detail box,
			// cubic-Hermite subdivide it so crisp curved filaments transfer into the detail grid
			float pad = det_r + h_global;
			vec3 d0 = abs(q - det_c);
			vec3 d1 = abs(next_q - det_c);
			if (max(d0.x, max(d0.y, d0.z)) < pad || max(d1.x, max(d1.y, d1.z)) < pad) {
				float det_voxel = (2.0 * det_r) / float(ND);
				int micro = clamp(int(ceil(h_global / max(det_voxel, 1e-4))), 1, 8);
				vec3 m0 = k1 * h_global;
				vec3 m1 = k4 * h_global;
				for (int m = 0; m < micro; m++) {
					float u = (float(m) + 0.5) / float(micro);
					float u2 = u * u;
					float u3 = u2 * u;
					vec3 pq = (2.0 * u3 - 3.0 * u2 + 1.0) * q
					+ (u3 - 2.0 * u2 + u) * m0
					+ (-2.0 * u3 + 3.0 * u2) * next_q
					+ (u3 - u2) * m1;
					splat_detail(pq, w_amb, w_att);
				}
			}
		}
	}

	pt.meta.y = uintBitsToFloat(rng);
	particles[id] = pt;
}
