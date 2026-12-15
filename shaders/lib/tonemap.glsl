#ifndef BLACKLIGHT_TONEMAP_GLSL
#define BLACKLIGHT_TONEMAP_GLSL

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

// Blacklight Warfront Filmic ACES-inspired Tone Mapper (deep cinematic shadow toe + clean highlight rolloff <= 0.975)
vec3 warfrontTonemap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.036;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.138;
    vec3 mapped = clamp((x * (a * x + b)) / (x * (c * x + d) + e), vec3(0.0), vec3(1.0));
    return mapped * 0.975;
}

// 《Prototype》 Signature Cinematic Warfront Color Grading (3 selectable moods)
vec3 applyWarfrontGrade(vec3 sdrColor, TimeFactors tf, float rain) {
    float lum = luma(sdrColor);

    #if COLOR_GRADE_MODE == 0
    // Blacklight Prototype: cold steel-teal urban shadows, crisp bleached highlights, gritty Manhattan olive grass, punchy bio-crimson & amber warfire!
    vec3 shadowTint = mix(vec3(0.96, 0.99, 1.025), vec3(0.93, 0.99, 1.06), tf.dayFactor);
    vec3 highTint   = mix(vec3(1.03, 1.00, 0.96), vec3(1.05, 1.01, 0.89), tf.duskFactor);
    vec3 graded = sdrColor * mix(shadowTint, highTint, smoothstep(0.08, 0.72, lum));

    // Surgical 《Prototype》 urban foliage tone: pulls bright vanilla park-green grass toward gritty military olive-sage
    // Protects warm amber/sodium-lit night grass pools under streetlamps (03) from being pulled back to green!
    float warmPoolProtect = 1.0 - smoothstep(0.04, 0.18, graded.r - graded.b);
    float greenExcess = saturate((graded.g - max(graded.r, graded.b)) * 2.6) * mix(1.0, warmPoolProtect, tf.nightFactor);
    if (greenExcess > 0.01) {
        float gLum = luma(graded);
        vec3 oliveTarget = vec3(gLum * 0.88, gLum * 0.90, gLum * 0.72);
        graded = mix(graded, oliveTarget, greenExcess * mix(0.38, 0.56, tf.dayFactor));
    }

    // Selective 《Prototype》 crimson/amber accent lift (bio-tendrils, explosions, tracers pop against stark concrete!)
    float crimsonMask = saturate((graded.r - max(graded.g, graded.b)) * 2.6);
    float sat = mix(1.03, 0.92, rain * 0.55) + crimsonMask * 0.11;
    graded = mix(vec3(luma(graded)), graded, sat);

    // Taut filmic S-curve preserving deep tactical shadow readability while giving sunny concrete blockbuster punch
    graded = mix(graded, smoothstep(vec3(0.0), vec3(1.0), graded), mix(0.09, 0.17, tf.dayFactor));
    return saturate3(graded);

    #elif COLOR_GRADE_MODE == 1
    // Neutral Realistic: true-to-life natural urban balance
    vec3 graded = mix(vec3(lum), sdrColor, mix(1.02, 0.95, rain * 0.5));
    return saturate3(graded);

    #else
    // Red-Zone Apocalypse: desaturated high-contrast gritty warzone with piercing bio-crimson & furnace-amber accents
    vec3 shadowTint = vec3(0.89, 0.96, 1.05);
    vec3 highTint   = vec3(1.05, 1.00, 0.90);
    vec3 graded = sdrColor * mix(shadowTint, highTint, smoothstep(0.05, 0.75, lum));
    float fireMask = saturate((graded.r - graded.b) * 2.3);
    graded = mix(vec3(luma(graded)), graded, mix(0.82, 1.15, fireMask));
    graded = mix(graded, smoothstep(vec3(0.0), vec3(1.0), graded), 0.17);
    return saturate3(graded);
    #endif
}

// Lightweight AMD Contrast-Adaptive Sharpening (CAS) — 5-tap, exposure-matched, zero halos, boosts RTS & FLIR clarity
vec3 applyTacticalCAS(sampler2D colorTex, vec2 uv, vec2 texelSize, vec3 centerLinearExposed, float exposure, float strength) {
    if (strength <= 0.001) return centerLinearExposed;

    vec3 c = warfrontTonemap(centerLinearExposed);
    vec3 n = warfrontTonemap(texture(colorTex, uv + vec2(0.0,  texelSize.y)).rgb * exposure);
    vec3 s = warfrontTonemap(texture(colorTex, uv + vec2(0.0, -texelSize.y)).rgb * exposure);
    vec3 e = warfrontTonemap(texture(colorTex, uv + vec2( texelSize.x, 0.0)).rgb * exposure);
    vec3 w = warfrontTonemap(texture(colorTex, uv + vec2(-texelSize.x, 0.0)).rgb * exposure);

    vec3 mn = min(c, min(min(n, s), min(e, w)));
    vec3 mx = max(c, max(max(n, s), max(e, w)));
    vec3 amp = clamp(min(mn, 1.0 - mx) / max(mx, vec3(1e-4)), vec3(0.0), vec3(1.0));
    amp = sqrt(amp);

    vec3 weight = -amp * (0.14 * strength);
    // Keep dark wire against sky and bright HUD edges inside the local channel envelope.
    vec3 sharpSdr = clamp((c + (n + s + e + w) * weight) / (1.0 + 4.0 * weight), mn, mx);
    vec3 ratio = (sharpSdr + vec3(0.001)) / (c + vec3(0.001));
    return max(centerLinearExposed * clamp(ratio, vec3(0.75), vec3(1.30)), vec3(0.0));
}

#endif
