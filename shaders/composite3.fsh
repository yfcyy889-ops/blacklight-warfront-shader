#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex6;
uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
#include "/lib/dh_material.glsl"
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
uniform mat4 dhPreviousProjection;
#endif

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

in vec2 texcoord;

// Velocity-Aware Anti-Ghosting Temporal Anti-Aliasing (YCoCg Variance Clipping + Combat Tracer/Entity Guard)
// Converges skyline edges, 3D Perlin-Worley clouds & PCSS penumbras into film-grade silk with ZERO tracer ghosting!
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outTaa;

// 5-Tap Fast Catmull-Rom Bicubic History Filter (Jimenez / Karis):
// Eliminates TAA bilinear softening on drifting 3D cumulus clouds, cirrus fibers & distant skyscrapers!
vec4 sampleHistoryCatmullRom(sampler2D tex, vec2 uv, vec2 texSize) {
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

    vec4 res = vec4(0.0);
    res += texture(tex, vec2(tc12.x, tc0.y))  * (w12.x * w0.y);
    res += texture(tex, vec2(tc0.x,  tc12.y)) * (w0.x  * w12.y);
    res += texture(tex, vec2(tc12.x, tc12.y)) * (w12.x * w12.y);
    res += texture(tex, vec2(tc3.x,  tc12.y)) * (w3.x  * w12.y);
    res += texture(tex, vec2(tc12.x, tc3.y))  * (w12.x * w3.y);
    float wNorm = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    return max(res / max(wNorm, 1e-4), vec4(0.0));
}

float maxChannel(vec3 c) {
    return max(c.r, max(c.g, c.b));
}

vec3 compressTaaHdr(vec3 c) {
    return c / (1.0 + maxChannel(c));
}

vec3 decompressTaaHdr(vec3 c) {
    return c / max(1.0 - min(maxChannel(c), 0.995), 0.005);
}

