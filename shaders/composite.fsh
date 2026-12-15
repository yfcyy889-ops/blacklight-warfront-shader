#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow_distort.glsl"
#include "/lib/sky.glsl"

/*
const int colortex0Format = RGBA16F;
const int colortex1Format = RGBA16;
const int colortex2Format = R11F_G11F_B10F;
const int colortex3Format = R11F_G11F_B10F;
const int colortex4Format = RGBA16F;
const int colortex5Format = RGBA16F;
const int colortex6Format = RGBA16F;
const int colortex7Format = RGBA16F;
const int colortex8Format = R11F_G11F_B10F;
const int colortex9Format = RGBA16F;
const int colortex10Format = RG16F;
const int colortex11Format = RGBA16F;
const bool colortex11Clear = true;
const vec4 colortex11ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex6Clear = false;
const bool colortex7Clear = false;
const bool colortex9Clear = false;
const bool colortex10Clear = false;
*/

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex7;
uniform sampler2D colortex10;
uniform sampler2D depthtex0;
uniform sampler2DShadow shadowtex1;
uniform sampler2D shadowcolor0;

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform vec3 sunPosition;
uniform vec3 shadowLightPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float far;
uniform float viewWidth;
uniform float viewHeight;
uniform float frameTimeCounter;
uniform int frameCounter;
uniform int isEyeInWater;

in vec2 texcoord;

// Half-resolution (0.5 x 0.5) Triple-Engine Pass (v4.0):
//   Out 0 (colortex4): True 3D Shadow-Map Volumetric Light Scattering & Urban Warzone Smog
//   Out 1 (colortex5): Temporal Colored SSGI & Dynamic Warfire / Bio-Crimson Wall-Bounce
//   Out 2 (colortex3): Temporal Half-Res Crepuscular Godray Illumination (8x faster than full-res!)
/* RENDERTARGETS: 4,5,3 */
layout(location = 0) out vec4 outVolumetric;
layout(location = 1) out vec4 outSSGI;
layout(location = 2) out vec4 outGodray;

void buildBasis(vec3 N, out vec3 T, out vec3 B) {
    vec3 upRef = abs(N.y) < 0.92 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    T = normalize(cross(upRef, N));
    B = cross(N, T);
}

