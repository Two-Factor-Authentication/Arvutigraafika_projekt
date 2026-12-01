shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform vec2 tex_size = vec2(256.0, 64.0);
uniform float head_uv = 0.0;
uniform float displacement_scale : hint_range(0.0, 1.0) = 0.35;
// Shifts where new audio erupts along the front arc (0.0 = center front, -0.15 = lower front).
uniform float front_offset : hint_range(-0.5, 0.5) = -0.10;
uniform vec3 base_color : source_color = vec3(0.85, 0.85, 0.85);
uniform float roughness_val : hint_range(0.0, 1.0) = 0.45;

float sample_height(float u_time, float v_freq) {
	// Ring-buffer lookup: u_time = 0 is newest (front), increasing u_time moves up & away
	float sample_u = fract(head_uv - u_time);
	float clamped_v = clamp(v_freq, 0.0, 1.0);
	float raw = textureLod(height_map, vec2(sample_u, clamped_v), 0.0).r;

	// Smoothly ramp in at the front eruption line and flatten old data before it wraps under
	float front_fade = smoothstep(0.0, 0.03, u_time);
	float back_fade = 1.0 - smoothstep(0.88, 1.0, u_time);

	// Taper height to 0 at left/right poles to prevent pinching artifacts
	float pole_taper = sin(clamped_v * PI);

	return raw * front_fade * back_fade * pole_taper * displacement_scale;
}

void vertex() {
	float radius = length(VERTEX);
	vec3 n = normalize(VERTEX);

	// Local +Z = front, local +X = top (due to Z=90 deg node rotation)
	// u_time: 0.0 = front, 0.25 = top, 0.5 = back, 0.75 = bottom
	float u_time = fract(atan(VERTEX.x, VERTEX.z) / TAU - front_offset);
	// v_freq: 0.0 = left pole (bass), 1.0 = right pole (treble)
	float v_freq = acos(clamp(n.y, -1.0, 1.0)) / PI;

	float h_c = sample_height(u_time, v_freq);

	// Finite-difference normal recalculation for height-map lighting
	float du = 1.0 / tex_size.x;
	float dv = 1.0 / tex_size.y;
	float h_u = sample_height(fract(u_time + du), v_freq);
	float h_v = sample_height(u_time, min(v_freq + dv, 1.0));

	float ring_r = length(VERTEX.xz);
	if (ring_r > 0.001) {
		vec3 t_time = normalize(vec3(VERTEX.z, 0.0, -VERTEX.x));
		vec3 t_freq = -cross(n, t_time);

		vec3 d_u = t_time * (ring_r * du * TAU) + n * (h_u - h_c);
		vec3 d_v = t_freq * (radius * dv * PI) + n * (h_v - h_c);
		NORMAL = normalize(cross(d_v, d_u));
	}

	VERTEX = n * (radius + h_c);
}

void fragment() {
	ALBEDO = base_color;
	ROUGHNESS = roughness_val;
	METALLIC = 0.05;
}