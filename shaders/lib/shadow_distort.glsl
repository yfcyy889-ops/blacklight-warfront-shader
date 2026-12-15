#ifndef BLACKLIGHT_SHADOW_DISTORT_GLSL
#define BLACKLIGHT_SHADOW_DISTORT_GLSL

// Radial shadow map distortion: concentrates shadow texels cleanly around the player & nearby Futian blocks
// while compressing Z by 0.25 so 250m-tall Futian skyscrapers never clip out of the shadow depth range.
const float SHADOW_DISTORT_BIAS = 0.84;

vec3 distortShadowClip(vec3 clipPos) {
    float r = length(clipPos.xy);
    float distort = mix(1.0, r, SHADOW_DISTORT_BIAS);
    return vec3(clipPos.xy / max(distort, 0.0001), clipPos.z * 0.25);
}

// Compute shadow-space distortion derivative to adapt normal-offset bias cleanly across distance
float shadowDistortFactor(vec2 clipXY) {
    return mix(1.0, length(clipXY), SHADOW_DISTORT_BIAS);
}

#endif