// Half-resolution Temporal Colored SSGI + Dynamic Colored Combat Fire/Biomass Wall-Bounce
vec4 computeTemporalSSGI(vec2 uv, float depth, vec3 viewPos, vec3 viewDir, float viewDist, TimeFactors tf) {
    #if SSGI_QUALITY == 0
    return vec4(0.0);
    #else
    if (depth >= 0.9999 || viewDist > 160.0 || isEyeInWater != 0) {
        return vec4(0.0);
    }

    vec4 gbuf1 = texture(colortex1, uv);
    if (gbuf1.w < 0.09) {
        return vec4(0.0);
    }

    vec3 viewN = octDecode(gbuf1.xy);
    vec3 T, B;
    buildBasis(viewN, T, B);

    const int RAYS   = (SSGI_QUALITY >= 2) ? 6 : 4;
    const int MSTEPS = (SSGI_QUALITY >= 2) ? 7 : 5;
    int activeRays   = (SSGI_QUALITY == 1 && viewDist > 32.0) ? 2 : RAYS;
    int activeSteps  = (SSGI_QUALITY == 1 && viewDist > 32.0) ? 4 : MSTEPS;

    float baseHash = ignNoise(gl_FragCoord.xy);
    float frameRot = fract(baseHash + float(frameCounter & 15) * 0.61803398);
    float distFade = (SSGI_QUALITY >= 2)
        ? (1.0 - smoothstep(68.0, 118.0, viewDist))
        : (1.0 - smoothstep(42.0, 74.0, viewDist));
    float fireDistFade = 1.0 - smoothstep(105.0, 160.0, viewDist);
    // Dampen daytime & sunlit morning/dusk SSGI saturation boost so sunlit stalls/tents/wood never enter runaway orange feedback!
    float dayDamp = saturate(tf.dayFactor + tf.duskFactor * 0.55);

    vec3 giAccum = vec3(0.0);
    float hitWeightSum = 0.0;

    if (distFade > 0.01) {
        for (int r = 0; r < activeRays; r++) {
            float u1 = fract(frameRot + float(r) / float(activeRays));
            float u2 = fract(ignNoise(gl_FragCoord.xy + vec2(float(r) * 19.3, float(frameCounter & 15) * 7.1)));
            float phi = u1 * TWO_PI;
            float cosTheta = sqrt(clamp(1.0 - u2 * 0.88, 0.08, 1.0));
            float sinTheta = sqrt(max(1.0 - cosTheta * cosTheta, 0.0));
            vec3 rayDir = normalize(T * (cos(phi) * sinTheta) + B * (sin(phi) * sinTheta) + viewN * cosTheta);

            float stepLen = 0.48;
            vec3 rayPos = viewPos + viewN * 0.09 + rayDir * (0.14 + u2 * 0.22);

            for (int s = 0; s < activeSteps; s++) {
                vec4 clip = gbufferProjection * vec4(rayPos, 1.0);
                if (clip.w <= 0.001) break;
                vec2 sUv = (clip.xy / clip.w) * 0.5 + 0.5;
                if (sUv.x < 0.004 || sUv.x > 0.996 || sUv.y < 0.004 || sUv.y > 0.996) break;

                float sDepth = texture(depthtex0, sUv).r;
                if (sDepth < 0.9995) {
                    // Fast 2-op Z linearization inside loop; full screenToView ONLY on hit!
                    float sViewZ = linearizeDepthZ(sDepth, gbufferProjectionInverse);
                    float dz = sViewZ - rayPos.z;
                    float thickness = max(0.55, stepLen * 1.45 + abs(rayPos.z) * 0.025);
                    if (dz > 0.035 && dz < thickness) {
                        vec3 sView = screenToView(sUv, sDepth, gbufferProjectionInverse);
                        vec3 hitCol = max(texture(colortex0, sUv).rgb, vec3(0.0));
                        float hitLum = luma(hitCol);
                        float maxC = max(hitCol.r, max(hitCol.g, hitCol.b));
                        float minC = min(hitCol.r, min(hitCol.g, hitCol.b));
                        float hitChroma = maxC - minC;
                        float travelDist = length(sView - viewPos);
                        float atten = 1.0 / (1.0 + travelDist * 0.18 + travelDist * travelDist * 0.012);
                        float satGain = mix(1.18, 0.25, dayDamp);
                        float satBoost = 1.0 + smoothstep(0.14, 0.55, hitChroma / max(maxC, 0.05)) * satGain;
                        float emHi = mix(2.15, 0.88, dayDamp);
                        float emissiveBoost = mix(0.45, emHi, smoothstep(0.80, 1.75, hitLum)) * satBoost;
                        float bounceCap = mix(3.2, 1.00, dayDamp);
                        vec3 clampedBounce = min(hitCol * emissiveBoost, vec3(bounceCap));
                        giAccum += clampedBounce * atten;
                        break;
                    }
                }
                stepLen *= 1.62;
                rayPos += rayDir * stepLen;
            }
            hitWeightSum += 1.0;
        }
    }

    vec3 currGi = (giAccum / max(hitWeightSum, 1.0)) * distFade;

    // Depth-Guarded True Warfire & Crimson Biomass Emitter Diffusion:
    // Strictly targets ONLY blazing fireballs/explosions AND nearby (<4.5m depth delta) pure crimson Blacklight biomass!
    // Never triggers on morning/daytime yellow awnings, market stalls, oak wood, or civilians!
    vec3 fireBounce = vec3(0.0);
    bool runFireSweep = (tf.nightFactor > 0.25) || (viewDist < 64.0 && fireDistFade > 0.02);
    if (runFireSweep) {
        vec2 pxRes = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
        bool fullWarfireSweep = (tf.nightFactor > 0.28) || (tf.duskFactor > 0.48 && tf.dayFactor < 0.30);
        int ringCount = fullWarfireSweep ? 2 : 1;
        int tapCount  = fullWarfireSweep ? 8 : 4;
        float normDiv = fullWarfireSweep ? 4.4 : 3.2;

        for (int ring = 0; ring < ringCount; ring++) {
            float rMin = (ring == 0) ? 4.0 : 16.0;
            float rMax = (ring == 0) ? (fullWarfireSweep ? 16.0 : 12.0) : 40.0;
            float rScale = (ring == 0) ? 0.85 : 0.42;
            for (int k = 0; k < tapCount; k++) {
                float ang = (frameRot + float(k) / float(tapCount) + float(ring) * 0.0625) * TWO_PI;
                float rJitter = fract(baseHash + float(k) * 0.23 + float(ring) * 0.53);
                float radPx = mix(rMin, rMax, rJitter);
                vec2 offPx = vec2(cos(ang), sin(ang)) * radPx;
                vec2 fUv = uv + offPx / pxRes;
                if (any(lessThan(fUv, vec2(0.0))) || any(greaterThan(fUv, vec2(1.0)))) continue;
                float fDepth = texture(depthtex0, fUv).r;
                vec3 fCol = max(texture(colortex0, fUv).rgb, vec3(0.0));
                float fMax = max(fCol.r, max(fCol.g, fCol.b));
                if (fMax <= 1.35) continue;

                // Strict 3D depth-plane proximity guard for solid geometry (stops foreground emitters painting distant walls!)
                bool isSolidSample = (fDepth < 0.9995);
                if (isSolidSample) {
                    float fViewZ = linearizeDepthZ(fDepth, gbufferProjectionInverse);
                    if (abs(fViewZ - viewPos.z) > 4.6) continue;
                }

                // 1) Pure crimson Blacklight biomass cores (strictly rejects sunlit warm stalls, wood & yellow wool!)
                bool isCrimsonBio = isSolidSample && (fCol.r > fCol.g * 2.35) && (fCol.r > fCol.b * 2.35);
                // 2) True orange-red combat fireballs & explosions:
                //    - Night: strong red-orange sources above the HDR floor
                //    - Day/Morning: ONLY extreme incandescent explosions/fire (fMax > 2.65, never sunlit yellow/orange blocks!)
                bool isNightFire = (tf.nightFactor > 0.28) && (fCol.r > fCol.g * 1.65) && (fCol.r > fCol.b * 3.20);
                bool isDayExplosion = (fCol.r > fCol.g * 1.95) && (fCol.r > fCol.b * 5.80) && (fMax > 2.65);
                bool isWarFireball = isNightFire || isDayExplosion;
                if (!isCrimsonBio && !isWarFireball) continue;

                float radFalloff = 1.0 - smoothstep(rMin * 0.45, rMax * 1.05, radPx);
                // A sky-depth emitter has no position with which to test the receiver.
                float depthConfidence = isSolidSample ? 1.0 : 0.10;
                vec3 spillCol = min(fCol * vec3(1.18, 0.48, 0.16), vec3(1.55));
                fireBounce += spillCol * (radFalloff * rScale * depthConfidence);
            }
        }
        float fireCap = mix(0.85, 0.40, dayDamp);
        currGi += min((fireBounce / normDiv) * fireDistFade, vec3(fireCap));
    }

    // Temporal Reprojection against previous frame's denoised SSGI (colortex7)
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 prevPlayerPos = playerPos + (cameraPosition - previousCameraPosition);
    vec4 prevClip = gbufferPreviousProjection * gbufferPreviousModelView * vec4(prevPlayerPos, 1.0);
    if (frameCounter > 2 && prevClip.w > 0.001) {
        vec2 prevUv = (prevClip.xy / prevClip.w) * 0.5 + 0.5;
        if (prevUv.x > 0.005 && prevUv.x < 0.995 && prevUv.y > 0.005 && prevUv.y < 0.995) {
            vec4 prevGi = texture(colortex7, prevUv);
            if (prevGi.a > 0.5) {
                float movePx = length((prevUv - uv) * vec2(viewWidth, viewHeight));
                float histW = mix(0.82, 0.22, smoothstep(1.5, 18.0, movePx));
                float lumDiff = abs(luma(currGi) - luma(prevGi.rgb));
                histW *= 1.0 - smoothstep(0.25, 1.10, lumDiff);
                currGi = mix(currGi, prevGi.rgb, histW);
            }
        }
    }

    return vec4(max(currGi, vec3(0.0)), 1.0);
    #endif
}

