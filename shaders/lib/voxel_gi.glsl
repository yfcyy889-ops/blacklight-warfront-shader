#ifndef BLACKLIGHT_VOXEL_GI_GLSL
#define BLACKLIGHT_VOXEL_GI_GLSL

// =============================================================================
// Blacklight v4.1 — Camera-Centered 3D Colored Voxel Floodfill GI + Sun Bounce
// Volume: 64 x 48 x 64 centered at floor(cameraPosition) (+/-32m XZ, +/-24m Y)
// lightVolA/B RGBA16F layout:
//   .rgb : Colored Emitter 3D Floodfill GI (streetlamps, consoles, crimson biomass)
//   .a   : Sun-Lit Surface Secondary Bounce 3D Floodfill (quasi-PTGI alley/lobby bounce)
// Bit layout in R32UI voxelDataImg:
//   bits [0..7]   : Emitter Red   (0..255)
//   bits [8..15]  : Emitter Green (0..255)
//   bits [16..23] : Emitter Blue  (0..255)
//   bit  [24]     : OPAQUE_BIT    (1 = solid wall blocks light propagation)
//   bit  [25]     : EMITTER_BIT   (1 = colored light source)
//   bits [26..31] : Emitter intensity scale (0..63 -> 0.0..3.15)
// =============================================================================

const ivec3 VOXEL_VOL_SIZE = ivec3(64, 48, 64);
const ivec3 VOXEL_HALF_SIZE = ivec3(32, 24, 32);

const uint VOXEL_OPAQUE_BIT  = 1u << 24;
const uint VOXEL_EMITTER_BIT = 1u << 25;

ivec3 getVoxelGridOrigin(vec3 camPos) {
    return ivec3(floor(camPos)) - VOXEL_HALF_SIZE;
}

bool inVoxelBounds(ivec3 v) {
    return all(greaterThanEqual(v, ivec3(0))) && all(lessThan(v, VOXEL_VOL_SIZE));
}

uint packVoxelEmitter(vec3 color01, float intensity, bool isOpaque) {
    uvec3 c = uvec3(clamp(color01, vec3(0.0), vec3(1.0)) * 255.0 + 0.5);
    uint inten = uint(clamp(intensity * 20.0 + 0.5, 1.0, 63.0));
    return (inten << 26) | VOXEL_EMITTER_BIT | (isOpaque ? VOXEL_OPAQUE_BIT : 0u) | (c.b << 16) | (c.g << 8) | c.r;
}

vec3 unpackVoxelEmitter(uint voxelBits) {
    if ((voxelBits & VOXEL_EMITTER_BIT) == 0u) return vec3(0.0);
    float r = float(voxelBits & 255u) / 255.0;
    float g = float((voxelBits >> 8) & 255u) / 255.0;
    float b = float((voxelBits >> 16) & 255u) / 255.0;
    float inten = float((voxelBits >> 26) & 63u) / 20.0;
    return vec3(r, g, b) * inten;
}

// Single hardware trilinear fetch returning vec4(coloredEmitterGI.rgb, sunSecondaryBounce)
// Offsets +0.54m along world normal -> zero 1-block solid wall light bleed!
vec4 sampleVoxelVolume4(sampler3D lightVol, vec3 playerPos, vec3 worldNormal, vec3 camPos) {
    vec3 origin = vec3(getVoxelGridOrigin(camPos));
    vec3 sampleWorld = playerPos + camPos + worldNormal * 0.54;
    vec3 uvw = (sampleWorld - origin) / vec3(VOXEL_VOL_SIZE);
    vec3 edgeDist = abs(uvw * 2.0 - 1.0);
    float maxEdge = max(edgeDist.x, max(edgeDist.y, edgeDist.z));
    if (maxEdge >= 0.99) return vec4(0.0);
    float fade = 1.0 - smoothstep(0.76, 0.98, maxEdge);
    return max(texture(lightVol, uvw), vec4(0.0)) * fade;
}

// Near-range 3D Voxel Directional Light Occlusion Shadow (6-step L1-cached ray through voxelDataTex!)
// Traces along the dominant local light gradient so pillars, barricades & wall corners cast soft 3D shadows!
float computeVoxelLightOcclusion(
    sampler3D lightVol,
    usampler3D voxelTex,
    vec3 playerPos,
    vec3 worldNormal,
    vec3 camPos
) {
    vec3 origin = vec3(getVoxelGridOrigin(camPos));
    vec3 startWorld = playerPos + camPos + worldNormal * 0.56;
    vec3 invSize = 1.0 / vec3(VOXEL_VOL_SIZE);
    vec3 uvw = (startWorld - origin) * invSize;
    if (any(lessThan(uvw, vec3(0.04))) || any(greaterThan(uvw, vec3(0.96)))) return 1.0;

    // 4-tap forward gradient estimates dominant incoming local light direction in 3D world space
    vec3 c0 = max(texture(lightVol, uvw).rgb, vec3(0.0));
    float l0 = dot(c0, vec3(0.2126, 0.7152, 0.0722));
    if (l0 < 0.025) return 1.0;

    float lx = dot(max(texture(lightVol, uvw + vec3(invSize.x, 0.0, 0.0)).rgb, vec3(0.0)), vec3(0.2126, 0.7152, 0.0722));
    float ly = dot(max(texture(lightVol, uvw + vec3(0.0, invSize.y, 0.0)).rgb, vec3(0.0)), vec3(0.2126, 0.7152, 0.0722));
    float lz = dot(max(texture(lightVol, uvw + vec3(0.0, 0.0, invSize.z)).rgb, vec3(0.0)), vec3(0.2126, 0.7152, 0.0722));
    vec3 grad = vec3(lx - l0, ly - l0, lz - l0);
    float gLen = length(grad);
    if (gLen < 0.008) return 1.0;

    vec3 rayDir = grad / gLen;
    // Only test occlusion for light arriving in the front hemisphere of the surface
    if (dot(rayDir, worldNormal) < 0.05) return 0.72;

    float vis = 1.0;
    vec3 curPos = startWorld - origin + rayDir * 0.65;
    for (int i = 0; i < 6; i++) {
        ivec3 vp = ivec3(floor(curPos));
        if (!inVoxelBounds(vp)) break;
        uint bits = texelFetch(voxelTex, vp, 0).r;
        if ((bits & VOXEL_EMITTER_BIT) != 0u) break;
        if ((bits & VOXEL_OPAQUE_BIT) != 0u) {
            vis *= 0.68;
            if (vis < 0.45) break;
        }
        curPos += rayDir * 0.72;
    }
    return clamp(vis, 0.42, 1.0);
}

#endif
