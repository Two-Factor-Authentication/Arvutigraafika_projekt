shader_type spatial;

render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled, specular_disabled;

global uniform float current_peak;
global uniform float current_loudness;
group_uniforms audio;
// Value used for maxing out how much the peak value is used
uniform float max_peak : hint_range(0.0, 1.0) = 0.2;
uniform float peak_scale_mult :hint_range(0.0, 1.0) = 0.1;

group_uniforms atmosphere;

uniform float intensity : hint_range(0.0, 1.0) =  0.;
// How wide the glowing rim is. Higher = the rim covers more of the mesh.
uniform float rim_power : hint_range(0.1, 6.0) = 2.2;
// How strongly the WHOLE surface is tinted
uniform float tint_amount : hint_range(0.0, 1.0) = 0.3;
// Pushes the skin out along the normals, in local units.
uniform float grow : hint_range(0.0, 0.1) = 0.012;
// Speed of the pulse in the rim.
uniform float pulse_speed : hint_range(0.0, 20.0) = 3.0;

// https://godotshaders.com/shader/poison-effect-shader-for-any-mesh/ as a reference
group_uniforms colors;
// Color of the atmosphere
uniform vec4 atmosphere_color : source_color = vec4(0.25, 0.5, 1.0, 1.0);
// Colour of the bright rim
uniform vec4 glow_color : source_color = vec4(0.35, 0.1, 1.0, 1.0);
// Brightness of the glow. Values above 1 bloom when glow is on.
uniform float glow_energy : hint_range(0.0, 6.0) = 1.6;

varying vec3 v_local;
varying float peak_effect;

void vertex() {
	peak_effect = min(max_peak, pow(current_loudness, 3));
	v_local = NORMAL;
	VERTEX += NORMAL * grow;
	VERTEX += NORMAL * peak_effect* peak_scale_mult;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	float pulse =  0.5  + 0.5 * (0.5 + 0.5 * cos(TIME * pulse_speed));
	vec3 col = atmosphere_color.rgb * (0.1 + 0.8 *fres * pulse);
	float alpha = tint_amount + fres*pulse;
	vec3 emission = glow_color.rgb *glow_energy * pulse * fres * peak_effect * (1.0/max_peak);
	ALBEDO = col;
	ALPHA = 1.0 * peak_effect * clamp(alpha, 0.0, 1.0) + intensity * (0.2 + peak_effect);
	EMISSION = emission;
}

//void light() {
//	// Called for every pixel for every light affecting the material.
//	// Uncomment to replace the default light processing function with this one.
//}