// Half-Resolution Temporal Skyscraper-Occluded Crepuscular Godray Illumination
float computeHalfResGodrayIllum(vec2 uv, float depth, bool isSky, vec3 viewPos, vec3 viewDir, vec3 worldDir, TimeFactors tf) {
    #if GODRAYS_QUALITY == 0
    return 0.0;
    #else
    if (isEyeInWater != 0 || worldDir.y < -0.35) return 0.0;
    float sunVis = smoothstep(-0.08, 0.08, tf.sunElevation) * (1.0 - rainStrength * 0.85);
    if (sunVis <= 0.01) return 0.0;

    vec4 sunClip = gbufferProjection * vec4(sunPosition, 1.0);
    if (sunClip.w <= 0.001) return 0.0;
    vec2 sunUv = (sunClip.xy / sunClip.w) * 0.5 + 0.5;

    float onScreenFade = 1.0 - smoothstep(0.68, 1.32, length(sunUv - vec2(0.5)));
    if (onScreenFade <= 0.01) return 0.0;

    const int SAMPLES = (GODRAYS_QUALITY >= 2) ? 24 : 16;
    float jitter = fract(ignNoise(gl_FragCoord.xy) + float(frameCounter & 15) * 0.61803398);
    vec2 delta = (sunUv - uv) * (0.90 / float(SAMPLES));
    vec2 sampleUv = uv + delta * (0.20 + 0.70 * jitter);

    float illum = 0.0;
    float decay = 1.0;
    float decayStep = (GODRAYS_QUALITY >= 2) ? 0.928 : 0.896;
    for (int i = 0; i < SAMPLES; i++) {
        if (sampleUv.x >= 0.0 && sampleUv.x <= 1.0 && sampleUv.y >= 0.0 && sampleUv.y <= 1.0) {
            float d = texture(depthtex0, sampleUv).r;
            if (d > 0.9992) {
                float skyLum = luma(texture(colortex0, sampleUv).rgb);
                float openSky = smoothstep(0.9992, 0.9999, d) * smoothstep(0.22, 0.50, skyLum);
                illum += openSky * decay;
            }
        }
        sampleUv += delta;
        decay *= decayStep;
    }
    illum = pow(saturate(illum / (float(SAMPLES) * 0.28)), 1.50);

    // Temporal accumulation against previous frame's filtered godray buffer (colortex10: r=illum, g=depth)
    if (frameCounter > 2) {
        vec2 prevUv = vec2(-1.0);
        if (isSky) {
            vec3 worldDir = mat3(gbufferModelViewInverse) * viewDir;
            vec3 prevViewDir = mat3(gbufferPreviousModelView) * worldDir;
            vec4 prevClip = gbufferPreviousProjection * vec4(prevViewDir, 1.0);
            if (prevClip.w > 0.001) prevUv = (prevClip.xy / prevClip.w) * 0.5 + 0.5;
        } else {
            vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
            vec3 prevPlayerPos = playerPos + (cameraPosition - previousCameraPosition);
            vec4 prevClip = gbufferPreviousProjection * gbufferPreviousModelView * vec4(prevPlayerPos, 1.0);
            if (prevClip.w > 0.001) prevUv = (prevClip.xy / prevClip.w) * 0.5 + 0.5;
        }
        if (prevUv.x > 0.005 && prevUv.x < 0.995 && prevUv.y > 0.005 && prevUv.y < 0.995) {
            vec2 prevG = texture(colortex10, prevUv).rg;
            bool depthOk = isSky ? (prevG.g >= 0.9995) : (abs(prevG.g - depth) < 0.0025);
            if (depthOk) {
                float movePx = length((prevUv - uv) * vec2(viewWidth, viewHeight));
                float histW = mix(0.68, 0.18, smoothstep(1.5, 16.0, movePx));
                illum = mix(illum, max(prevG.r, 0.0), histW);
            }
        }
    }
    return saturate(illum);
    #endif
}

