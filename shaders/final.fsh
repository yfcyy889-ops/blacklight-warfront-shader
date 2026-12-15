#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/tonemap.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;

uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 upPosition;
uniform float rainStrength;
uniform float viewWidth;
uniform float viewHeight;
uniform ivec2 eyeBrightnessSmooth;

in vec2 texcoord;

layout(location = 0) out vec4 fragColor;

void main() {
    vec2 texelSize = 1.0 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);

    // Subtle, flicker-free eye exposure adaptation (crisp concrete in day, atmospheric readable night)
    float skyEye = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    float indoorLift = mix(1.14, 1.00, smoothstep(0.15, 0.85, skyEye));
    float timeExposure = mix(1.06 * (0.88 + 0.12 * NIGHT_VISIBILITY), 0.94, tf.dayFactor);
    timeExposure = mix(timeExposure, 1.04, tf.duskFactor * 0.70);
    float exposure = timeExposure * indoorLift;

    vec3 hdrScene = max(texture(colortex0, texcoord).rgb, vec3(0.0)) * exposure;

    // Contrast-adaptive micro-sharpening BEFORE bloom add: sharpens RTS units, skylines & FLIR targets without haloing bloom
    vec3 camForward = -gbufferModelViewInverse[2].xyz;
    float rtsView = smoothstep(78.0, 108.0, cameraPosition.y) * smoothstep(0.22, 0.58, -camForward.y);
    float casStrength = TACTICAL_SHARPEN;
    if (casStrength > 0.0 && rtsView > 0.001) {
        float tag = texelFetch(colortex1, ivec2(gl_FragCoord.xy), 0).w;
        if (tag >= 0.955 && tag <= 0.975) {
            float midtone = smoothstep(0.025, 0.20, luma(hdrScene));
            casStrength = min(0.72, casStrength + 0.28 * rtsView * midtone);
        }
    }
    hdrScene = applyTacticalCAS(colortex0, texcoord, texelSize, hdrScene, exposure, casStrength);

    // Clean HDR Cinematic Bloom composite (0% daytime stall/concrete blowout, crisp vivid night emergency/fire bloom!)
    #if BLOOM_QUALITY > 0
    vec3 bloom = max(texture(colortex2, texcoord).rgb, vec3(0.0));
    float bloomWeight = mix(0.112, 0.078, tf.dayFactor) * (1.0 - 0.18 * tf.duskFactor);
    hdrScene += bloom * (bloomWeight * BLOOM_STRENGTH);
    #endif

    // Blacklight Warfront Filmic ACES Tone Mapping (highlight ceiling <= 0.975 for FLIR & HUD clarity)
    vec3 sdr = warfrontTonemap(hdrScene);

    // Cinema color grading (Warfront / Neutral / Gritty)
    sdr = applyWarfrontGrade(sdr, tf, rainStrength);

    // Optional subtle vignette (default 0.0 OFF for maximum combat & RTS peripheral vision)
    if (VIGNETTE_STRENGTH > 0.001) {
        vec2 centered = texcoord * 2.0 - 1.0;
        float vig = 1.0 - dot(centered, centered) * (0.28 * VIGNETTE_STRENGTH);
        sdr *= clamp(vig, 0.55, 1.0);
    }

    // Convert linear -> sRGB + 8-bit IGN dithering to eliminate sky gradient banding
    vec3 outSrgb = linearToSrgb(sdr);
    float dither = (ignNoise(gl_FragCoord.xy) - 0.5) / 255.0;
    outSrgb = saturate3(outSrgb + vec3(dither));

    fragColor = vec4(outSrgb, 1.0);
}
