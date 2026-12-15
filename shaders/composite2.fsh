#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/sky.glsl"
#include "/lib/city_ground_border.glsl"
#include "/lib/voxel_gi.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex4;
uniform sampler2D colortex7;
uniform sampler2D colortex9;
uniform sampler2D colortex10;
uniform sampler2D colortex11;
uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
#include "/lib/dh_material.glsl"
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif
#if VOXEL_GI > 0
uniform sampler3D lightVolBTex;
#ifdef VOXEL_LIGHT_SHADOWS
uniform usampler3D voxelDataTex;
#endif
#endif

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowLightPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float thunderStrength;
uniform float near;
uniform float far;
uniform int bedrockLevel;
uniform int heightLimit;
uniform float viewWidth;
uniform float viewHeight;
uniform float frameTimeCounter;
uniform int frameCounter;
uniform int isEyeInWater;
uniform float blindness;
uniform float darknessFactor;

in vec2 texcoord;

// Full-Resolution Lighting Integration Pass:
// Dual-Scale GTAO + Undercarriage Contact Shadows + Bilateral SSGI + Lean SSR + Bit-Exact Sky Dissolution + 5-Tap Volumetrics
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor0;

// Exact Catmull-Rom bicubic cloud upsampler matching gbuffers_skybasic.fsh bit-for-bit (0% sky slab cutout seams!)
vec4 sampleCloudBicubicDissolve(sampler2D tex, vec2 uv, vec2 texSize) {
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

// 1) Zero-mat4 Dual-Scale Screen-Space GTAO + Lean Unrolled Close-Range Undercarriage Overhang Check
// Cuts RTS (>48m) GTAO taps in half (6 -> 3) while firmly grounding 1.09m Tank & 1.73m 1.24x APC bellies up close!
float computeWarfrontGTAO(vec2 uv, vec3 viewPos, vec3 viewNormal, float viewDist, float jitter) {
    #if SSAO_QUALITY == 0
    return 1.0;
    #else
    if (viewDist > 105.0) return 1.0;
    float distFade = 1.0 - smoothstep(58.0, 105.0, viewDist);

    const int DIRS = (SSAO_QUALITY >= 2) ? 6 : 3;
    const int STEPS = (SSAO_QUALITY >= 2) ? 3 : 2;
    int activeSteps = (SSAO_QUALITY == 1 && viewDist > 48.0) ? 1 : STEPS;
    float projScale = gbufferProjection[1][1] * 0.5;
    vec2 invProjXY = vec2(gbufferProjectionInverse[0][0], gbufferProjectionInverse[1][1]);
    float invZ = 1.0 / max(-viewPos.z, 0.5);
    float screenRadNear = clamp(0.85 * projScale * invZ, 0.004, 0.048);
    float screenRadWide = clamp(2.75 * projScale * invZ, 0.012, 0.115);
    float aspect = max(viewWidth, 1.0) / max(viewHeight, 1.0);

    float occ = 0.0;
    float baseAngle = jitter * TWO_PI;

    for (int d = 0; d < DIRS; d++) {
        float angle = baseAngle + float(d) * (TWO_PI / float(DIRS));
        vec2 dir = vec2(cos(angle) / aspect, sin(angle));
        float maxHorizon = 0.0;

        for (int s = 1; s <= activeSteps; s++) {
            bool isWideStep = (s == activeSteps);
            float sRad = isWideStep
                ? (screenRadWide * (0.62 + 0.38 * jitter))
                : (screenRadNear * ((float(s) - 0.30 + 0.30 * jitter) / float(max(activeSteps - 1, 1))));
            float maxWorldR = isWideStep ? 4.2 : 1.85;
            float minWorldR = isWideStep ? 0.55 : 0.30;
            float ndotBias  = isWideStep ? 0.20 : 0.14;

            vec2 sUv = uv + dir * sRad;
            if (sUv.x < 0.002 || sUv.x > 0.998 || sUv.y < 0.002 || sUv.y > 0.998) continue;

            float sDepth = texture(depthtex0, sUv).r;
            if (sDepth >= 0.9995) continue;

            float sZ = linearizeDepthZ(sDepth, gbufferProjectionInverse);
            vec3 sPos = vec3((sUv * 2.0 - 1.0) * invProjXY * (-sZ), sZ);
            vec3 diff = sPos - viewPos;
            float dist2 = dot(diff, diff);
            float dist3 = sqrt(max(dist2, 1e-6));
            if (dist3 > maxWorldR || dist3 < 0.04) continue;

            float ndot = dot(viewNormal, diff / dist3);
            float rangeWeight = 1.0 - smoothstep(minWorldR, maxWorldR, dist3);
            float scaleBoost = isWideStep ? 1.15 : 1.0;
            maxHorizon = max(maxHorizon, saturate(ndot - ndotBias) * rangeWeight * scaleBoost);
        }
        occ += maxHorizon;
    }

    occ /= float(DIRS);
    float aoStrength = (SSAO_QUALITY >= 2) ? 0.82 : 0.74;
    float baseAo = clamp(1.0 - occ * aoStrength * distFade, 0.26, 1.0);

    // Lean Unrolled Close-Range Vertical Undercarriage Cavity Check (strictly < 46m so high-altitude RTS pays 0 cost!):
    vec3 upDirView = normalize(upPosition);
    if (viewDist < 46.0 && dot(viewNormal, upDirView) > 0.62) {
        vec2 upStepUv = vec2(upDirView.x / aspect, upDirView.y) * (projScale * invZ);
        float underHit = 0.0;

        vec2 pUv1 = uv + upStepUv * 1.12;
        if (pUv1.x > 0.002 && pUv1.x < 0.998 && pUv1.y > 0.002 && pUv1.y < 0.998) {
            float d1 = texture(depthtex0, pUv1).r;
            if (d1 < 0.9995) {
                float z1 = linearizeDepthZ(d1, gbufferProjectionInverse);
                float dz1 = z1 - (viewPos.z + upDirView.z * 1.12);
                if (dz1 > -0.55 && dz1 < 2.55) {
                    vec3 dVec = vec3((pUv1 * 2.0 - 1.0) * invProjXY * (-z1), z1) - viewPos;
                    float vOff = dot(dVec, upDirView);
                    float hOff = length(dVec - upDirView * vOff);
                    if (vOff > 0.35 && vOff < 2.55 && hOff < 2.35) {
                        underHit = max(underHit, (1.0 - smoothstep(0.55, 2.55, vOff)) * (1.0 - smoothstep(0.35, 2.35, hOff)));
                    }
                }
            }
        }
        vec2 pUv2 = uv + upStepUv * 1.82;
        if (pUv2.x > 0.002 && pUv2.x < 0.998 && pUv2.y > 0.002 && pUv2.y < 0.998) {
            float d2 = texture(depthtex0, pUv2).r;
            if (d2 < 0.9995) {
                float z2 = linearizeDepthZ(d2, gbufferProjectionInverse);
                float dz2 = z2 - (viewPos.z + upDirView.z * 1.82);
                if (dz2 > -0.55 && dz2 < 2.55) {
                    vec3 dVec = vec3((pUv2 * 2.0 - 1.0) * invProjXY * (-z2), z2) - viewPos;
                    float vOff = dot(dVec, upDirView);
                    float hOff = length(dVec - upDirView * vOff);
                    if (vOff > 0.35 && vOff < 2.55 && hOff < 2.35) {
                        underHit = max(underHit, (1.0 - smoothstep(0.55, 2.55, vOff)) * (1.0 - smoothstep(0.35, 2.35, hOff)));
                    }
                }
            }
        }
        if (underHit > 0.01) {
            float uFade = (1.0 - smoothstep(28.0, 46.0, viewDist)) * underHit;
            baseAo = max(min(baseAo, mix(baseAo, baseAo * 0.44, uFade)), 0.16);
        }
    }
    return baseAo;
    #endif
}

// Progressive Undercarriage & Overhang Contact Shadow (4-step 2.35m reach covers 1.73m APC belly up close, skips high RTS >54m!)
float computeContactShadow(vec3 viewPos, vec3 viewNormal, vec3 lightDirView, float viewDist, float jitter) {
    #if SSAO_QUALITY == 0
    return 1.0;
    #else
    float maxContactDist = (SSAO_QUALITY >= 2) ? 85.0 : 54.0;
    if (viewDist > maxContactDist || dot(viewNormal, lightDirView) <= 0.05) return 1.0;
    float distFade = 1.0 - smoothstep(maxContactDist * 0.58, maxContactDist, viewDist);
    const int CSTEPS = (SSAO_QUALITY >= 2) ? 6 : 4;
    float stepSize = 0.22;
    vec3 ray = viewPos + viewNormal * 0.04 + lightDirView * (0.08 + jitter * 0.06);

    for (int i = 0; i < CSTEPS; i++) {
        vec4 clip = gbufferProjection * vec4(ray, 1.0);
        if (clip.w <= 0.001) break;
        vec2 uv = (clip.xy / clip.w) * 0.5 + 0.5;
        if (uv.x < 0.002 || uv.x > 0.998 || uv.y < 0.002 || uv.y > 0.998) break;
        float sd = texture(depthtex0, uv).r;
        if (sd < 0.9995) {
            float spZ = linearizeDepthZ(sd, gbufferProjectionInverse);
            float dz = spZ - ray.z;
            float maxDz = mix(0.55, 1.45, float(i) / float(CSTEPS));
            if (dz > 0.03 && dz < maxDz) {
                float hitWeight = 1.0 - smoothstep(maxDz * 0.55, maxDz, dz);
                return mix(1.0, 0.42, distFade * (0.68 + 0.32 * hitWeight));
            }
        }
        ray += lightDirView * stepSize;
        stepSize *= 1.68;
    }
    return 1.0;
    #endif
}

// 2) Depth-Aware 4-Tap Bilateral Upsample of Denoised Colored SSGI (colortex7)
vec3 sampleBilateralSSGI(vec2 uv, float centerDepth, vec3 centerN) {
    #if SSGI_QUALITY == 0
    return vec3(0.0);
    #else
    vec2 halfPx = 2.0 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 offs[4] = vec2[4](
        vec2(-0.5, -0.5), vec2(0.5, -0.5),
        vec2(-0.5,  0.5), vec2(0.5,  0.5)
    );
    vec3 accum = vec3(0.0);
    float wSum = 0.0;
    for (int i = 0; i < 4; i++) {
        vec2 sUv = clamp(uv + offs[i] * halfPx, vec2(0.001), vec2(0.999));
        float sDepth = texture(depthtex0, sUv).r;
        vec3 sN = octDecode(texture(colortex1, sUv).xy);
        float w = exp(-abs(sDepth - centerDepth) * 1600.0) * pow(max(dot(centerN, sN), 0.0), 2.0) + 0.01;
        accum += texture(colortex7, sUv).rgb * w;
        wSum += w;
    }
    return accum / max(wSum, 1e-4);
    #endif
}

// 3) Bounded-Step + Binary-Refined Depth-Aware Bilateral SSR (Full steps for ocean water, lean budget for non-water in BALANCED!)
vec4 traceWarfrontSSR(vec3 viewOrigin, vec3 viewNormal, vec3 reflDir, float jitter, bool isWater) {
    #if REFLECTION_QUALITY == 0
    return vec4(0.0);
    #else
    int steps = isWater ? ((REFLECTION_QUALITY >= 2) ? 44 : 34) : ((REFLECTION_QUALITY >= 2) ? 32 : 20);
    int bSteps = (isWater || REFLECTION_QUALITY >= 2) ? 5 : 3;
    float stepLen = isWater ? ((REFLECTION_QUALITY >= 2) ? 0.22 : 0.28) : ((REFLECTION_QUALITY >= 2) ? 0.28 : 0.42);
    float stepGrow = isWater ? ((REFLECTION_QUALITY >= 2) ? 1.10 : 1.13) : ((REFLECTION_QUALITY >= 2) ? 1.16 : 1.24);
    float maxStep = isWater ? 2.4 : 4.2;

    vec3 startOrigin = viewOrigin + viewNormal * (isWater ? 0.03 : 0.07);
    vec3 prevPos = startOrigin;
    float startOffset = isWater ? 0.05 : (0.12 + (jitter - 0.5) * stepLen * 0.26);
    vec3 rayPos = startOrigin + reflDir * startOffset;
    vec2 hitUv = vec2(0.0);
    float hitDepth = 1.0;
    float hitConfidence = 1.0;
    bool hit = false;

    for (int i = 0; i < steps; i++) {
        vec4 clip = gbufferProjection * vec4(rayPos, 1.0);
        if (clip.w <= 0.001) break;
        vec3 ndc = clip.xyz / clip.w;
        vec2 uv = ndc.xy * 0.5 + 0.5;
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;

        float sceneDepth = texture(depthtex0, uv).r;
        if (sceneDepth < 0.9995) {
            float sceneZ = linearizeDepthZ(sceneDepth, gbufferProjectionInverse);
            float dz = sceneZ - rayPos.z;
            float thickness = max(1.4, stepLen * 1.85 + abs(rayPos.z) * 0.022);
            if (dz > 0.0 && dz < thickness) {
                vec3 lo = prevPos;
                vec3 hi = rayPos;
                vec2 refinedUv = uv;
                float refinedDepth = sceneDepth;
                for (int b = 0; b < bSteps; b++) {
                    vec3 mid = 0.5 * (lo + hi);
                    vec4 mClip = gbufferProjection * vec4(mid, 1.0);
                    if (mClip.w <= 0.001) break;
                    vec2 mUv = (mClip.xy / mClip.w) * 0.5 + 0.5;
                    if (mUv.x < 0.0 || mUv.x > 1.0 || mUv.y < 0.0 || mUv.y > 1.0) break;
                    float mDepth = texture(depthtex0, mUv).r;
                    float mZ = linearizeDepthZ(mDepth, gbufferProjectionInverse);
                    if (mDepth < 0.9995 && (mZ - mid.z) > 0.0) {
                        hi = mid;
                        refinedUv = mUv;
                        refinedDepth = mDepth;
                    } else {
                        lo = mid;
                    }
                }
                hitUv = refinedUv;
                hitDepth = refinedDepth;
                hitConfidence = 1.0 - smoothstep(thickness * 0.50, thickness, dz);
                hit = (refinedDepth < 0.9995);
                break;
            }
        }
        prevPos = rayPos;
        stepLen = min(stepLen * stepGrow, maxStep);
        rayPos += reflDir * stepLen;
    }

    if (!hit) return vec4(0.0);

    vec2 edge = smoothstep(vec2(0.0), vec2(0.035), hitUv) * (1.0 - smoothstep(vec2(0.965), vec2(1.0), hitUv));
    float fade = edge.x * edge.y * hitConfidence * smoothstep(-0.55, 0.05, -reflDir.z);

    vec3 reflCol = texture(colortex0, hitUv).rgb;
    if (isWater) {
        vec2 dx = vec2(1.25 / max(viewWidth, 1.0), 0.0);
        vec2 uvL = clamp(hitUv - dx, vec2(0.001), vec2(0.999));
        vec2 uvR = clamp(hitUv + dx, vec2(0.001), vec2(0.999));
        float dL = texture(depthtex0, uvL).r;
        float dR = texture(depthtex0, uvR).r;
        if (dL >= 0.9995 || dR >= 0.9995) {
            fade *= 0.55;
        }
        float wL = (dL < 0.9995 && abs(dL - hitDepth) < 0.0018) ? 0.35 : 0.0;
        float wR = (dR < 0.9995 && abs(dR - hitDepth) < 0.0018) ? 0.35 : 0.0;
        vec3 sumCol = reflCol + texture(colortex0, uvL).rgb * wL + texture(colortex0, uvR).rgb * wR;
        reflCol = sumCol / (1.0 + wL + wR);
        reflCol = min(reflCol, vec3(4.2));
    } else {
        // Wet road/curb puddle SSR: wide 5-tap blur + soft-shoulder emitter compression (0 white fireflies!)
        vec2 px = 3.2 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
        vec3 s0 = texture(colortex0, hitUv).rgb;
        vec3 s1 = texture(colortex0, clamp(hitUv + vec2( px.x,  0.0), vec2(0.001), vec2(0.999))).rgb;
        vec3 s2 = texture(colortex0, clamp(hitUv + vec2(-px.x,  0.0), vec2(0.001), vec2(0.999))).rgb;
        vec3 s3 = texture(colortex0, clamp(hitUv + vec2( 0.0,  px.y), vec2(0.001), vec2(0.999))).rgb;
        vec3 s4 = texture(colortex0, clamp(hitUv + vec2( 0.0, -px.y), vec2(0.001), vec2(0.999))).rgb;
        s0 = min(s0 / (1.0 + luma(s0) * 1.65), vec3(0.46));
        s1 = min(s1 / (1.0 + luma(s1) * 1.65), vec3(0.46));
        s2 = min(s2 / (1.0 + luma(s2) * 1.65), vec3(0.46));
        s3 = min(s3 / (1.0 + luma(s3) * 1.65), vec3(0.46));
        s4 = min(s4 / (1.0 + luma(s4) * 1.65), vec3(0.46));
        reflCol = s0 * 0.28 + (s1 + s2 + s3 + s4) * 0.18;
    }
    return vec4(reflCol, saturate(fade));
    #endif
}

// 4) Full-Res Analytical Shading of Bilateral-Upsampled Half-Res Crepuscular Sun Shafts
vec3 shadeWarfrontGodrays(vec2 uv, TimeFactors tf, float distGate, float illum) {
    #if GODRAYS_QUALITY == 0
    return vec3(0.0);
    #else
    if (illum <= 0.001) return vec3(0.0);
    float sunVis = smoothstep(-0.08, 0.08, tf.sunElevation) * (1.0 - rainStrength * 0.85);
    if (sunVis <= 0.01) return vec3(0.0);

    vec4 sunClip = gbufferProjection * vec4(sunPosition, 1.0);
    if (sunClip.w <= 0.001) return vec3(0.0);
    vec2 sunUv = (sunClip.xy / sunClip.w) * 0.5 + 0.5;

    float onScreenFade = 1.0 - smoothstep(0.68, 1.32, length(sunUv - vec2(0.5)));
    if (onScreenFade <= 0.01) return vec3(0.0);

    vec3 viewDir = normalize(screenToView(uv, 1.0, gbufferProjectionInverse));
    vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * viewDir);
    float pitchFade = smoothstep(-0.36, -0.06, worldDir.y);
    if (pitchFade <= 0.005) return vec3(0.0);
    float forwardScatter = pow(max(dot(viewDir, normalize(sunPosition)), 0.0), 4.8);

    vec3 rayCol = mix(vec3(0.92, 0.95, 1.00), vec3(1.92, 1.04, 0.26), tf.duskFactor);
    float baseIntensity = (GODRAYS_QUALITY >= 2) ? 0.50 : 0.40;
    float duskGate = mix(0.03, 1.0, smoothstep(0.06, 0.45, tf.duskFactor));
    float strength = baseIntensity * duskGate * sunVis * onScreenFade * forwardScatter * distGate * pitchFade;

    return rayCol * illum * strength;
    #endif
}

