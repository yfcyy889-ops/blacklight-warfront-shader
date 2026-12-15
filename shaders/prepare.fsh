#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/sky.glsl"

uniform sampler3D cloudNoise3DTex;
uniform sampler2D colortex9;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float thunderStrength;
uniform float frameTimeCounter;
uniform int frameCounter;

in vec2 texcoord;

// Half-resolution (0.5 x 0.5) Temporal Dual-Layer 3D Cumulonimbus + Cirrus Cloud Renderer
// Stores premultiplied (cloudCol * cloudAlpha, cloudAlpha) in persistent colortex9!
/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outCloudLayer;

void main() {
    #if SKY_CLOUDS < 2
    outCloudLayer = vec4(0.0);
    return;
    #else
    vec3 viewPos = screenToView(texcoord, 1.0, gbufferProjectionInverse);
    vec3 viewDir = normalize(viewPos);
    vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * viewDir);
    vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));

    vec3 vanillaFogLin = srgbToLinear(fogColor);
    vec4 currCloud = computeWarfrontCloudsOnly(
        cloudNoise3DTex,
        worldDir,
        cameraPosition,
        sunPosition,
        upPosition,
        sunDirWorld,
        rainStrength,
        thunderStrength,
        vanillaFogLin,
        frameTimeCounter,
        gl_FragCoord.xy,
        frameCounter
    );

    if (frameCounter < 2) {
        outCloudLayer = currCloud;
        return;
    }

    // Pure rotational reprojection to previous frame's sky/cloud UV (clouds live at optical infinity!)
    vec3 prevViewDir = mat3(gbufferPreviousModelView) * worldDir;
    vec4 prevClip = gbufferPreviousProjection * vec4(prevViewDir, 1.0);
    if (prevClip.w <= 0.001) {
        outCloudLayer = currCloud;
        return;
    }
    vec2 prevUv = (prevClip.xy / prevClip.w) * 0.5 + 0.5;
    if (prevUv.x < 0.004 || prevUv.x > 0.996 || prevUv.y < 0.004 || prevUv.y > 0.996) {
        outCloudLayer = currCloud;
        return;
    }

    vec4 prevCloud = max(texture(colortex9, prevUv), vec4(0.0));
    float uvVel = length(prevUv - texcoord);
    float velFade = 1.0 - smoothstep(0.005, 0.055, uvVel) * 0.75;
    float alphaDiff = abs(currCloud.a - prevCloud.a);
    float diffFade = 1.0 - smoothstep(0.08, 0.30, alphaDiff) * 0.75;
    // Adaptive thin-fringe convergence: crisp sculpted dense cores (0.36) + silky noise-free tapering wisps (0.68)!
    float edgeConv = mix(0.68, 0.36, smoothstep(0.04, 0.42, currCloud.a));
    float histW = clamp(edgeConv * velFade * diffFade, 0.0, 0.72);

    outCloudLayer = max(mix(currCloud, prevCloud, histW), vec4(0.0));
    #endif
}