void main() {
    vec3 currCol = max(texture(colortex0, texcoord).rgb, vec3(0.0));

    #ifndef TAA_ENABLED
    outTaa = vec4(currCol, 1.0);
    return;
    #else
    if (frameCounter < 2) {
        outTaa = vec4(currCol, 1.0);
        return;
    }

    vec2 px = 1.0 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));

    // Closest-depth 3x3 dilation improves silhouette edge velocity accuracy on skyscrapers & lamp posts
    float centerDepth = texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r;
    float materialTag = texelFetch(colortex1, ivec2(gl_FragCoord.xy), 0).w;
    bool isHordeOrTexturedVfx = materialTag > 0.935 && materialTag < 0.955;
    bool isSky = centerDepth >= 0.9999 && materialTag < 0.001;
    bool isHandSurf = !isSky && materialTag > 0.975;
    bool isEntitySurf = !isSky && materialTag >= 0.955 && !isHandSurf;
    if (isHandSurf) {
        outTaa = vec4(currCol, 1.0);
        return;
    }
    float minDepth = centerDepth;
    vec2 bestUv = texcoord;
    for (int ox = -1; ox <= 1; ox++) {
        for (int oy = -1; oy <= 1; oy++) {
            if (ox == 0 && oy == 0) continue;
            vec2 sUv = clamp(texcoord + vec2(float(ox), float(oy)) * px, vec2(0.001), vec2(0.999));
            float sd = texture(depthtex0, sUv).r;
            if (sd < minDepth) {
                minDepth = sd;
                bestUv = sUv;
            }
        }
    }

    // Only borrow the nearest pixel's motion, never its absolute history coordinate.
    // The accumulated image stays on the output grid while the geometry samples jitter.
    vec2 motionUv = isSky ? texcoord : bestUv;
    #ifdef DISTANT_HORIZONS
    float lodDepth = 1.0;
    if (centerDepth == 1.0 && isLodTag(materialTag))
        lodDepth = texelFetch(dhDepthTex0, ivec2(gl_FragCoord.xy), 0).r;
    bool useLodDepth = lodDepth < 1.0;
    if (useLodDepth) motionUv = texcoord;
    #endif
    vec2 rayUv = motionUv;
    if (!isSky) rayUv -= 0.5 * getTaaClipJitter(frameCounter, viewWidth, viewHeight);
    vec3 viewPos = screenToView(rayUv, isSky ? 1.0 : minDepth, gbufferProjectionInverse);
    #ifdef DISTANT_HORIZONS
    if (useLodDepth) viewPos = screenToView(rayUv, lodDepth, dhProjectionInverse);
    #endif
    float viewDist = length(viewPos);
    vec3 worldDir = mat3(gbufferModelViewInverse) * (viewPos / max(viewDist, 1e-5));
    vec4 prevClip;
    if (isSky) {
        prevClip = gbufferPreviousProjection * vec4(mat3(gbufferPreviousModelView) * worldDir, 0.0);
    } else {
        // The horde writes its material tag even when OpenGL clamps its depth to the far plane.
        vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
        vec3 prevPlayerPos = playerPos + (cameraPosition - previousCameraPosition);
        vec4 prevView = gbufferPreviousModelView * vec4(prevPlayerPos, 1.0);
        #ifdef DISTANT_HORIZONS
        prevClip = useLodDepth ? dhPreviousProjection * prevView : gbufferPreviousProjection * prevView;
        #else
        prevClip = gbufferPreviousProjection * gbufferPreviousModelView * vec4(prevPlayerPos, 1.0);
        #endif
    }
    if (prevClip.w <= 0.001) {
        outTaa = vec4(currCol, 1.0);
        return;
    }
    vec2 projectedUv = prevClip.xy / prevClip.w * 0.5 + 0.5;
    vec2 prevUv = texcoord + (projectedUv - rayUv);

    if (prevUv.x < 0.002 || prevUv.x > 0.998 || prevUv.y < 0.002 || prevUv.y > 0.998) {
        outTaa = vec4(currCol, 1.0);
        return;
    }

    // Use Catmull-Rom sharpening on crisp world geometry; clean bilinear on sky prevents negative-lobe cyan cloud-edge overshoot!
    vec4 prevSample = isSky
        ? texture(colortex6, prevUv)
        : sampleHistoryCatmullRom(colortex6, prevUv, vec2(max(viewWidth, 1.0), max(viewHeight, 1.0)));
    if (prevSample.a < 0.5) {
        outTaa = vec4(currCol, 1.0);
        return;
    }

    // 3x3 Neighborhood YCoCg Variance Clipping (Salvi 2016) in maxC reversible HDR space (zero saturated red/blue blowup!)
    vec3 m1 = vec3(0.0);
    vec3 m2 = vec3(0.0);
    for (int ox = -1; ox <= 1; ox++) {
        for (int oy = -1; oy <= 1; oy++) {
            vec2 sUv = clamp(texcoord + vec2(float(ox), float(oy)) * px, vec2(0.001), vec2(0.999));
            vec3 sRgb = max(texture(colortex0, sUv).rgb, vec3(0.0));
            vec3 sComp = compressTaaHdr(sRgb);
            vec3 sY = rgbToYCoCg(sComp);
            m1 += sY;
            m2 += sY * sY;
        }
    }
    vec3 meanY = m1 / 9.0;
    vec3 stdY  = sqrt(max(m2 / 9.0 - meanY * meanY, vec3(0.0)));
    float currLum = luma(currCol);
    float farMask = smoothstep(42.0, 125.0, viewDist);
    float darkMicroShimmer = farMask * smoothstep(0.015, 0.095, stdY.x)
                           * (1.0 - smoothstep(0.18, 0.55, currLum));
    float stabilize = isSky ? 0.0 : max(float(isHordeOrTexturedVfx) * farMask, darkMicroShimmer);
    float gamma = isSky ? 1.12 : mix(1.15, 2.05, stabilize);

    vec3 currComp = compressTaaHdr(currCol);
    vec3 prevComp = compressTaaHdr(max(prevSample.rgb, vec3(0.0)));
    // Intersect the history-to-mean segment with the variance box. Independent
    // channel clipping can invent out-of-gamut colors around red and blue lights.
    vec3 deltaY = rgbToYCoCg(prevComp) - meanY;
    vec3 normalizedDelta = abs(deltaY) / max(stdY * gamma, vec3(0.00001));
    vec3 prevClampedComp = yCoCgToRgb(meanY + deltaY / max(1.0, maxChannel(normalizedDelta)));

    float rtsView = smoothstep(76.0, 104.0, cameraPosition.y) * smoothstep(0.20, 0.55, -worldDir.y);
    float clearEdge = smoothstep(0.015, 0.095, stdY.x) * smoothstep(0.075, 0.33, maxChannel(currCol));
    float baseHist = mix(0.84, mix(0.50, 0.30, clearEdge), rtsView);
    if (isSky) {
        baseHist = 0.42;
    } else if (isEntitySurf) {
        // Nearby units move independently of the camera. Allow modest integration for distant soldiers.
        baseHist = mix(baseHist * 0.22, min(baseHist, 0.59), smoothstep(75.0, 150.0, viewDist));
    } else {
        float stableHist = mix(0.62, 0.78, farMask);
        baseHist = isHordeOrTexturedVfx ? stableHist : mix(baseHist, stableHist, stabilize);
    }
    float pixelVel = length((prevUv - texcoord) / px);
    float velFade = 1.0 - smoothstep(0.75, 14.0, pixelVel);
    float hotVfxGuard = isSky ? 1.0 : 1.0 - smoothstep(1.25, 2.60, maxChannel(currCol));
    float histWeight = baseHist * velFade * hotVfxGuard;

    vec3 blendedComp = mix(currComp, prevClampedComp, clamp(histWeight, 0.0, 0.90));
    vec3 finalHdr = decompressTaaHdr(blendedComp);

    outTaa = vec4(max(finalHdr, vec3(0.0)), 1.0);
    #endif
}
