#version 430 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow_distort.glsl"
#include "/lib/voxel_gi.glsl"

// =============================================================================
// Blacklight v4.1 — 3D Colored Voxel Floodfill GI + Sun Bounce Pass 0 (B -> A)
// 64x48x64 camera-shifted propagation via L1-cached texelFetch:
//   .rgb = Colored Emitter GI (streetlamps, consoles, crimson biomass)
//   .a   = Sun-Lit Wall/Street Secondary Bounce (quasi-PTGI indoor/alley bounce)
// =============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;

#if VOXEL_GI > 0
const ivec3 workGroups = ivec3(8, 6, 8);

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform int frameCounter;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 sunPosition;
uniform vec3 upPosition;
uniform float rainStrength;

uniform usampler3D voxelDataTex;
uniform sampler3D  lightVolBTex;
uniform sampler2DShadow shadowtex1;
layout(rgba16f) uniform writeonly image3D lightVolAImg;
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
        imageStore(lightVolAImg, p, vec4(unpackVoxelEmitter(selfData), 0.0));
        return;
    }
    if ((selfData & VOXEL_OPAQUE_BIT) != 0u) {
        imageStore(lightVolAImg, p, vec4(0.0));
        return;
    }

    ivec3 currOrigin = getVoxelGridOrigin(cameraPosition);
    ivec3 prevOrigin = getVoxelGridOrigin(previousCameraPosition);
    ivec3 camShift = currOrigin - prevOrigin;
    bool resetHistory = (frameCounter < 2) ||
        (max(abs(camShift.x), max(abs(camShift.y), abs(camShift.z))) > 16);

    const ivec3 OFF[6] = ivec3[6](
        ivec3( 0,-1, 0), ivec3( 1, 0, 0),
        ivec3(-1, 0, 0), ivec3( 0, 0, 1),
        ivec3( 0, 0,-1), ivec3( 0, 1, 0)
    );

    vec4 sumN = vec4(0.0);
    vec4 maxN = vec4(0.0);
    if (resetHistory) {
        for (int i = 0; i < 6; i++) {
            ivec3 np = p + OFF[i];
            if (!inVoxelBounds(np)) continue;
            uint nData = texelFetch(voxelDataTex, np, 0).r;
            vec4 nLight = vec4(unpackVoxelEmitter(nData), 0.0);
            sumN += nLight;
            maxN = max(maxN, nLight);
        }
    } else {
        for (int i = 0; i < 6; i++) {
            ivec3 prevNp = p + OFF[i] + camShift;
            if (!inVoxelBounds(prevNp)) continue;
            vec4 nLight = max(texelFetch(lightVolBTex, prevNp, 0), vec4(0.0));
            sumN += nLight;
            maxN = max(maxN, nLight);
        }
    }

    vec4 prop = mix(maxN, sumN * (1.0 / 6.0), 0.52) * 0.87;

    // 3D Sun-Lit Surface Secondary Bounce Injection (zero cost at night / heavy rain!)
    #ifdef VOXEL_SUN_BOUNCE
    float sunElev = dot(normalize(sunPosition), normalize(upPosition));
    float sunVis = smoothstep(-0.02, 0.10, sunElev) * (1.0 - rainStrength * 0.85);
    if (sunVis > 0.02) {
        bool touchesSolid = false;
        for (int i = 0; i < 6; i++) {
            ivec3 np = p + OFF[i];
            if (!inVoxelBounds(np)) continue;
            if ((texelFetch(voxelDataTex, np, 0).r & VOXEL_OPAQUE_BIT) != 0u) {
                touchesSolid = true;
                break;
            }
        }
        if (touchesSolid) {
            vec3 voxelPlayerPos = (vec3(currOrigin + p) + vec3(0.5)) - cameraPosition;
            vec4 sClip = shadowProjection * shadowModelView * vec4(voxelPlayerPos, 1.0);
            if (abs(sClip.w) > 1e-5) {
                sClip.xyz /= sClip.w;
                sClip.xyz = distortShadowClip(sClip.xyz);
                vec3 sc = sClip.xyz * 0.5 + 0.5;
                if (sc.x > 0.004 && sc.x < 0.996 && sc.y > 0.004 && sc.y < 0.996 && sc.z >= 0.0 && sc.z <= 1.0) {
                    float sunHit = texture(shadowtex1, vec3(sc.xy, max(sc.z - 0.0012, 0.0)));
                    prop.a = max(prop.a, sunHit * sunVis * 0.92);
                }
            }
        }
    } else {
        prop.a = 0.0;
    }
    #else
    prop.a = 0.0;
    #endif

    imageStore(lightVolAImg, p, vec4(min(prop.rgb, vec3(3.0)), min(prop.a, 1.5)));
    #endif
}
