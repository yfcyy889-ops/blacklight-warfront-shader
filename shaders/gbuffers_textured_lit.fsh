#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform vec3 upPosition;
uniform float rainStrength;
uniform float nightVision;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;

/* RENDERTARGETS: 0,11 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outVfxCoverage;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    if (tex.a < 0.004) discard;

    vec3 colLin = srgbToLinear(tex.rgb);
    vec2 lm = normalizeLightmap(lmcoord);
    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);

    // Detect ALL vanilla rain-splash particles (both royal-blue droplets AND bright neutral-white splash pixels on wet roads!)
    // Matches delicate bright overcast silver-mist spray (zero cobalt dots, zero black soot speckles, zero pure-white squares!)
    float maxC = max(tex.r, max(tex.g, tex.b));
    float minC = min(tex.r, min(tex.g, tex.b));
    float chroma = maxC - minC;
    bool isBlueRainSplash  = (rainStrength > 0.05) && (tex.b > tex.r * 1.14) && (tex.b > tex.g * 1.04);
    bool isWhiteRainSplash = (rainStrength > 0.25) && (chroma < 0.14) && (maxC > 0.52) && (lm.y > 0.72);
    bool isRainSplash = isBlueRainSplash || isWhiteRainSplash;
    if (isRainSplash) {
        vec3 mistCol = mix(vec3(0.08, 0.11, 0.16), vec3(0.30, 0.34, 0.39), tf.dayFactor);
        colLin = mix(colLin, mistCol, saturate(rainStrength * 1.25));
    }

    // Emissive particles (explosions, sparks, crimson spores, flames) keep bright HDR punch at night;
    // avoid over-boosting non-emissive daytime dust/confetti/break particles!
    bool isFireOrSpore = (tex.r > tex.g * 1.55 && tex.r > tex.b * 3.2 && maxC > 0.72);
    bool isBlueSpark   = (tex.b > tex.r * 1.85 && tex.b > tex.g * 1.25 && maxC > 0.72);
    bool brightParticle = !isRainSplash && (
        (tf.nightFactor > 0.25 && ((lm.x > 0.88 && maxC > 0.55) || (chroma > 0.35 && maxC > 0.78))) ||
        isFireOrSpore || isBlueSpark
    );

    vec3 skyLight = mix(vec3(0.09, 0.14, 0.23) * NIGHT_VISIBILITY, vec3(0.95, 0.96, 1.0), tf.dayFactor);
    skyLight = mix(skyLight, vec3(1.10, 0.68, 0.42), tf.duskFactor * 0.75);
    skyLight = mix(skyLight, mix(vec3(0.08, 0.11, 0.16), vec3(0.65, 0.68, 0.74), tf.dayFactor), rainStrength * 0.55);

    vec3 blockLight = vec3(1.15, 0.72, 0.38) * pow(lm.x, 1.8) * (1.35 * (1.0 - tf.dayFactor * 0.65 * lm.y));
    vec3 light = skyLight * pow(lm.y, 1.2) + blockLight + vec3(0.05) + vec3(0.4) * nightVision;

    float partFloor = mix(1.05, 1.80, tf.nightFactor);
    vec3 finalCol = brightParticle ? max(colLin * light, colLin * partFloor) : (colLin * light);
    float outAlpha = isRainSplash ? (tex.a * mix(1.0, 0.14, rainStrength)) : tex.a;
    outColor0 = vec4(finalCol, outAlpha);
    outVfxCoverage = vec4(0.0, 0.0, 0.0, outColor0.a);
}