void main() {
    float depth = texture(depthtex0, texcoord).r;
    bool isSkyOrFarProxy = (depth >= 0.9999);

    vec3 viewPos = screenToView(texcoord, isSkyOrFarProxy ? 0.9995 : depth, gbufferProjectionInverse);
    float viewDist = length(viewPos);
    vec3 viewDir = viewPos / max(viewDist, 1e-5);
    vec3 rayPlayerDir = normalize(mat3(gbufferModelViewInverse) * viewDir);

    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);

    // 1) Temporal Colored SSGI (Out 1 -> colortex5)
    outSSGI = computeTemporalSSGI(texcoord, depth, viewPos, viewDir, viewDist, tf);

    // 2) Half-Res Temporal Godray Illumination (Out 2 -> colortex3.r)
    float godrayIllum = computeHalfResGodrayIllum(texcoord, depth, isSkyOrFarProxy, viewPos, viewDir, rayPlayerDir, tf);
    outGodray = vec4(godrayIllum, 0.0, 0.0, 1.0);

    // 3) True 3D Shadow-Map Volumetric Light Scattering & Urban Warzone Smog (Out 0 -> colortex4)
    #if VOLUMETRIC_FOG == 0
    outVolumetric = vec4(0.0);
    return;
    #else
    if (isEyeInWater != 0 || isSkyOrFarProxy) {
        outVolumetric = vec4(0.0);
        return;
    }

    vec3 L = normalize(shadowLightPosition);
    vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));

    float maxDist = min(viewDist, shadowDistance * 0.92);
    if (maxDist < 3.0) {
        outVolumetric = vec4(0.0);
        return;
    }

    // Adaptive volumetric step budget: 10 steps normal BALANCED (20 CINEMATIC), 6 steps in high-altitude downward RTS!
    int steps = (VOLUMETRIC_FOG >= 2) ? 20 : 10;
    #if VOLUMETRIC_FOG == 1
    if (cameraPosition.y > 78.0 && rayPlayerDir.y < -0.30) {
        steps = 6;
    }
    #endif
    float jitter = fract(ignNoise(gl_FragCoord.xy) + float(frameCounter & 15) * 0.61803398);

    float cosTheta = dot(viewDir, L);
    float phaseFwd = hgPhase(cosTheta, 0.62);
    float phaseMid = hgPhase(cosTheta, 0.18);
    float phase = clamp(phaseFwd * 1.15 + phaseMid * 0.65 + 0.14, 0.14, 1.55);

    vec3 dayLightCol   = vec3(0.68, 0.74, 0.84);
    vec3 duskLightCol  = vec3(1.08, 0.54, 0.17);
    vec3 nightLightCol = vec3(0.08, 0.16, 0.32) * (0.72 + 0.28 * NIGHT_VISIBILITY);

    vec3 lightCol = mix(nightLightCol, dayLightCol, tf.dayFactor);
    lightCol = mix(lightCol, duskLightCol, tf.duskFactor * 0.94);
    lightCol *= mix(1.0, 0.03, smoothstep(0.15, 0.82, rainStrength));

    vec3 ambFogCol = computeWarfrontHorizonFog(sunPosition, upPosition, rainStrength, srgbToLinear(fogColor), dot(viewDir, normalize(sunPosition)));
    float baseDensity = mix(0.0011, 0.00055, tf.dayFactor) + 0.00155 * tf.duskFactor + 0.0020 * rainStrength;

    #ifdef CRISIS_FOG_SYNC
    baseDensity *= 1.0 + 0.16 * districtAtmosphereWeight();
    #endif

    // Affine pre-projected shadow ray (eliminates 28-40 full mat4*vec4 per half-res pixel!)
    vec3 camPlayerOrigin = gbufferModelViewInverse[3].xyz;
    mat4 shadowVP = shadowProjection * shadowModelView;
    vec4 sClipOrigin = shadowVP * vec4(camPlayerOrigin, 1.0);
    vec4 sClipDir    = shadowVP * vec4(rayPlayerDir, 0.0);

    vec3 midPlayer = camPlayerOrigin + rayPlayerDir * (maxDist * 0.5);
    float rayCloudShadow = (sunDirWorld.y > 0.05 && rainStrength < 0.88)
        ? computeCloudShadow(midPlayer + cameraPosition, sunDirWorld, rainStrength, frameTimeCounter)
        : 1.0;

    vec3 scatterAccum = vec3(0.0);
    float transmittance = 1.0;
    float prevT = 3.5;

    for (int i = 0; i < steps; i++) {
        float tNorm = (float(i) + jitter) / float(steps);
        float currT = mix(4.0, maxDist, tNorm * tNorm);
        float ds = max(currT - prevT, 0.25);
        prevT = currT;

        vec3 sampleWorld = camPlayerOrigin + rayPlayerDir * currT + cameraPosition;

        float nearFade = smoothstep(5.0, 22.0, currT);
        float hDens = exp(-max(0.0, sampleWorld.y - 63.0) * 0.026);
        float smokeVar = 0.82 + 0.36 * valueNoise(sampleWorld.xz * 0.028 + vec2(frameTimeCounter * 0.05, -frameTimeCounter * 0.03));
        float density = baseDensity * nearFade * (0.28 + 0.72 * hDens) * smokeVar;

        vec4 sClip = sClipOrigin + sClipDir * currT;
        float shadowVis = 1.0;
        if (abs(sClip.w) > 1e-5) {
            sClip.xyz /= sClip.w;
            sClip.xyz = distortShadowClip(sClip.xyz);
            vec3 sc = sClip.xyz * 0.5 + 0.5;
            if (sc.x > 0.002 && sc.x < 0.998 && sc.y > 0.002 && sc.y < 0.998 && sc.z >= 0.0 && sc.z <= 1.0) {
                shadowVis = texture(shadowtex1, vec3(sc.xy, sc.z));
            }
        }

        float vis = shadowVis * rayCloudShadow;
        vec3 inScatter = (lightCol * (vis * phase * 0.58) + ambFogCol * 0.08) * density;
        float ext = exp(-density * ds * 0.55);
        scatterAccum += transmittance * inScatter * ds;
        transmittance *= ext;
    }

    scatterAccum = scatterAccum / (1.0 + luma(scatterAccum) * 1.85);
    float fogOpacity = saturate((1.0 - transmittance) * 0.32);

    outVolumetric = vec4(min(scatterAccum, vec3(0.38)), fogOpacity);
    #endif
}
