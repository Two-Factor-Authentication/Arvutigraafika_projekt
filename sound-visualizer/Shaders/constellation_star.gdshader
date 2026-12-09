shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform float elapsed_time = 0.0;
uniform float star_lifetime = 4.0;
uniform float fade_duration = 2.0;
uniform float glow_energy = 1.15;
uniform float depth_strength = 0.15;
uniform float flash_decay : hint_range(1.0, 25.0) = 6.0;
varying vec4 data;
varying float depth_factor;
void vertex() {
    data = INSTANCE_CUSTOM;
    depth_factor = 1.0 - depth_strength * clamp(-(VIEW_MATRIX * MODEL_MATRIX[3]).z / 30.0, 0.0, 1.0);
    float sx = length(MODEL_MATRIX[0].xyz);
    float sy = length(MODEL_MATRIX[1].xyz);
    float sz = length(MODEL_MATRIX[2].xyz);
    MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(INV_VIEW_MATRIX[0].xyz*sx,0.0),vec4(INV_VIEW_MATRIX[1].xyz*sy,0.0),vec4(INV_VIEW_MATRIX[2].xyz*sz,0.0),MODEL_MATRIX[3]);
}
vec3 spectral_tint(float t) {
    return mix(vec3(1.0, 0.65, 0.32), vec3(0.32, 0.58, 1.0), clamp(t, 0.0, 1.0));
}
void fragment() {
    float age = max(elapsed_time-data.x,0.0);
    float fade = 1.0-smoothstep(star_lifetime-max(fade_duration,0.001),star_lifetime,age);
    vec2 p = UV*2.0-1.0;
    float r = length(p);
    float core = exp(-r*r*50.0);
    float halo = exp(-r*r*7.0)*0.25;
    float rays = exp(-abs(p.x)*40.0-abs(p.y)*3.5) + exp(-abs(p.y)*40.0-abs(p.x)*3.5);
    float flash = exp(-age * flash_decay);
    vec3 tint = spectral_tint(data.y);
    vec3 color = tint * glow_energy * (core*1.1 + halo + rays*0.30) * (1.0+flash*(0.7+data.w*1.5));
    float alpha = depth_factor*fade*data.z*(1.0-smoothstep(0.65,1.0,r));
	ALBEDO = color;
	ALPHA = alpha;
}
