#version 430 compatibility

#include "/lib/settings.glsl"
#include "/lib/voxel_gi.glsl"

// =============================================================================
// Blacklight v4.1 — 3D Colored Voxel Floodfill GI + Sun Bounce Pass 1 (A -> B)
// Propagates BOTH .rgb (colored emitters) & .a (3D sun secondary bounce) in SIMD vec4!
// Final output for Balanced (VOXEL_GI == 1) resides in lightVolBTex!
// =============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;

#if VOXEL_GI > 0
const ivec3 workGroups = ivec3(8, 6, 8);

uniform usampler3D voxelDataTex;
uniform sampler3D  lightVolATex;
layout(rgba16f) uniform writeonly image3D lightVolBImg;
#else
const ivec3 workGroups = ivec3(1, 1, 1);
#endif

void main() {
    #if VOXEL_GI == 0
    return;
    #else
    ivec3 p = ivec3(gl_GlobalInvocationID.xyz);
    if (!inVoxelBounds(p)) return;

    uint selfData = texelFetch(voxelDataTex, p, 0).r;
    if ((selfData & VOXEL_EMITTER_BIT) != 0u) {
        imageStore(lightVolBImg, p, vec4(unpackVoxelEmitter(selfData), 0.0));
        return;
    }
    if ((selfData & VOXEL_OPAQUE_BIT) != 0u) {
        imageStore(lightVolBImg, p, vec4(0.0));
        return;
    }

    const ivec3 OFF[6] = ivec3[6](
        ivec3( 1, 0, 0), ivec3(-1, 0, 0),
        ivec3( 0, 1, 0), ivec3( 0,-1, 0),
        ivec3( 0, 0, 1), ivec3( 0, 0,-1)
    );

    vec4 sumN = vec4(0.0);
    vec4 maxN = vec4(0.0);
    for (int i = 0; i < 6; i++) {
        ivec3 np = p + OFF[i];
        if (!inVoxelBounds(np)) continue;
        vec4 nLight = max(texelFetch(lightVolATex, np, 0), vec4(0.0));
        sumN += nLight;
        maxN = max(maxN, nLight);
    }

    vec4 prop = mix(maxN, sumN * (1.0 / 6.0), 0.52) * 0.87;
    // Preserve direct sun-lit boundary seed from Pass 0 so sunlit edges stay crisp
    float selfSun = max(texelFetch(lightVolATex, p, 0).a, 0.0);
    prop.a = max(prop.a, selfSun * 0.94);
    imageStore(lightVolBImg, p, vec4(min(prop.rgb, vec3(3.0)), min(prop.a, 1.5)));
    #endif
}
