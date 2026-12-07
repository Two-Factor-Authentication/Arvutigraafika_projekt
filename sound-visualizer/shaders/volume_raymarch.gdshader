shader_type spatial;
render_mode unshaded, cull_front, blend_add, depth_draw_never;

uniform sampler3D volume_tex : filter_linear, repeat_disable;
uniform sampler3D detail_tex : filter_linear, repeat_disable;

uniform vec3 detail_center = vec3(0.0);
uniform float detail_radius = 0.35;
uniform float detail_strength : hint_range(0.0, 1.0) = 1.0;
uniform float near_fade_dist : hint_range(0.0, 0.35) = 0.06;

uniform int steps : hint_range(32, 256) = 128;
uniform float ambient_exposure : hint_range(0.01, 20.0) = 1.8;
uniform float attractor_exposure : hint_range(0.01, 20.0) = 0.9;
uniform float ambient_weight : hint_range(0.0, 5.0) = 1.1;
uniform float attractor_weight : hint_range(0.0, 5.0) = 2.2;
uniform float brightness : hint_range(0.05, 5.0) = 0.85;

uniform vec3 deep_blue : source_color = vec3(0.02, 0.10, 0.95);
uniform vec3 ice_blue  : source_color = vec3(0.50, 0.72, 1.00);
uniform vec3 core_white : source_color = vec3(0.95, 0.98, 1.00);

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

float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void fragment() {
    vec3 ro = v_cam_local;
    vec3 rd = normalize(v_local_pos - v_cam_local);

    vec2 hit = intersect_sphere(ro, rd, 0.5);
    float t_start = max(hit.x, 0.0);
    float t_end = hit.y;

    if (t_end <= t_start) {
        discard;
    }

    float dt_global = 1.0 / float(steps);
    float dt_detail = clamp(detail_radius / 72.0, 0.0015, dt_global);
    float init_dt = mix(dt_global, dt_detail, detail_strength);
    float t = t_start + init_dt * ign(FRAGCOORD.xy);

    vec3 accum = vec3(0.0);
    int max_iters = steps * 2;

    for (int i = 0; i < max_iters; i++) {
        if (t >= t_end) {
            break;
        }

        vec3 p_local = ro + rd * t;
        vec3 uvw = p_local + 0.5;
        vec2 d = texture(volume_tex, uvw).rg;

        float box_mask = 0.0;
        if (detail_strength > 0.001) {
            vec3 q = p_local * 2.0;
            vec3 duvw = ((q - detail_center) / detail_radius) * 0.5 + 0.5;
            if (all(greaterThan(duvw, vec3(0.0))) && all(lessThan(duvw, vec3(1.0)))) {
                vec3 bdist = min(duvw, 1.0 - duvw);
                box_mask = smoothstep(0.0, 0.18, min(bdist.x, min(bdist.y, bdist.z))) * detail_strength;
                vec2 d_det = texture(detail_tex, duvw).rg;
                d = mix(d, d_det, box_mask);
            }
        }

        float step_dt = mix(dt_global, dt_detail, box_mask);
        float seg_dt = min(step_dt, t_end - t);

        float rim = smoothstep(0.5, 0.47, length(p_local));
        float near_fade = smoothstep(0.0, near_fade_dist, t);
        d *= rim * near_fade;

        float amb = log(1.0 + d.r * ambient_exposure);
        float att = log(1.0 + d.g * attractor_exposure);

        float depth_frac = clamp((t - t_start), 0.0, 1.0);
        vec3 depth_tint = mix(vec3(1.05, 1.02, 1.0), vec3(0.55, 0.65, 1.15), depth_frac);

        vec3 amb_col = mix(deep_blue, ice_blue, clamp(amb * 0.35, 0.0, 1.0)) * amb * ambient_weight;
        vec3 att_col = mix(ice_blue, core_white, clamp(att * 0.45, 0.0, 1.0)) * att * attractor_weight;

        accum += (amb_col + att_col) * depth_tint * seg_dt;
        t += step_dt;
    }

    vec3 col = 1.0 - exp(-accum * brightness);
    col += max(accum * brightness - 1.5, vec3(0.0)) * 0.25;

    ALBEDO = col;
    ALPHA = 1.0;
}