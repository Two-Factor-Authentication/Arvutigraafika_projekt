shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never;
uniform float elapsed_time = 0.0;
uniform float star_lifetime = 4.0;
uniform float fade_duration = 2.0;
uniform float line_opacity = 0.25;
void fragment() {
    float age = elapsed_time - UV.x;
	
    vec3 color = vec3(0.55,0.68,0.9);
    float alpha = line_opacity * (1.0 - smoothstep(star_lifetime-max(fade_duration,0.001),star_lifetime,age));

	ALBEDO = color;
	ALPHA = alpha;
}