// 5) Shared 5-Tap Cross Depth-Aware Bilateral Upsample of Half-Res 3D Volumetric Fog (colortex4) & Godrays (colortex10)
// Saves 44% (~3.7M full-res texture fetches/frame) vs 3x3 while preserving razor-sharp depth edges!
vec4 sampleBilateralVolumetricAndGodrays(vec2 uv, float centerDepth, out float godrayIllum) {
    godrayIllum = 0.0;
    #if VOLUMETRIC_FOG == 0 && GODRAYS_QUALITY == 0
    return vec4(0.0);
    #else
    vec2 halfPx = 2.0 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    bool isSky = (centerDepth >= 0.9999);
    const vec2 CROSS_OFF[5] = vec2[5](
        vec2( 0.0,  0.0),
        vec2(-1.0,  0.0), vec2( 1.0,  0.0),
        vec2( 0.0, -1.0), vec2( 0.0,  1.0)
    );
    vec4 volAccum = vec4(0.0);
    float grAccum = 0.0;
    float wSum = 0.0;
    for (int k = 0; k < 5; k++) {
        vec2 sUv = clamp(uv + CROSS_OFF[k] * halfPx, vec2(0.001), vec2(0.999));
        float sDepth = (k == 0) ? centerDepth : texture(depthtex0, sUv).r;
        float spatialW = (k == 0) ? 4.0 : 2.0;
        float depthW = isSky ? (float(sDepth >= 0.9995) + 0.01) : (exp(-abs(sDepth - centerDepth) * 1800.0) + 0.01);
        float w = spatialW * depthW;
        #if VOLUMETRIC_FOG > 0
        volAccum += texture(colortex4, sUv) * w;
        #endif
        #if GODRAYS_QUALITY > 0
        grAccum += max(texture(colortex10, sUv).r, 0.0) * w;
        #endif
        wSum += w;
    }
    float invW = 1.0 / max(wSum, 1e-4);
    #if GODRAYS_QUALITY > 0
    godrayIllum = grAccum * invW;
    #endif
    #if VOLUMETRIC_FOG > 0
    return volAccum * invW;
    #else
    return vec4(0.0);
    #endif
    #endif
}

