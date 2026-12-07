shader_type spatial;

global uniform float current_peak;
global uniform float current_loudness;
uniform vec4 mat_color : source_color = vec4(1.0, 0.0, 0.0, 1.0);
uniform float initial_color_mult : hint_range(0.0, 1.0) = 0.5;

render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled, specular_disabled;

void vertex() {
	//VERTEX += NORMAL * min(0.25, pow(current_peak, 3));
}

void fragment() {
	
	ALBEDO =  mat_color.rgb *(initial_color_mult + current_loudness* current_loudness);
	ALPHA = 1.0f;
}

//void light() {
//	// Called for every pixel for every light affecting the material.
//	// Uncomment to replace the default light processing function with this one.
//}
