#[compute]
#version 450

layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;

layout(set = 0, binding = 0, std430) restrict buffer AccumBuffer {
	uint accum[];
};

layout(rg16f, set = 0, binding = 1) uniform image3D volume_img;

layout(push_constant, std430) uniform ResolveParams {
	uint grid_size;
	float decay;
	float gain;
	uint clear_volume;
} params;

void main() {
	uvec3 gid = gl_GlobalInvocationID;
	uint N = params.grid_size;
	if (gid.x >= N || gid.y >= N || gid.z >= N) {
		return;
	}

	uint base = (gid.x + gid.y * N + gid.z * N * N) * 2u;

	if (params.clear_volume == 1u) {
		accum[base] = 0u;
		accum[base + 1u] = 0u;
		imageStore(volume_img, ivec3(gid), vec4(0.0));
		return;
	}

	uint raw_amb = accum[base];
	uint raw_att = accum[base + 1u];
	accum[base] = 0u;
	accum[base + 1u] = 0u;

	vec2 prev = imageLoad(volume_img, ivec3(gid)).rg;
	vec2 incoming = vec2(float(raw_amb), float(raw_att)) * params.gain;

	// Clamp below 65504 to prevent rg16f Inf/NaN when decay == 1.0
	vec2 next_val = min(prev * params.decay + incoming, vec2(60000.0));
	imageStore(volume_img, ivec3(gid), vec4(next_val, 0.0, 0.0));
}
