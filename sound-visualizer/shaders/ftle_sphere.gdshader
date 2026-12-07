shader_type spatial;
render_mode unshaded, cull_front;

uniform int view_mode : hint_enum("Cutaway Sphere,Slice Plane,Onion Shell,Tri-Planar") = 0;
uniform int flow_direction : hint_enum("Forward (Basins & Manifolds),Backward (Attractor Sheets)") = 0;

uniform int field_a = 0;
uniform int field_b = 0;
uniform float blend : hint_range(0.0, 1.0) = 0.0;
uniform float scale_multiplier : hint_range(0.25, 3.0) = 1.0;

uniform float shell_radius : hint_range(0.08, 0.98) = 0.96;
uniform vec3 slice_normal = vec3(0.0, 0.0, 1.0);
uniform float slice_offset : hint_range(-0.98, 0.98) = 0.0;

// Total integration steps = blocks * 4 (16 blocks = 64 RK2 steps)
uniform int blocks : hint_range(4, 48) = 16;
uniform float step_size : hint_range(0.005, 0.08) = 0.032;

uniform float black_threshold : hint_range(0.0, 2.5) = 0.35;
uniform float contrast : hint_range(0.2, 8.0) = 1.85;
uniform float shell_rim_tint : hint_range(0.0, 0.3) = 0.06;

varying vec3 v_local_pos;
varying vec3 v_cam_local;

