#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/lighting.glsl"
#include "/lib/sky.glsl"
#include "/lib/dh_material.glsl"
#ifndef WARFRONT_DH_TRANSLUCENT
#include "/lib/city_ground_border.glsl"
uniform int bedrockLevel, heightLimit;
#endif
uniform vec3 cameraPosition, sunPosition, shadowLightPosition, upPosition, fogColor;
uniform mat4 gbufferModelViewInverse;
uniform float far, rainStrength, wetness, nightVision, frameTimeCounter;
in vec4 lodColor;
in vec3 lodViewPos;
in vec3 lodViewNormal;
in vec2 lodLight;
flat in int lodMaterial;
#ifdef WARFRONT_DH_TRANSLUCENT
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D dhDepthTex1;
#ifdef WATER_REFRACTION
uniform int isEyeInWater;
#endif
uniform mat4 gbufferProjectionInverse;
uniform mat4 dhProjectionInverse;
layout(location = 2) out vec4 outVfxCoverage;
#endif
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;
void main() {
    if (lodColor.a <= 0.001) discard;
    vec3 normal = normalize(lodViewNormal);
    vec3 playerPos = (gbufferModelViewInverse * vec4(lodViewPos, 1.0)).xyz;
    vec3 worldNormal = normalize(mat3(gbufferModelViewInverse) * normal);
    vec2 lm = normalizeLightmap(lodLight);
    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
    vec3 viewDir = normalize(lodViewPos);
    vec3 horizon = computeWarfrontHorizonFog(sunPosition, upPosition, rainStrength, srgbToLinear(fogColor), dot(viewDir, normalize(sunPosition)));
    bool water = false;
    vec3 color;
    float alpha = 1.0;
#ifdef WARFRONT_DH_TRANSLUCENT
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    float nearDepth = texelFetch(depthtex0, pixel, 0).r;
    if (nearDepth < 1.0 && linearizeDepthZ(nearDepth, gbufferProjectionInverse) >= lodViewPos.z) discard;
    // DH 2.4.5 classifies ordinary stained glass as UNKNOWN. Match the opaque
    // backing in both depth spaces before omitting an overlapping near LOD pane.
    float innerRadius = min(96.0, 0.60 * far);
    if (lodMaterial == DH_BLOCK_UNKNOWN && nearDepth < 1.0
            && dot(lodViewPos, lodViewPos) < innerRadius * innerRadius) {
        float backingDepth = texelFetch(depthtex1, pixel, 0).r;
        if (backingDepth < 1.0) {
            float backingZ = linearizeDepthZ(backingDepth, gbufferProjectionInverse);
            float gap = lodViewPos.z - backingZ;
            if (gap >= 0.0 && gap <= 6.0) {
                float lodBackingDepth = texelFetch(dhDepthTex1, pixel, 0).r;
                if (lodBackingDepth < 1.0
                        && abs(linearizeDepthZ(lodBackingDepth, dhProjectionInverse) - backingZ) <= 0.25) discard;
            }
        }
    }
    water = lodMaterial == DH_BLOCK_WATER;
    alpha = lodColor.a;
    if (water) {
        float floorDepth = texelFetch(dhDepthTex1, pixel, 0).r;
        // Match native water's along-ray path length instead of the view-axis span.
        float thickness = floorDepth < 1.0
            ? max(lodViewPos.z - linearizeDepthZ(floorDepth, dhProjectionInverse), 0.0)
                / max(-viewDir.z, 1e-5)
            : 64.0;
        float depthFactor = 1.0 - exp(-thickness * 0.36);
        color = harborBorderWater(horizon, tf, dot(viewDir, normalize(upPosition)));
        alpha = mix(0.80, 0.97, depthFactor);
        #ifdef WATER_REFRACTION
        // Distant water with no recorded bottom has no transmitted background.
        // Match native water's resolved alpha above the surface.
        if (floorDepth >= 1.0 && isEyeInWater == 0) {
            alpha = mix(alpha, 1.0, smoothstep(96.0, 160.0, length(playerPos.xz)));
        }
        #endif
    } else
#endif
    {
        int id = 0;
        if (lodMaterial == DH_BLOCK_LEAVES) id = 10004;
        if (lodMaterial == DH_BLOCK_METAL) id = 10014;
        if (lodMaterial == DH_BLOCK_ILLUMINATED || lodMaterial == DH_BLOCK_LAVA) id = 10020;
        LightResult lit = computeWarfrontLighting(srgbToLinear(lodColor.rgb), lodViewPos, normal, worldNormal,
            playerPos, cameraPosition, lm, 1.0, id, false, sunPosition, shadowLightPosition, upPosition,
            rainStrength, wetness, nightVision, frameTimeCounter, vec3(1.0));
        color = lit.color;
    }
    // Keep the original border fog on the LOD itself, prior to any foreground VFX.
    float border = smoothstep(0.68, 0.995, length(playerPos.xz) / max(far, 1.0));
#ifndef WARFRONT_DH_TRANSLUCENT
    float groundDistRatio = length(playerPos.xz) / max(far, 1.0);
    bool cityHeight = bedrockLevel == 0 && (heightLimit == 320 || heightLimit == 1536);
    if (cityHeight && groundDistRatio > 0.75 && lodMaterial != DH_BLOCK_LEAVES
            && lodMaterial != DH_BLOCK_ILLUMINATED && lodMaterial != DH_BLOCK_LAVA) {
        float groundMatch = matchCityGroundBorder(color, horizon, playerPos + cameraPosition,
            dot(normal, normalize(upPosition)), groundDistRatio, tf, rainStrength);
        if (groundMatch > 0.0) {
            float viewUp = dot(viewDir, normalize(upPosition));
            float steep = smoothstep(78.0, 112.0, cameraPosition.y) * smoothstep(0.18, 0.58, -viewUp);
            float groundBorder = smoothstep(mix(0.68, 0.78, steep), 0.995, groundDistRatio);
            border = mix(border, groundBorder, groundMatch);
        }
    }
#endif
    if (water) horizon = coastalAirlight(horizon, tf, rainStrength, true);
    color = mix(color, horizon, border * warfrontBorderFogAlpha(tf, rainStrength));
    outColor0 = vec4(max(color, vec3(0.0)), alpha);
    outColor1 = vec4(octEncode(normal), 0.0, water ? lodWaterTag : lodSurfaceTag);
#ifdef WARFRONT_DH_TRANSLUCENT
    outVfxCoverage = vec4(0.0, 0.0, 0.0, alpha);
#endif
}
