#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/sky.glsl"

uniform sampler2D colortex9;

uniform float viewWidth;
uniform float viewHeight;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float thunderStrength;
uniform float frameTimeCounter;
uniform int frameCounter;
uniform int renderStage;

in vec4 starData;

/* RENDERTARGETS: 0,1 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;

// Crisp 5-tap Catmull-Rom bicubic upsample for 0.75x colortex9 premultiplied clouds (clamped >= 0 -> zero cyan/dark fringe!)
vec4 sampleCloudBicubic(sampler2D tex, vec2 uv, vec2 texSize) {
    vec2 samplePos = uv * texSize;
    vec2 texPos1 = floor(samplePos - 0.5) + 0.5;
    vec2 f = samplePos - texPos1;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w3 = f * f * (-0.5 + 0.5 * f);

    vec2 w12 = w1 + w2;
    vec2 offset12 = w2 / max(w12, vec2(1e-5));

    vec2 tc0  = clamp((texPos1 - 1.0) / texSize, vec2(0.001), vec2(0.999));
    vec2 tc3  = clamp((texPos1 + 2.0) / texSize, vec2(0.001), vec2(0.999));
    vec2 tc12 = clamp((texPos1 + offset12) / texSize, vec2(0.001), vec2(0.999));

    vec4 s0 = texture(tex, vec2(tc12.x, tc0.y));
    vec4 s1 = texture(tex, vec2(tc0.x,  tc12.y));
    vec4 s2 = texture(tex, vec2(tc12.x, tc12.y));
    vec4 s3 = texture(tex, vec2(tc3.x,  tc12.y));
    vec4 s4 = texture(tex, vec2(tc12.x, tc3.y));

    vec4 res = s0 * (w12.x * w0.y) + s1 * (w0.x * w12.y) + s2 * (w12.x * w12.y) + s3 * (w3.x * w12.y) + s4 * (w12.x * w3.y);
    float wNorm = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    vec4 mn = min(min(min(s0, s1), min(s2, s3)), s4);
    vec4 mx = max(max(max(s0, s1), max(s2, s3)), s4);
    return clamp(res / max(wNorm, 1e-4), max(mn, vec4(0.0)), max(mx, vec4(0.0)));
}

void main() {
    #ifdef MC_RENDER_STAGE_STARS
    if (renderStage == MC_RENDER_STAGE_STARS) {
        discard;
    }
    #else
    if (starData.a > 0.5 && starData.r > 0.05 && starData.r < 0.99) {
        discard;
    }
    #endif

    vec2 uv = gl_FragCoord.xy / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec3 viewPos = screenToView(uv, 1.0, gbufferProjectionInverse);
    vec3 viewDir = normalize(viewPos);
    vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * viewDir);
    vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));

    vec3 vanillaFogLin = srgbToLinear(fogColor);
    #if SKY_CLOUDS >= 2
    vec3 sky = computeWarfrontSkyFull(
        viewDir,
        worldDir,
        cameraPosition,
        sunPosition,
        moonPosition,
        upPosition,
        sunDirWorld,
        rainStrength,
        thunderStrength,
        vanillaFogLin,
        frameTimeCounter,
        gl_FragCoord.xy,
        frameCounter,
        false,
        true
    );
    // Full-res 720m ice-crystal cirrus behind lower 3D cumulonimbus (razor-sharp filaments!)
    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
    sky = compositeHighCirrus(sky, worldDir, cameraPosition, sunDirWorld, tf, rainStrength, frameTimeCounter);

    // Composite 0.75x temporal premultiplied 3D Cumulonimbus via clamped Catmull-Rom bicubic (0% blur, 0% halos!)
    vec2 cloudRes = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0)) * 0.75;
    vec4 cloudLayer = sampleCloudBicubic(colortex9, uv, cloudRes);
    sky = sky * saturate(1.0 - cloudLayer.a) + cloudLayer.rgb;
    if (tf.duskFactor > 0.02) {
        float minRB = min(sky.r, sky.b);
        sky.g = max(sky.g, minRB * 1.07);
    }
    #else
    vec3 sky = computeWarfrontSkyFull(
        viewDir,
        worldDir,
        cameraPosition,
        sunPosition,
        moonPosition,
        upPosition,
        sunDirWorld,
        rainStrength,
        thunderStrength,
        vanillaFogLin,
        frameTimeCounter,
        gl_FragCoord.xy,
        frameCounter,
        true,
        true
    );
    #endif

    outColor0 = vec4(max(sky, vec3(0.0)), 1.0);
    outColor1 = vec4(0.0, 0.0, 0.0, 0.0);
}