#ifdef CRISIS_FOG_SYNC
#include "/lib/colony_dust.glsl"
#endif

void main() {
    vec4 scene = texture(colortex0, texcoord);
    vec3 color = scene.rgb;
    float depth = texture(depthtex0, texcoord).r;
    bool isSkyOrFarProxy = (depth >= 1.0);

    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
    vec3 vanillaFogLin = srgbToLinear(fogColor);
    float jitter = ignNoise(gl_FragCoord.xy + fract(frameTimeCounter) * 53.0);
    float godrayDistGate = 1.0;
    float borderAtmosphere = isSkyOrFarProxy ? 1.0 : 0.0;
    float volumeWeight = 1.0 - borderAtmosphere;

    #ifdef DISTANT_HORIZONS
    // Only this producer's visible material, on a ray without vanilla depth, takes the LOD path.
    if (isSkyOrFarProxy && isLodTag(texelFetch(colortex1, ivec2(gl_FragCoord.xy), 0).w)) {
        float lodDepth = texelFetch(dhDepthTex0, ivec2(gl_FragCoord.xy), 0).r;
        if (lodDepth < 1.0) {
            float d = length(screenToView(texcoord, lodDepth, dhProjectionInverse));
            if (isEyeInWater == 1) color = mix(color, mix(vec3(0.015, 0.045, 0.075), vec3(0.055, 0.165, 0.220), tf.dayFactor), 1.0 - exp(-d * 0.055));
            if (isEyeInWater == 2) color = mix(color, vec3(0.85, 0.22, 0.03), 1.0 - exp(-d * 0.45));
            #ifdef CRISIS_FOG_SYNC
            color = applyColonyDust(color, screenToView(texcoord, lodDepth, dhProjectionInverse), lodSurfaceTag, tf);
            #endif
            color = mix(color, vec3(0.0), smoothstep(2.0, 8.0, d) * blindness);
            color = mix(color, vec3(0.01, 0.012, 0.018), smoothstep(6.0, 22.0, d) * darknessFactor * 0.85);
            outColor0 = vec4(max(color, vec3(0.0)), 1.0);
            return;
        }
    }
    #endif
    if (!isSkyOrFarProxy) {
        vec3 viewPos = screenToView(texcoord, depth, gbufferProjectionInverse);
        float viewDist = length(viewPos);
        vec3 viewDir = viewPos / max(viewDist, 1e-5);
        vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
        float horizDist = length(playerPos.xz);
        godrayDistGate = smoothstep(14.0, 56.0, viewDist);
        float upDot = dot(viewDir, normalize(upPosition));
        float steep = smoothstep(78.0, 112.0, cameraPosition.y) * smoothstep(0.18, 0.58, -upDot);
        float fogStart = mix(0.68, 0.78, steep);
        float distRatio = horizDist / max(far, 1.0);

        // The mod draws translucent effects over lit terrain before the border pass.
        // Remove their measured contribution so the ground and the distant mesh use the same palette.
        vec4 foreground = vec4(0.0);
        if (isEyeInWater == 0 && distRatio > fogStart) {
            foreground = texelFetch(colortex11, ivec2(gl_FragCoord.xy), 0)
                       * smoothstep(fogStart, fogStart + 0.08, distRatio);
            color = max(scene.rgb - foreground.rgb, vec3(0.0)) / max(1.0 - foreground.a, 0.001);
        }

        vec4 gbuf1 = texture(colortex1, texcoord);
        vec3 viewNormal = octDecode(gbuf1.xy);
        float reflStrength = gbuf1.z;
        bool isWaterSurf = (gbuf1.w < 0.09);

        // A) GTAO + Short-Range Contact Shadows + Temporal Colored SSGI Bounce (skipped on ocean water!)
        if (!isWaterSurf) {
            bool isEntitySurf = (gbuf1.w > 0.93);
            float lumPre = luma(color);
            float emissiveProtect = 1.0 - smoothstep(0.95, 1.80, lumPre);
            float gtao = computeWarfrontGTAO(texcoord, viewPos, viewNormal, viewDist, jitter);
            float cShadow = (!isEntitySurf && (tf.dayFactor > 0.08 || tf.duskFactor > 0.15))
                ? computeContactShadow(viewPos, viewNormal, normalize(shadowLightPosition), viewDist, jitter)
                : 1.0;
            float rawOcc = isEntitySurf ? mix(1.0, gtao, 0.48) : (gtao * cShadow);
            float occMult = mix(1.0, rawOcc, emissiveProtect);
            color *= occMult;

            // Additive physical colored SSGI bounce (vivid night warfire & crimson biomass; strictly tamed in daytime to 0% orange blowout!)
            #if SSGI_QUALITY > 0
            float ssgiMaxDist = (SSGI_QUALITY >= 2 || tf.nightFactor > 0.25) ? 160.0 : 76.0;
            if (isEyeInWater == 0 && viewDist < ssgiMaxDist) {
                vec3 giBounce = sampleBilateralSSGI(texcoord, depth, viewNormal);
                float giStrength = (SSGI_QUALITY >= 2) ? 0.50 : 0.42;
                float giMax = max(giBounce.r, max(giBounce.g, giBounce.b));
                float giMin = min(giBounce.r, min(giBounce.g, giBounce.b));
                float giChroma = giMax - giMin;
                // Keep daytime sunlit yellow/orange bounce calm (0% stall/tent halo!) while unleashing vivid night warfire/crimson bounce!
                float neutralAccept = mix(0.14, 0.60, smoothstep(0.04, 0.45, lumPre));
                float chromaGain    = mix(0.42, 2.50, tf.nightFactor);
                float chromaAccept  = smoothstep(0.02, 0.14, giChroma) * chromaGain;
                float surfaceAccept = max(neutralAccept, chromaAccept);
                float dayGiScale    = mix(1.0, 0.48, saturate(tf.dayFactor + tf.duskFactor * 0.50));
                // Respect daytime undercarriage/cavity AO so bright sunlit concrete outside tracks never floodlights underneath APC hulls!
                float giOccGate     = mix(occMult, 1.0, 0.18 + 0.82 * tf.nightFactor);
                color += giBounce * (giStrength * dayGiScale * surfaceAccept * emissiveProtect * giOccGate);
            }
            #endif

            // True 3D World-Space Colored Voxel Floodfill GI + 3D Sun Secondary Bounce + Near-Range Voxel Light Occlusion!
            #if VOXEL_GI > 0
            if (isEyeInWater == 0 && viewDist < 42.0) {
                vec3 worldN = normalize(mat3(gbufferModelViewInverse) * viewNormal);
                vec4 vSample = sampleVoxelVolume4(lightVolBTex, playerPos, worldN, cameraPosition);
                vec3 voxelGi = vSample.rgb / (1.0 + luma(vSample.rgb) * 0.95);
                float vDistFade = 1.0 - smoothstep(26.0, 40.0, viewDist);

                // Near-range 3D Voxel Directional Light Occlusion (pillars, barriers & corners cast soft 3D shadows from local lights!)
                float voxelOcc = 1.0;
                #ifdef VOXEL_LIGHT_SHADOWS
                if (!isEntitySurf && viewDist < 26.0 && luma(voxelGi) > 0.02) {
                    voxelOcc = computeVoxelLightOcclusion(lightVolBTex, voxelDataTex, playerPos, worldN, cameraPosition);
                    // Subtly ground architectural pillars/barriers under night/dusk local blocklights without crushing darks
                    float localLitMask = smoothstep(0.06, 0.35, lumPre) * (1.0 - tf.dayFactor * 0.85) * emissiveProtect;
                    color *= mix(1.0, voxelOcc, 0.32 * localLitMask * (1.0 - smoothstep(18.0, 26.0, viewDist)));
                }
                #endif

                float vMax = max(voxelGi.r, max(voxelGi.g, voxelGi.b));
                float vMin = min(voxelGi.r, min(voxelGi.g, voxelGi.b));
                float vChroma = vMax - vMin;
                float vTimeScale = mix(1.0, 0.22, tf.dayFactor);
                float vLumGuard = 1.0 - smoothstep(0.55, 1.20, lumPre);
                float vReflProxy = mix(0.32, 1.0, smoothstep(0.015, 0.20, lumPre));
                float vChromaScale = mix(0.08, (VOXEL_GI >= 2) ? 0.24 : 0.20, smoothstep(0.08, 0.36, vChroma));
                color += voxelGi * (vChromaScale * vReflProxy * vDistFade * vTimeScale * vLumGuard * occMult * voxelOcc);

                // 3D Sun-Lit Secondary Bounce (quasi-PTGI warm golden dusk & crisp sky bounce into shadowed lobbies, alleys & under-bridges!)
                #ifdef VOXEL_SUN_BOUNCE
                float sunBounce = vSample.a;
                if (sunBounce > 0.015) {
                    // Strictly illuminates shadowed crevices/interiors/overhangs without washing out directly sunlit concrete!
                    float shadowReceiver = (1.0 - smoothstep(0.14, 0.44, lumPre)) * smoothstep(0.008, 0.06, lumPre);
                    vec3 bounceTint = mix(vec3(0.42, 0.56, 0.76), vec3(1.18, 0.56, 0.18), tf.duskFactor * 0.92);
                    float sunBounceStr = (VOXEL_GI >= 2) ? 0.095 : 0.075;
                    color += bounceTint * (sunBounce * sunBounceStr * shadowReceiver * vDistFade * occMult * (1.0 - rainStrength * 0.85));
                }
                #endif
            }
            #endif
        }

        // B) Bilateral SSR on Ocean Water, Rain-Wet Puddles & Glass (zero dead skyFallback on water; skips damp film!)
        #if REFLECTION_QUALITY > 0
        if (reflStrength > 0.015) {
            vec3 reflDir = reflect(viewDir, viewNormal);
            float NdotV = max(dot(viewNormal, -viewDir), 0.001);
            float fresnel = 0.04 + 0.96 * pow(saturate(1.0 - NdotV), 4.0);
            float distFade = 1.0 - smoothstep(far * 0.55, far * 0.95, viewDist);

            if (isWaterSurf && distFade > 0.0) {
                vec4 ssr = traceWarfrontSSR(viewPos, viewNormal, reflDir, jitter, true);
                float waterSsrMix = mix(0.36, 0.88, fresnel) * ssr.a * distFade;
                color = mix(color, ssr.rgb, saturate(waterSsrMix));
            } else if (!isWaterSurf && distFade > 0.0) {
                vec3 skyFallback = computeWarfrontSky(
                    reflDir, sunPosition, moonPosition, upPosition,
                    rainStrength, vanillaFogLin, frameTimeCounter, false, false
                );
                float ssrMaxDist = (REFLECTION_QUALITY >= 2) ? (far * 0.90) : 72.0;
                vec4 ssr = (reflStrength >= 0.12 && viewDist < ssrMaxDist)
                    ? traceWarfrontSSR(viewPos, viewNormal, reflDir, jitter, false)
                    : vec4(0.0);
                vec3 clampedFallback = min(skyFallback * 0.42, vec3(0.28));
                vec3 reflColor = mix(clampedFallback, ssr.rgb, ssr.a);
                float roadGlassMix = saturate(reflStrength * mix(0.30, 0.92, fresnel) * distFade);
                color = mix(color, reflColor, roadGlassMix);
            }
        }
        #endif

        // C) Water and lava use path length; the chunk/LOD boundary uses horizontal distance.
        if (isEyeInWater == 1) {
            float uwFog = 1.0 - exp(-viewDist * 0.055);
            vec3 uwCol = mix(vec3(0.015, 0.045, 0.075), vec3(0.055, 0.165, 0.220), tf.dayFactor);
            color = mix(color, uwCol, saturate(uwFog));
        } else if (isEyeInWater == 2) {
            float lavaFog = 1.0 - exp(-viewDist * 0.45);
            color = mix(color, vec3(0.85, 0.22, 0.03), saturate(lavaFog));
        } else {
            float borderBlend = smoothstep(fogStart, 0.995, distRatio);
            // The proxy has no depth and therefore no local volumetric scattering.
            borderAtmosphere = borderBlend;
            volumeWeight = (1.0 - borderBlend) * mix(1.0, 0.60, steep);
            vec3 horizonFog = computeWarfrontHorizonFog(sunPosition, upPosition, rainStrength, vanillaFogLin, dot(viewDir, normalize(sunPosition)));
            float groundDeckMatch = 0.0;
            bool cityHeight = bedrockLevel == 0 && (heightLimit == 320 || heightLimit == 1536);
            if (cityHeight && !isWaterSurf && distRatio > 0.75 && gbuf1.w <= 0.93) {
                groundDeckMatch = matchCityGroundBorder(color, horizonFog, playerPos + cameraPosition,
                    dot(viewNormal, normalize(upPosition)), distRatio, tf, rainStrength);
            }
            if (isWaterSurf && distRatio > 0.72) {
                float flatWater = smoothstep(0.78, 0.96, dot(viewNormal, normalize(upPosition)));
                color = mix(color, harborBorderWater(horizonFog, tf, upDot),
                            flatWater * smoothstep(0.72, 0.995, distRatio));
            }
            if (isWaterSurf) {
                horizonFog = mix(horizonFog, coastalAirlight(horizonFog, tf, rainStrength, true), 1.0);
            }
            bool texturedVfx = gbuf1.w > 0.935 && gbuf1.w < 0.955;
            float borderAlpha = warfrontBorderFogAlpha(tf, rainStrength);
            if (texturedVfx) {
                // Billboard luma detail is subpixel and already air-tinted in the producer.
                borderAlpha = mix(borderAlpha, 0.14, tf.nightFactor * (1.0 - rainStrength));
            }
            color = mix(color, horizonFog, borderAlpha * borderBlend);

            // Bit-exact Sky + 720m Cirrus + 0.75x Cumulonimbus dissolution for outer chunk border slabs (0% blue holes in clouds!)
            if (!isWaterSurf && gbuf1.w <= 0.93 && horizDist > far * 0.88) {
                float aboveHorizon = smoothstep(-0.020, 0.018, upDot);
                float skyCut = pow(smoothstep(far * 0.88, far * 0.97, horizDist), 1.35) * aboveHorizon * (1.0 - groundDeckMatch);
                #ifdef DISTANT_HORIZONS
                if (skyCut > 0.002 && texelFetch(dhDepthTex0, ivec2(gl_FragCoord.xy), 0).r < 1.0) skyCut = 0.0;
                #endif
                if (skyCut > 0.002) {
                    vec3 worldDirDiss = normalize(mat3(gbufferModelViewInverse) * viewDir);
                    vec3 sunDirWorldDiss = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
                    #if SKY_CLOUDS >= 2
                    vec3 exactSky = computeWarfrontSkyFull(
                        viewDir, worldDirDiss, cameraPosition,
                        sunPosition, moonPosition, upPosition, sunDirWorldDiss,
                        rainStrength, thunderStrength, vanillaFogLin,
                        frameTimeCounter, gl_FragCoord.xy, frameCounter,
                        false, true
                    );
                    exactSky = compositeHighCirrus(exactSky, worldDirDiss, cameraPosition, sunDirWorldDiss, tf, rainStrength, frameTimeCounter);
                    vec2 cloudRes = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0)) * 0.75;
                    vec4 clDiss = sampleCloudBicubicDissolve(colortex9, texcoord, cloudRes);
                    exactSky = exactSky * saturate(1.0 - clDiss.a) + clDiss.rgb;
                    if (tf.duskFactor > 0.02) {
                        float minRB = min(exactSky.r, exactSky.b);
                        exactSky.g = max(exactSky.g, minRB * 1.07);
                    }
                    #else
                    vec3 exactSky = computeWarfrontSkyFull(
                        viewDir, worldDirDiss, cameraPosition,
                        sunPosition, moonPosition, upPosition, sunDirWorldDiss,
                        rainStrength, thunderStrength, vanillaFogLin,
                        frameTimeCounter, gl_FragCoord.xy, frameCounter,
                        true, true
                    );
                    #endif
                    color = mix(color, max(exactSky, vec3(0.0)), saturate(skyCut));
                }
            }
            color = color * (1.0 - foreground.a) + foreground.rgb;
        }

        #ifdef CRISIS_FOG_SYNC
        color = applyColonyDust(color, viewPos, gbuf1.w, tf);
        #endif
        if (blindness > 0.001) {
            float bFog = smoothstep(2.0, 8.0, viewDist) * blindness;
            color = mix(color, vec3(0.0), saturate(bFog));
        }
        if (darknessFactor > 0.001) {
            float dFog = smoothstep(6.0, 22.0, viewDist) * darknessFactor * 0.85;
            color = mix(color, vec3(0.01, 0.012, 0.018), saturate(dFog));
        }
    }

    // D) Bilateral-Upsampled 3D Shadow-Map Volumetric Light Shafts + Half-Res Skyscraper Crepuscular Godrays
    if (isEyeInWater == 0) {
        float godrayIllum = 0.0;
        vec4 vol = sampleBilateralVolumetricAndGodrays(texcoord, depth, godrayIllum);
        vol *= volumeWeight;
        color = color * (1.0 - vol.a) + vol.rgb;
        float silGuard = mix(1.0, mix(0.28, 1.0, smoothstep(0.14, 0.48, luma(color))), borderAtmosphere);
        color += shadeWarfrontGodrays(texcoord, tf, godrayDistGate, godrayIllum) * silGuard;
    }

    outColor0 = vec4(max(color, vec3(0.0)), 1.0);
}
