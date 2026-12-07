shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform float progress = 0.0;
uniform float start_color_factor = 0.5;
uniform float end_color_factor = 0.5;
vec3 spectral_tint(float t) {
    return mix(vec3(1.0,0.65,0.32),vec3(0.32,0.58,1.0),clamp(t,0.0,1.0));
}
void fragment() {
    float x = UV.x;
    float y = abs(UV.y*2.0-1.0);
    float reveal = 1.0-smoothstep(progress,progress+0.012,x);
    float core = exp(-y*y*50.0);
    float halo = exp(-y*y*7.0)*0.25;
    vec3 tint = spectral_tint(mix(start_color_factor,end_color_factor,x));
    ALBEDO = tint*(core*1.1+halo);
    ALPHA = reveal*(1.0-smoothstep(0.65,1.0,y));
}