void vertex() {
    v_local_pos = VERTEX;
    v_cam_local = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

vec2 intersect_sphere(vec3 ro, vec3 rd, float r) {
    float b = dot(ro, rd);
    float c = dot(ro, ro) - r * r;
    float h = b * b - c;
    if (h < 0.0) {
        return vec2(1.0, -1.0);
    }
    h = sqrt(h);
    return vec2(-b - h, -b + h);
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
vec3 dir_field_preset(int field_id, vec3 q) {
    vec3 center = vec3(0.0);
    float base_scale = 10.0;

    if (field_id == 0) {          // Lorenz
        center = vec3(0.0, 0.0, 25.0);
        base_scale = 22.0;
    } else if (field_id == 1) {   // Aizawa
        center = vec3(0.0, 0.0, 0.35);
        base_scale = 1.35;
    } else if (field_id == 2) {   // Thomas
        center = vec3(0.0);
        base_scale = 3.2;
    } else if (field_id == 3) {   // Dadras
        center = vec3(0.0);
        base_scale = 7.5;
    } else {                      // Halvorsen
        center = vec3(-2.5, -2.5, -2.5);
        base_scale = 7.5;
    }

    float qlen = length(q);
    float r = min(qlen, 0.996);
    vec3 q_safe = (qlen > 0.996) ? (q * (0.996 / qlen)) : q;
    float S = base_scale * scale_multiplier;
    vec3 p = center + (S / (1.0 - r)) * q_safe;

    vec3 v = vec3(0.0);
    if (field_id == 0) {
        v = vec3(
            10.0 * (p.y - p.x),
            p.x * (28.0 - p.z) - p.y,
            p.x * p.y - 2.6666667 * p.z
        );
    } else if (field_id == 1) {
        float r2_xy = p.x * p.x + p.y * p.y;
        v = vec3(
            (p.z - 0.7) * p.x - 3.5 * p.y,
            3.5 * p.x + (p.z - 0.7) * p.y,
            0.6 + 0.95 * p.z - (p.z * p.z * p.z) / 3.0
                - r2_xy * (1.0 + 0.25 * p.z) + 0.1 * p.z * p.x * p.x * p.x
        );
    } else if (field_id == 2) {
        v = sin(p.yzx) - 0.19 * p;
    } else if (field_id == 3) {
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
    if (blend <= 0.0001 || field_a == field_b) {
        return dir_field_preset(field_a, q);
    }
    if (blend >= 0.9999) {
        return dir_field_preset(field_b, q);
    }
    vec3 wa = dir_field_preset(field_a, q);
    vec3 wb = dir_field_preset(field_b, q);
    return safe_normalize(mix(wa, wb, blend));
}

vec3 rk2_step(vec3 q, float h) {
    vec3 k1 = dir_field_ball(q);
    vec3 k2 = dir_field_ball(q + 0.5 * h * k1);
    return q + h * k2;
}

vec3 color_ramp(float ftle) {
    float v = max(ftle - black_threshold, 0.0) * contrast;
    // Soft exponential curve keeps deep blue veins visible inside glowing white feathers
    float t = 1.0 - exp(-v);

    vec3 c0 = vec3(0.00, 0.00, 0.00); // Pitch black (coherent / stable)
    vec3 c1 = vec3(0.01, 0.06, 0.92); // Electric cobalt edge
    vec3 c2 = vec3(0.36, 0.48, 1.00); // Periwinkle veins
    vec3 c3 = vec3(0.88, 0.91, 1.00); // Ice white
    vec3 c4 = vec3(1.00, 1.00, 1.00); // Pure white peaks

    if (t < 0.22) {
        return mix(c0, c1, smoothstep(0.0, 0.22, t));
    } else if (t < 0.52) {
        return mix(c1, c2, (t - 0.22) / 0.30);
    } else if (t < 0.84) {
        return mix(c2, c3, (t - 0.52) / 0.32);
    }
    return mix(c3, c4, (t - 0.84) / 0.16);
}

void fragment() {
    // Work in unit-ball coordinates (SphereMesh radius 0.5 -> multiply by 2.0)
    vec3 ro = v_cam_local * 2.0;
    vec3 rd = normalize(v_local_pos - v_cam_local);

    float R = clamp(shell_radius, 0.08, 0.985);
    vec3 N = safe_normalize(slice_normal);
    if (length(N) < 0.5) {
        N = vec3(0.0, 0.0, 1.0);
    }
    float d = slice_offset * R;

    float hit_t = -1.0;
    vec3 surf_n = vec3(0.0, 0.0, 1.0);
    bool is_shell = false;

    if (view_mode == 0) {
        // Cutaway Sphere: CSG intersection of ball (|q| <= R) and half-space (dot(q, N) <= d)
        vec2 hs = intersect_sphere(ro, rd, R);
        if (hs.x > hs.y || hs.y <= 0.0) {
            discard;
        }

        float denom = dot(rd, N);
        float num = d - dot(ro, N);
        vec2 hp = vec2(-1e9, 1e9);

        if (abs(denom) < 1e-6) {
            if (num < 0.0) {
                discard;
            }
        } else {
            float tp = num / denom;
            if (denom > 0.0) {
                hp = vec2(-1e9, tp);
            } else {
                hp = vec2(tp, 1e9);
            }
        }

        float t_enter = max(hs.x, hp.x);
        float t_exit = min(hs.y, hp.y);
        if (t_enter > t_exit || t_exit <= 0.0) {
            discard;
        }

        if (t_enter > 0.0) {
            hit_t = t_enter;
            is_shell = (hs.x >= hp.x);
            surf_n = is_shell ? normalize(ro + rd * hit_t) : N;
        } else {
            hit_t = t_exit;
            is_shell = (hs.y <= hp.y);
            surf_n = is_shell ? -normalize(ro + rd * hit_t) : -N;
        }
    } else if (view_mode == 1) {
        // Slice Plane clipped to radius R
        float denom = dot(rd, N);
        if (abs(denom) < 1e-6) {
            discard;
        }
        float tp = (d - dot(ro, N)) / denom;
        if (tp <= 0.0) {
            discard;
        }
        vec3 q_try = ro + rd * tp;
        if (length(q_try) > R) {
            discard;
        }
        hit_t = tp;
        surf_n = (denom < 0.0) ? N : -N;
    } else if (view_mode == 2) {
        // Onion Shell at radius R
        vec2 hs = intersect_sphere(ro, rd, R);
        hit_t = (hs.x > 0.0) ? hs.x : hs.y;
        if (hit_t <= 0.0) {
            discard;
        }
        is_shell = true;
        surf_n = normalize(ro + rd * hit_t);
    } else {
        // Tri-Planar: 3 orthogonal disks (XY, XZ, YZ) clipped to radius R
        float best_t = 1e9;
        vec3 best_n = vec3(0.0, 0.0, 1.0);

        if (abs(rd.x) > 1e-6) {
            float tx = -ro.x / rd.x;
            if (tx > 0.0 && tx < best_t && length(ro + rd * tx) <= R) {
                best_t = tx;
                best_n = vec3(rd.x < 0.0 ? 1.0 : -1.0, 0.0, 0.0);
            }
        }
        if (abs(rd.y) > 1e-6) {
            float ty = -ro.y / rd.y;
            if (ty > 0.0 && ty < best_t && length(ro + rd * ty) <= R) {
                best_t = ty;
                best_n = vec3(0.0, rd.y < 0.0 ? 1.0 : -1.0, 0.0);
            }
        }
        if (abs(rd.z) > 1e-6) {
            float tz = -ro.z / rd.z;
            if (tz > 0.0 && tz < best_t && length(ro + rd * tz) <= R) {
                best_t = tz;
                best_n = vec3(0.0, 0.0, rd.z < 0.0 ? 1.0 : -1.0);
            }
        }

        if (best_t > 1e8) {
            discard;
        }
        hit_t = best_t;
        surf_n = best_n;
    }

    vec3 q_hit = ro + rd * hit_t;

    // Build orthonormal tangent basis on the hit surface
    vec3 up = (abs(surf_n.y) < 0.95) ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 T = normalize(cross(up, surf_n));
    vec3 B = cross(surf_n, T);

    // Distance-scaled perturbation keeps micro-filaments crisp as you zoom in
    float eps = clamp(hit_t * 0.0012, 0.00015, 0.0015);
    float dir_sign = (flow_direction == 0) ? 1.0 : -1.0;
    float h = step_size * dir_sign;

    vec3 q = q_hit;
    vec3 v1 = T;
    vec3 v2 = B;
    float log_stretch = 0.0;

    for (int b = 0; b < blocks; b++) {
        vec3 q1 = q + v1 * eps;
        vec3 q2 = q + v2 * eps;

        for (int s = 0; s < 4; s++) {
            q  = rk2_step(q, h);
            q1 = rk2_step(q1, h);
            q2 = rk2_step(q2, h);
        }

        v1 = (q1 - q) / eps;
        v2 = (q2 - q) / eps;

        float m = max(length(v1), length(v2));
        if (m > 1e-6) {
            v1 /= m;
            v2 /= m;
            log_stretch += log(m);
        }

        // Stop cleanly if trajectory reaches infinity (sphere boundary)
        if (dot(q, q) >= 0.988) {
            break;
        }
    }

    // Exact maximum singular value of the 3x2 Cauchy-Green tensor J^T J
    float a = dot(v1, v1);
    float b_dot = dot(v1, v2);
    float c = dot(v2, v2);
    float disc = sqrt(max((a - c) * (a - c) + 4.0 * b_dot * b_dot, 0.0));
    float lambda_max = 0.5 * (a + c + disc);

    float total_horizon = max(float(blocks * 4) * step_size, 1e-4);
    float total_log = log_stretch + 0.5 * log(max(lambda_max, 1e-6));
    float ftle = max(total_log / total_horizon, 0.0);

    vec3 col = color_ramp(ftle);

    // Subtle rim definition on the curved outer shell so Cutaway / Onion modes read in 3D
    if (is_shell && shell_rim_tint > 0.001) {
        float fresnel = pow(1.0 - abs(dot(normalize(surf_n), -rd)), 3.0);
        col += vec3(0.06, 0.22, 1.0) * fresnel * shell_rim_tint;
    }

    ALBEDO = col;
    ALPHA = 1.0;
}