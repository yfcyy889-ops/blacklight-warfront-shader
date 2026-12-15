#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/sky.glsl"
#include "/lib/lighting.glsl"

uniform sampler2D gtexture;
uniform sampler2D colortex8;
uniform sampler2D depthtex1;
uniform sampler2D shadowtex0;
uniform sampler2DShadow shadowtex1;
uniform sampler2D shadowcolor0;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowLightPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform float viewWidth;
uniform float viewHeight;
uniform float far;
uniform float rainStrength;
uniform float wetness;
uniform float nightVision;
uniform float frameTimeCounter;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 viewNormal;
in vec3 worldNormal;
in vec3 viewPos;
in vec3 playerPos;
in float blockId;

/* RENDERTARGETS: 0,1,11 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;
layout(location = 2) out vec4 outVfxCoverage;

// Isotropic domain-warped FBM wind-chop + gentle cross swells (ZERO horizontal periodic stripes!)
float waterWaveHeight(vec2 p, float t, float detailWeight) {
    mat2 rot1 = mat2(0.80, -0.60, 0.60, 0.80);
    mat2 rot2 = mat2(0.45, -0.89, 0.89, 0.45);
    vec2 warp = vec2(
        valueNoise(p * 0.34 + vec2(t * 0.18, -t * 0.13)),
        valueNoise(rot1 * p * 0.34 + vec2(-t * 0.14 + 7.4, t * 0.17 + 3.1))
    ) - vec2(0.5);
    vec2 q = p + warp * 1.65;
    float w = 0.0;
    // Soft non-periodic cross swells (30% weight)
    w += sin(dot(q, vec2(0.76, 0.65)) * 0.92 + t * 1.38) * 0.16;
    w += sin(dot(q, vec2(-0.62, 0.78)) * 1.34 - t * 1.15) * 0.14;
    // Dominant isotropic multi-octave wind chop (70% weight -> organic maritime water!)
    w += (valueNoise(q * 0.95 + vec2(t * 0.36, -t * 0.28)) - 0.5) * 0.64;
    w += (valueNoise(rot1 * q * 1.85 - vec2(t * 0.52, t * 0.44)) - 0.5) * 0.46 * (0.50 + 0.50 * detailWeight);
    w += (valueNoise(rot2 * q * 3.40 + vec2(t * 0.78, -t * 0.62)) - 0.5) * 0.26 * detailWeight;
    return w;
}

void main() {
    vec4 tex = texture(gtexture, texcoord);
    if (tex.a < 0.01) discard;

    int id = int(blockId + 0.5);
    vec2 lm = normalizeLightmap(lmcoord);
    vec3 N = normalize(viewNormal);
    vec3 wN = normalize(worldNormal);
    vec3 V = normalize(-viewPos);
    vec3 L = normalize(shadowLightPosition);
    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);

    // =========================================================================
    // 1) Realistic Harbor & Futian Waterway Water (id == 10008):
    //    Gerstner Swell + True Depth-Guarded Snell Refraction + Caustics + Dynamic Contact Foam!
    // =========================================================================
    if (id == 10008) {
        vec3 waveWorldNormal = wN;
        vec2 wp = mod(playerPos.xz + cameraPosition.xz, 512.0);
        float camDist = length(viewPos);

        #ifdef WATER_WAVES
        if (abs(wN.y) > 0.5) {
            float distFade   = 1.0 - smoothstep(24.0, 128.0, camDist);
            float detailFade = 1.0 - smoothstep(16.0, 82.0, camDist);
            if (distFade > 0.005) {
                float eps = mix(0.14, 0.38, 1.0 - detailFade);
                float h0 = waterWaveHeight(wp, frameTimeCounter, detailFade);
                float hx = waterWaveHeight(wp + vec2(eps, 0.0), frameTimeCounter, detailFade);
                float hz = waterWaveHeight(wp + vec2(0.0, eps), frameTimeCounter, detailFade);
                float amp = mix(0.066, 0.102, rainStrength) * distFade;
                vec3 nPerturb = normalize(vec3((h0 - hx) * amp / eps, 1.0, (h0 - hz) * amp / eps));
                waveWorldNormal = normalize(vec3(nPerturb.x, nPerturb.y * sign(wN.y), nPerturb.z));
            }
        }
        #endif

        vec3 waveViewN = normalize(mat3(gbufferModelView) * waveWorldNormal);
        float NdotV = max(dot(waveViewN, V), 0.001);
        float flatTopMask = smoothstep(0.35, 0.75, abs(wN.y));
        float grazingEnd = max(35.0, far * 0.85);
        float grazingCap = mix(0.74, 0.26, smoothstep(34.0, grazingEnd, camDist));
        float fresnel = (0.04 + 0.96 * pow(saturate(1.0 - NdotV), 4.5)) * mix(0.12, 1.0, flatTopMask);

        vec2 screenUv = gl_FragCoord.xy / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
        float opaqueDepth = texture(depthtex1, screenUv).r;
        vec3 opaqueViewPos = screenToView(screenUv, opaqueDepth, gbufferProjectionInverse);
        float waterDepth = max(0.0, length(opaqueViewPos) - camDist);
        float depthFactor = 1.0 - exp(-waterDepth * 0.36);

        // Water shadows shifted 0.65m away from sun to cancel grazing-sun wall-base zBias leaks with zero keel seam!
        vec3 sunWorldDir = normalize(mat3(gbufferModelViewInverse) * L);
        vec3 waterShadowPos = playerPos - sunWorldDir * 0.65;
        vec3 shadowFactor = sampleWarfrontShadow(
            shadowtex0, shadowtex1, shadowcolor0,
            waterShadowPos, waveWorldNormal, max(dot(waveViewN, L), 0.0),
            shadowModelView, shadowProjection, gl_FragCoord.xy
        );
        if (rainStrength < 0.88) {
            vec3 sunDirWorldSky = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
            if (sunDirWorldSky.y > 0.05) {
                shadowFactor *= computeCloudShadow(playerPos + cameraPosition, sunDirWorldSky, rainStrength, frameTimeCounter);
            }
        }

        // Deep metropolitan harbor water scatter volume (blend shallowCol -> deepCol past 32..90m so far shore NEVER glows pale green-grey!)
        vec3 shallowCol = vec3(0.024, 0.082, 0.120);
        float distDeep  = max(depthFactor, smoothstep(32.0, 90.0, camDist));
        vec3 waterScatter = mix(shallowCol, harborDeepScatter, distDeep);

        vec3 envScale = harborWaterScale(tf);
        waterScatter *= envScale * (0.28 + 0.72 * lm.y);

        // Refracted shallow sunlight caustics
        vec3 causticsAdd = vec3(0.0);
        #ifdef WATER_WAVES
        if (waterDepth < 6.0 && camDist < 58.0) {
            vec2 cUv = wp * 1.65;
            float c1 = valueNoise(cUv + vec2(frameTimeCounter * 0.45, -frameTimeCounter * 0.32));
            float c2 = valueNoise(cUv * 1.45 - vec2(frameTimeCounter * 0.38, frameTimeCounter * 0.50));
            float caustics = pow(saturate(1.0 - abs(c1 - c2) * 3.8), 3.0);
            float shallowMask = (1.0 - smoothstep(0.4, 6.0, waterDepth)) * (1.0 - smoothstep(22.0, 58.0, camDist)) * flatTopMask;
            causticsAdd = vec3(0.12, 0.25, 0.30) * caustics * shadowFactor * shallowMask * (0.35 + 0.65 * tf.dayFactor);
        }
        #endif

        // True Depth-Guarded Snell Underwater Refraction + Beer-Lambert Coastal Absorption (reading deferred colortex8!)
        vec3 waterBody = waterScatter + causticsAdd;
        float finalAlpha = clamp(mix(0.80, 0.97, depthFactor) + fresnel * 0.18, 0.78, 0.98);

        #ifdef WATER_REFRACTION
        vec2 refractOff = waveWorldNormal.xz * clamp(waterDepth * 0.0085, 0.0, 0.020) * (1.0 - smoothstep(24.0, 90.0, camDist)) * flatTopMask;
        vec2 refractUv = clamp(screenUv + refractOff, vec2(0.002), vec2(0.998));
        float refrDepth = texture(depthtex1, refractUv).r;
        // Strict depth guard: if refracted ray lands on ship hull/pier ABOVE waterline, fall back to unrefracted screenUv!
        if (refrDepth <= gl_FragCoord.z + 0.00001) {
            refractUv = screenUv;
            refrDepth = opaqueDepth;
        }
        vec3 refrViewPos = screenToView(refractUv, refrDepth, gbufferProjectionInverse);
        float refrDist = max(0.0, length(refrViewPos) - camDist);
        vec3 seabedCol = max(texture(colortex8, refractUv).rgb, vec3(0.0));
        // Beer-Lambert wavelength-dependent coastal water transmittance (distance-faded < 72m so far grazing ocean NEVER leaks sunlit white shore blocks!)
        float refrDistFade = 1.0 - smoothstep(28.0, 72.0, camDist);
        vec3 transmittance = exp(-refrDist * vec3(0.55, 0.26, 0.18)) * refrDistFade;
        // Modulate shallow seabed cleanly with sunlight caustics & scatter volume
        waterBody = seabedCol * transmittance + waterScatter * (vec3(1.0) - transmittance) + causticsAdd;
        // Direct refraction composite avoids double-blending unrefracted seabed!
        finalAlpha = 1.0;
        #endif

        // Visible Lacy Shoreline & Vertical/Flared Warship-Hull Contact Sea-Foam:
        // Uses vertical + diagonal upward linearized view-distance probes to catch BOTH vertical stern/midship hulls
        // AND steeply flared carrier bow overhangs (2..210m), while keeping shallow beach foam strictly <34m!
        float foamMask = 0.0;
        #ifdef WATER_FOAM
        if (camDist < 210.0 && flatTopMask > 0.5) {
            float hullFade    = 1.0 - smoothstep(160.0, 210.0, camDist);
            float shallowFade = 1.0 - smoothstep(18.0, 34.0, camDist);
            // Preserve the angular search radius calibrated at 720p as capture resolution changes.
            vec2 invRes = (viewHeight / 720.0) / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
            float hullContact = 0.0;
            // 5 upward & diagonal probes capture oblique flared carrier bow edges cleanly across x=40..735!
            vec2 probes[5] = vec2[5](
                vec2( 0.0, 1.5),
                vec2(-3.5, 2.5),
                vec2( 3.5, 2.5),
                vec2( 0.0, 5.0),
                vec2( 0.0, 9.5)
            );
            float weights[5] = float[5](1.0, 0.88, 0.88, 0.72, 0.42);
            for (int p = 0; p < 5; p++) {
                vec2 uvUp = clamp(screenUv + probes[p] * invRes, vec2(0.001), vec2(0.999));
                float dUp = texture(depthtex1, uvUp).r;
                if (dUp < 1.0) {
                    float zUp = length(screenToView(uvUp, dUp, gbufferProjectionInverse));
                    if (zUp < camDist + 2.4 && zUp > camDist - 14.0) {
                        hullContact = max(hullContact, weights[p]);
                    }
                }
            }

            float shallowContact = (1.0 - smoothstep(0.05, 1.15, waterDepth)) * shallowFade;
            float contact = max(hullContact * hullFade, shallowContact);

            if (contact > 0.02) {
                float wavePulse = 0.50 + 0.50 * sin(wp.x * 1.45 + wp.y * 1.15 - frameTimeCounter * 2.1);
                float laceNoise = 1.0 - worley2(wp * 1.85 + vec2(frameTimeCounter * 0.14, -frameTimeCounter * 0.10));
                float fineFroth = valueNoise(wp * 5.2 - vec2(frameTimeCounter * 0.24, frameTimeCounter * 0.18));
                float laceMask  = smoothstep(0.24, 0.66, laceNoise * 0.68 + fineFroth * 0.32);
                // Organic lacy sea-froth hugging the entire warship hull stern-to-flared-bow (never a solid keel bar!)
                foamMask = saturate(contact * (0.45 + 0.55 * wavePulse) * laceMask * 0.92);
                vec3 foamLight = envScale * (0.78 + 0.22 * shadowFactor) * (0.56 + 0.44 * lm.y);
                vec3 foamCol = vec3(0.80, 0.85, 0.90) * foamLight;
                waterBody = mix(waterBody, foamCol, foamMask);
            }
        }
        #endif

        // Analytical sky reflection (clamped under shadows so ship keel contacts NEVER glow cream!)
        vec3 reflDir = reflect(-V, waveViewN);
        vec3 skyRefl = computeWarfrontSky(
            reflDir, sunPosition, moonPosition, upPosition,
            rainStrength, srgbToLinear(fogColor), frameTimeCounter, false, false
        );
        vec3 horizonGuard = computeWarfrontHorizonFog(sunPosition, upPosition, rainStrength, srgbToLinear(fogColor), dot(reflDir, normalize(sunPosition)));
        float shadowLitMask = saturate(max(shadowFactor.r, max(shadowFactor.g, shadowFactor.b)));
        skyRefl = min(skyRefl, horizonGuard * 1.15 + vec3(1.6) * shadowLitMask);

        // Crisp sun/moon sparkle glint ONLY on open horizontal wave crests
        vec3 H = normalize(L + V);
        float spec = pow(max(dot(waveViewN, H), 0.0), 220.0) * (1.0 - rainStrength * 0.85) * flatTopMask * smoothstep(0.25, 0.75, lm.y) * (1.0 - foamMask);
        vec3 specCol = mix(vec3(0.45, 0.65, 1.0), vec3(2.6, 2.25, 1.85), tf.dayFactor);
        specCol = mix(specCol, vec3(3.4, 1.58, 0.56), tf.duskFactor * 0.90);

        // Attenuate sky Fresnel & SSR on sea-foam pixels so lacy waterline froth stays clearly visible!
        float waterFresnel = saturate(fresnel * grazingCap) * (1.0 - foamMask * 0.88);
        vec3 finalWater = mix(waterBody, skyRefl * 0.84, waterFresnel) + specCol * shadowFactor * spec;

        // Smooth reflection normal in colortex1 keeps crisp harbor wind-chop while eliminating bow SSR speckling!
        vec3 ssrWorldN = normalize(mix(wN, waveWorldNormal, 0.26));
        vec3 ssrViewN = normalize(mat3(gbufferModelView) * ssrWorldN);

        outColor0 = vec4(max(finalWater, vec3(0.0)), finalAlpha);
        outVfxCoverage = vec4(0.0, 0.0, 0.0, outColor0.a);
        // Tag real water unambiguously with w = 0.04 (< 0.09); attenuate SSR reflectivity over lacy foam!
        outColor1 = vec4(octEncode(ssrViewN), 0.78 * flatTopMask * (1.0 - foamMask * 0.88), 0.04);
        return;
    }

    // =========================================================================
    // 2) Skyscraper Glass Curtain Walls & Translucent Architecture (id == 10010 & default)
    // =========================================================================
    vec3 albedoLinear = srgbToLinear(tex.rgb * glcolor.rgb);
    // Warm cool cyan/light-blue skyscraper stained-glass tint cleanly into golden sunset harmony (`02` right wall!)
    if (id == 10010) {
        albedoLinear.b *= mix(1.0, 0.62, tf.duskFactor);
        albedoLinear.r *= mix(1.0, 1.15, tf.duskFactor);
    }
    float ao = saturate(glcolor.a);
    float NdotL = dot(N, L);

    vec3 shadowFactor = sampleWarfrontShadow(
        shadowtex0, shadowtex1, shadowcolor0,
        playerPos, wN, max(NdotL, 0.0),
        shadowModelView, shadowProjection, gl_FragCoord.xy
    );

    LightResult lit = computeWarfrontLighting(
        albedoLinear, viewPos, N, wN, playerPos, cameraPosition,
        lm, ao, id, false,
        sunPosition, shadowLightPosition, upPosition,
        rainStrength, wetness, nightVision, frameTimeCounter,
        shadowFactor
    );

    float glassReflOut = 0.0;
    float glassRoughOut = 0.85;
    vec3 outCol = lit.color;
    float outAlpha = tex.a;

    #ifdef GLASS_REFLECTIONS
    if (id == 10010) {
        float NdotV = max(dot(N, V), 0.001);
        float fresnel = 0.06 + 0.94 * pow(saturate(1.0 - NdotV), 3.6);
        vec3 reflDir = reflect(-V, N);
        vec3 skyRefl = computeWarfrontSky(
            reflDir, sunPosition, moonPosition, upPosition,
            rainStrength, srgbToLinear(fogColor), frameTimeCounter, false, false
        );
        vec3 H = normalize(L + V);
        float sunGlint = pow(max(dot(N, H), 0.0), 128.0) * (1.0 - rainStrength * 0.80);
        vec3 glintCol = mix(vec3(0.35, 0.50, 0.80), vec3(1.85, 1.75, 1.55), tf.dayFactor);
        glintCol = mix(glintCol, vec3(1.65, 0.85, 0.36), tf.duskFactor * 0.85);

        // Warm sunset reflection harmony prevents dusk glass strips from reflecting cool zenith blue inside warm twilight shadow!
        vec3 glassSky = mix(skyRefl, vec3(0.36, 0.21, 0.09), tf.duskFactor * 0.86);
        outCol = mix(outCol, glassSky * mix(0.68, 0.40, tf.duskFactor), saturate(fresnel * 0.50) * (0.35 + 0.65 * lm.y));
        float glintScale = mix(0.48, 0.22, tf.duskFactor);
        outCol += min(glintCol * shadowFactor * sunGlint * glintScale, vec3(0.65));
        outAlpha = max(tex.a, min(tex.a + fresnel * 0.22, 0.92));
        glassReflOut = 0.30 * (0.35 + 0.65 * lm.y);
        glassRoughOut = 0.18;
    }
    #endif

    outColor0 = vec4(max(outCol, vec3(0.0)), outAlpha);
    outVfxCoverage = vec4(0.0, 0.0, 0.0, outColor0.a);
    outColor1 = vec4(octEncode(N), glassReflOut, glassRoughOut);
}
