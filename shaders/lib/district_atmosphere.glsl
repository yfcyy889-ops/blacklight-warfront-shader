#ifndef BLACKLIGHT_DISTRICT_ATMOSPHERE_GLSL
#define BLACKLIGHT_DISTRICT_ATMOSPHERE_GLSL

#ifdef CRISIS_FOG_SYNC
uniform int blEcoValid;
uniform int blEcoZone;
uniform int blEcoStage;
uniform float blRedWeight;
#endif

float districtAtmosphereWeight() {
    #ifdef CRISIS_FOG_SYNC
    if (blEcoValid != 1 || blEcoZone != 2 || blEcoStage < 0) return 0.0;
    if (!(blRedWeight > 0.0 && blRedWeight <= 1.0)) return 0.0;
    return blRedWeight;
    #else
    return 0.0;
    #endif
}

// The ambient light already present illuminates the dust. A night sky stays dark.
vec3 districtAshColor(vec3 ambient, float amount) {
    #ifdef CRISIS_FOG_SYNC
    float stage = clamp(float(blEcoStage) * 0.25, 0.0, 1.0);
    float weight = districtAtmosphereWeight() * mix(0.74, 1.0, stage) * amount;
    vec3 grayRed = max(luma(ambient), 0.0) * vec3(1.53, 0.85, 0.82);
    return mix(ambient, grayRed, weight);
    #else
    return ambient;
    #endif
}
#endif
