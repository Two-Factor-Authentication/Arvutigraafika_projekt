#[compute]
#version 450

layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 0, std430) restrict buffer DetailAccumBuffer {
    uint detail_accum[];
};

layout(set = 0, binding = 1) uniform sampler3D prev_detail_tex;
layout(rg16f, set = 0, binding = 2) uniform writeonly image3D curr_detail_img;

layout(push_constant, std430) uniform ResolveDetailParams {
    vec4 old_center_radius;  // xyz = prev center in ball space, w = prev radius (0 if cleared)
    vec4 new_center_radius;  // xyz = curr center in ball space, w = curr radius
    vec4 decay_gain_pad;     // x = decay, y = detail_gain
    uvec4 meta;              // x = detail_size, y = clear_volume
} params;

void main() {
    uvec3 gid = gl_GlobalInvocationID;
    uint N = params.meta.x;
    if (gid.x >= N || gid.y >= N || gid.z >= N) {
        return;
    }

    uint base = (gid.x + gid.y * N + gid.z * N * N) * 2u;

    if (params.meta.y == 1u) {
        detail_accum[base] = 0u;
        detail_accum[base + 1u] = 0u;
        imageStore(curr_detail_img, ivec3(gid), vec4(0.0));
        return;
    }

    uint raw_amb = detail_accum[base];
    uint raw_att = detail_accum[base + 1u];
    detail_accum[base] = 0u;
    detail_accum[base + 1u] = 0u;

    // Reproject this voxel's ball-space coordinate into last frame's detail box
    vec2 prev = vec2(0.0);
    if (params.old_center_radius.w > 1e-5) {
        vec3 uvw_new = (vec3(gid) + 0.5) / float(N);
        vec3 q = params.new_center_radius.xyz + (uvw_new * 2.0 - 1.0) * params.new_center_radius.w;
        vec3 uvw_old = ((q - params.old_center_radius.xyz) / params.old_center_radius.w) * 0.5 + 0.5;

        if (all(greaterThanEqual(uvw_old, vec3(0.0))) && all(lessThanEqual(uvw_old, vec3(1.0)))) {
            prev = textureLod(prev_detail_tex, uvw_old, 0.0).rg;
        }
    }

    vec2 incoming = vec2(float(raw_amb), float(raw_att)) * params.decay_gain_pad.y;
    vec2 next_val = min(prev * params.decay_gain_pad.x + incoming, vec2(60000.0));
    imageStore(curr_detail_img, ivec3(gid), vec4(next_val, 0.0, 0.0));
}