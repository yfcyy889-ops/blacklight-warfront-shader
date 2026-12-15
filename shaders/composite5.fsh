#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex0;
uniform vec3 sunPosition;
uniform vec3 upPosition;
uniform float viewWidth;
uniform float viewHeight;

in vec2 texcoord;

// Half-res (0.5 x 0.5) Time-Aware Karis-Weighted HDR Bright-Pass Extraction (post-TAA colortex0 -> colortex2)
// Daytime threshold 2.45 prevents sunlit yellow tents/wood/concrete from EVER blooming;
// Pure midnight threshold 1.60 keeps police/ambulance/firetruck strobes, headlights, brake lights & explosions crystal clear!
/* RENDERTARGETS: 2 */
layout(location = 0) out vec4 outBloom;

vec3 extractBright(vec3 hdr, float threshold, float knee) {
    vec3 clamped = min(max(hdr, vec3(0.0)), vec3(8.5));
    float br = max(clamped.r, max(clamped.g, clamped.b));
    float soft = clamp(br - threshold + knee, 0.0, 2.0 * knee);
    soft = (soft * soft) / (4.0 * knee + 1e-5);
    float contrib = max(soft, br - threshold) / max(br, 1e-4);
    return clamped * max(contrib, 0.0);
}

void main() {
    #if BLOOM_QUALITY == 0
    outBloom = vec4(0.0);
    return;
    #endif

    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
    // Strict daytime protection (including low morning sun DayTime=32 where duskFactor is active!)
    float dayLightAmt = saturate(tf.dayFactor + tf.duskFactor * 0.55);
    float threshold = mix(1.60, 2.45, dayLightAmt);
    float knee = mix(0.20, 0.32, dayLightAmt);

    vec2 px = 1.0 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));

    #if BLOOM_QUALITY == 1
    vec3 c0 = extractBright(texture(colortex0, texcoord).rgb, threshold, knee);
    vec3 c1 = extractBright(texture(colortex0, clamp(texcoord + vec2( px.x * 1.0,  px.y * 1.0), vec2(0.001), vec2(0.999))).rgb, threshold, knee);
    vec3 c2 = extractBright(texture(colortex0, clamp(texcoord + vec2(-px.x * 1.0,  px.y * 1.0), vec2(0.001), vec2(0.999))).rgb, threshold, knee);
    vec3 c3 = extractBright(texture(colortex0, clamp(texcoord + vec2( px.x * 1.0, -px.y * 1.0), vec2(0.001), vec2(0.999))).rgb, threshold, knee);
    vec3 c4 = extractBright(texture(colortex0, clamp(texcoord + vec2(-px.x * 1.0, -px.y * 1.0), vec2(0.001), vec2(0.999))).rgb, threshold, knee);
    vec3 sum = c0 * 0.40 + (c1 + c2 + c3 + c4) * 0.15;
    outBloom = vec4(sum, 1.0);
    #else
    // Symmetric pixel-aligned 9-tap Jimenez Karis downsample (zero half-pixel phase shift!)
    vec2 offs[9] = vec2[9](
        vec2( 0.0,  0.0),
        vec2( 1.0,  0.0), vec2(-1.0,  0.0),
        vec2( 0.0,  1.0), vec2( 0.0, -1.0),
        vec2( 1.5,  1.5), vec2(-1.5,  1.5),
        vec2( 1.5, -1.5), vec2(-1.5, -1.5)
    );
    float baseW[9] = float[9](0.24, 0.12, 0.12, 0.12, 0.12, 0.07, 0.07, 0.07, 0.07);

    vec3 accum = vec3(0.0);
    float wSum = 0.0;
    for (int i = 0; i < 9; i++) {
        vec3 s = extractBright(texture(colortex0, clamp(texcoord + offs[i] * px, vec2(0.001), vec2(0.999))).rgb, threshold, knee);
        float kw = baseW[i] / (1.0 + luma(s));
        accum += s * kw;
        wSum += kw;
    }
    outBloom = vec4(accum / max(wSum, 1e-4), 1.0);
    #endif
}
