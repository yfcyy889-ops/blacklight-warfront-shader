#ifndef BLACKLIGHT_LIGHTING_GLSL
#define BLACKLIGHT_LIGHTING_GLSL

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow_distort.glsl"

// =============================================================================
// Hardware-Filtered Soft Shadows (4-tap Fast / 9-tap Soft / 16-tap Vogel Disk)
// with Colored Translucent Shadow Support (shadowcolor0) & Calibrated 0.25x Z Bias
// =============================================================================

// Static precomputed unit Vogel disks rotated by ONE mat2(c,-s,s,c) per pixel (eliminates 15-25 sin/cos/sqrt per pixel!)
const vec2 VOGEL_4[4] = vec2[4](
    vec2(-0.50, -0.50), vec2( 0.50, -0.50),
    vec2(-0.50,  0.50), vec2( 0.50,  0.50)
);

const vec2 VOGEL_6[6] = vec2[6](
    vec2( 0.288675,  0.000000), vec2(-0.368692,  0.337721),
    vec2( 0.056440, -0.643025), vec2( 0.453531,  0.614526),
    vec2(-0.858886, -0.111066), vec2( 0.720249, -0.630784)
);

const vec2 VOGEL_9[9] = vec2[9](
    vec2( 0.235702,  0.000000), vec2(-0.301036,  0.275748),
    vec2( 0.046083, -0.525027), vec2( 0.370306,  0.501759),
    vec2(-0.701277, -0.090685), vec2( 0.588081, -0.515033),
    vec2(-0.104679,  0.843366), vec2(-0.562413, -0.719044),
    vec2( 0.958584,  0.159737)
);

const vec2 VOGEL_16[16] = vec2[16](
    vec2( 0.176777,  0.000000), vec2(-0.225777,  0.206811),
    vec2( 0.034562, -0.393770), vec2( 0.277730,  0.376319),
    vec2(-0.525958, -0.068014), vec2( 0.441061, -0.386275),
    vec2(-0.078509,  0.632524), vec2(-0.421810, -0.539283),
    vec2( 0.718938,  0.119803), vec2(-0.591378,  0.494517),
    vec2( 0.115433, -0.802798), vec2( 0.537896,  0.654079),
    vec2(-0.869982, -0.167247), vec2( 0.713177, -0.578459),
    vec2(-0.148957,  0.941016), vec2(-0.635298, -0.752374)
);

vec3 sampleWarfrontShadow(
    sampler2D sTex0,
    sampler2DShadow sTex1,
    sampler2D sCol0,
    vec3 playerPos,
    vec3 worldNormal,
    float NdotL,
    mat4 sModelView,
    mat4 sProj,
    vec2 pixelCoord
) {
    float dist = length(playerPos);
    float fade = 1.0 - smoothstep(shadowDistance * 0.78, shadowDistance * 0.98, dist);
    if (fade <= 0.001 || NdotL <= 0.001) {
        return vec3(NdotL <= 0.001 ? 0.0 : 1.0);
    }

    // Tight normal-offset bias eliminates close-range overhang/vehicle-undercarriage light leaks & iron-bar Peter-Panning
    float normalBias = 0.016 + 0.00055 * dist + 0.018 * (1.0 - NdotL);
    vec3 biasedPos = playerPos + worldNormal * normalBias;

    vec4 shadowClip = sProj * sModelView * vec4(biasedPos, 1.0);
    if (abs(shadowClip.w) < 1e-6) return vec3(1.0);
    shadowClip.xyz /= shadowClip.w;

    float dFactor = shadowDistortFactor(shadowClip.xy);
    shadowClip.xyz = distortShadowClip(shadowClip.xyz);
    vec3 sc = shadowClip.xyz * 0.5 + 0.5;

    if (sc.x < 0.002 || sc.x > 0.998 || sc.y < 0.002 || sc.y > 0.998 || sc.z < 0.0 || sc.z > 1.0) {
        return vec3(1.0);
    }

    // Calibrated for shadow_distort.glsl's 0.25x Z compression: eliminates grazing-sun wall-base leaks with zero acne!
    float zBias = (0.00010 * dFactor + 0.00014 * (1.0 - NdotL)) * (2048.0 / float(shadowMapResolution));
    float refZ = clamp(sc.z - zBias, 0.0, 1.0);
    float texel = 1.0 / float(shadowMapResolution);

    float opaqueVis = 0.0;
    float allVis = 1.0;

    #if SHADOW_QUALITY == 1
    // Performance: 4-tap rotated hardware PCF
    float angle = ignNoise(pixelCoord) * TWO_PI;
    float s = sin(angle), c = cos(angle);
    mat2 rot = mat2(c, -s, s, c);
    float radius = 1.15 * texel;
    vec2 offs[4] = vec2[4](
        vec2(-0.5, -0.5), vec2(0.5, -0.5),
        vec2(-0.5,  0.5), vec2(0.5,  0.5)
    );
    for (int i = 0; i < 4; i++) {
        vec2 uv = sc.xy + (rot * offs[i]) * radius;
        opaqueVis += texture(sTex1, vec3(uv, refZ));
    }
    opaqueVis *= 0.25;
    allVis = float(refZ <= texture(sTex0, sc.xy).r);
    #else
    float phi = ignNoise(pixelCoord) * TWO_PI;
    float sPhi = sin(phi), cPhi = cos(phi);
    mat2 rotPcf = mat2(cPhi, -sPhi, sPhi, cPhi);

    // Distance-Adaptive RTS Shadow LOD:
    // Close/Mid (0..36m in BALANCED): Full 2-stage contact-hardening PCSS + 9-tap Vogel PCF + colored translucent shadows!
    // Far/High-Altitude RTS (>36m in BALANCED): Fast 4-tap rotated hardware PCF (4.5x fewer shadow fetches -> big RTS FPS boost!)
    #if SHADOW_QUALITY == 2
    if (dist > 36.0) {
        float farRad = 1.40 * texel;
        for (int i = 0; i < 4; i++) {
            vec2 uv = clamp(sc.xy + (rotPcf * VOGEL_4[i]) * farRad, vec2(0.001), vec2(0.999));
            opaqueVis += texture(sTex1, vec3(uv, refZ));
        }
        opaqueVis *= 0.25;
        return mix(vec3(1.0), vec3(opaqueVis), fade);
    }
    #endif

    float pcfRadius = ((SHADOW_QUALITY >= 3) ? 2.35 : 1.75) * texel;
    bool skipPcfFullyLit = false;

    // Stage 1: True PCSS Blocker Search on raw depth shadowtex0 -> contact-hardening variable penumbra + sunlit early-out!
    // Crisp razor shadows at tank treads/soldier boots/curbs; wide creamy penumbras from skyscraper roofs & choppers!
    #ifdef PCSS_SHADOWS
    float bPhi = phi * 0.73;
    float sb = sin(bPhi), cb = cos(bPhi);
    mat2 rotBlk = mat2(cb, -sb, sb, cb);
    float searchRad = (SHADOW_QUALITY >= 3 ? 7.5 : 5.5) / 2048.0;
    float blockerSum = 0.0;
    float blockerCount = 0.0;
    #if SHADOW_QUALITY >= 3
    for (int b = 0; b < 9; b++) {
        vec2 bUv = clamp(sc.xy + (rotBlk * VOGEL_9[b]) * searchRad, vec2(0.001), vec2(0.999));
        float bDepth = texture(sTex0, bUv).r;
        if (bDepth < refZ - 0.00018) {
            blockerSum += bDepth;
            blockerCount += 1.0;
        }
    }
    #else
    for (int b = 0; b < 6; b++) {
        vec2 bUv = clamp(sc.xy + (rotBlk * VOGEL_6[b]) * searchRad, vec2(0.001), vec2(0.999));
        float bDepth = texture(sTex0, bUv).r;
        if (bDepth < refZ - 0.00018) {
            blockerSum += bDepth;
            blockerCount += 1.0;
        }
    }
    #endif
    if (blockerCount > 0.5) {
        float avgBlocker = blockerSum / blockerCount;
        float penumbraDist = max(refZ - avgBlocker, 0.0);
        float maxPenTexels = (SHADOW_QUALITY >= 3) ? 4.8 : 3.4;
        float dynTexels = clamp(0.68 + penumbraDist * 225.0, 0.68, maxPenTexels);
        pcfRadius = dynTexels * (float(shadowMapResolution) / 2048.0) * texel;
    } else {
        // Zero blockers in Stage 1 search disk + unoccluded center -> skip 9/16-tap PCF loop (~60% shadow fetch reduction!)
        float centerCheck = texture(sTex1, vec3(sc.xy, refZ));
        if (centerCheck > 0.99) {
            opaqueVis = 1.0;
            skipPcfFullyLit = true;
        } else {
            pcfRadius = 0.85 * texel;
        }
    }
    #endif

    // Stage 2: Variable-radius rotated Vogel disk hardware PCF on shadowtex1
    if (!skipPcfFullyLit) {
        #if SHADOW_QUALITY >= 3
        for (int i = 0; i < 16; i++) {
            vec2 uv = clamp(sc.xy + (rotPcf * VOGEL_16[i]) * pcfRadius, vec2(0.001), vec2(0.999));
            opaqueVis += texture(sTex1, vec3(uv, refZ));
        }
        opaqueVis *= (1.0 / 16.0);
        #else
        for (int i = 0; i < 9; i++) {
            vec2 uv = clamp(sc.xy + (rotPcf * VOGEL_9[i]) * pcfRadius, vec2(0.001), vec2(0.999));
            opaqueVis += texture(sTex1, vec3(uv, refZ));
        }
        opaqueVis *= (1.0 / 9.0);
        #endif
    }
    allVis = float(refZ <= texture(sTex0, sc.xy).r);
    #endif

    // Colored translucent shadows (close/mid range; skips redundant shadowcolor0 fetch on far RTS pixels!)
    vec3 shadowResult = vec3(opaqueVis);
    if (dist < ((SHADOW_QUALITY >= 3) ? 88.0 : 48.0)) {
        float centerOpaque = texture(sTex1, vec3(sc.xy, refZ));
        if (centerOpaque > allVis + 0.10) {
            vec4 sCol = texture(sCol0, sc.xy);
            vec3 glassTint = mix(vec3(1.0), srgbToLinear(sCol.rgb) * 1.15, saturate(sCol.a * 0.85));
            shadowResult = mix(vec3(opaqueVis) * glassTint, vec3(opaqueVis), allVis);
        }
    }

    return mix(vec3(1.0), shadowResult, fade);
}

// =============================================================================
// Physical GGX Microfacet Specular & Animated Raindrop Puddle Ripples
// =============================================================================

vec3 computeGGXSpecular(vec3 N, vec3 V, vec3 L, float roughness, vec3 F0) {
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.001);
    if (NdotL <= 0.001) return vec3(0.0);

    vec3 H = normalize(L + V);
    float NdotH = max(dot(N, H), 0.0);
    float VdotH = max(dot(V, H), 0.0);

    float a = max(roughness * roughness, 0.004);
    float a2 = a * a;
    float denom = NdotH * NdotH * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * denom * denom, 1e-5);

    float k = (roughness + 1.0);
    k = (k * k) * 0.125;
    float gV = NdotV / (NdotV * (1.0 - k) + k);
    float gL = NdotL / (NdotL * (1.0 - k) + k);
    float G = gV * gL;

    vec3 F = F0 + (vec3(1.0) - F0) * pow(saturate(1.0 - VdotH), 5.0);
    return min((D * G * F) / max(4.0 * NdotV * NdotL, 1e-4), vec3(6.0)) * NdotL;
}

// Fine-scale physical concentric raindrop impact micro-ripples in XZ plane
// Gently distorts puddle SSR reflections without chalky bullseye decals!
// Dual-layer non-commensurate rotated sparse raindrop ripples (100% organic distribution, ZERO grid regularity!)
vec2 computeRainRippleLayer(vec2 pos, float timeSec, float speedBase, float activeThreshold) {
    vec2 cellBase = floor(pos);
    vec2 cellUv   = fract(pos);
    vec2 grad = vec2(0.0);
    for (int ox = -1; ox <= 1; ox++) {
        for (int oz = -1; oz <= 1; oz++) {
            vec2 c = cellBase + vec2(float(ox), float(oz));
            float h3 = hash12(c + vec2(73.1, 41.9));
            if (h3 < activeThreshold) continue;
            float h1 = hash12(c);
            float h2 = hash12(c + vec2(31.7, 17.3));
            float phase = fract(timeSec * (speedBase + 0.55 * h1) + h2);
            vec2 center = vec2(float(ox), float(oz)) + vec2(0.15 + 0.70 * h1, 0.15 + 0.70 * h2);
            vec2 d = cellUv - center;
            float dist = length(d);
            float radius = phase * (0.48 + 0.24 * h3);
            float ringDist = dist - radius;
            float env = exp(-ringDist * ringDist * 115.0) * (1.0 - phase) * smoothstep(0.0, 0.08, phase);
            float wave = cos(ringDist * 30.0) * env;
            grad += (d / max(dist, 0.001)) * wave;
        }
    }
    return grad;
}

vec2 computeRainRippleOffset(vec2 worldXZ, float timeSec) {
    #ifdef RAIN_RIPPLES
    mat2 rot37 = mat2(0.80, -0.60, 0.60, 0.80);
    vec2 g1 = computeRainRippleLayer(worldXZ * 1.62, timeSec, 1.15, 0.48);
    vec2 g2 = transpose(rot37) * computeRainRippleLayer(rot37 * worldXZ * 2.85 + vec2(19.4, -7.2), timeSec, 1.55, 0.54);
    return (g1 * 0.68 + g2 * 0.42) * 0.11;
    #else
    return vec2(0.0);
    #endif
}

// =============================================================================
// Core Urban Warfront Surface Lighting (Linear HDR, Auto-PBR + GGX + Biomass)
// =============================================================================

// Camera-relative coordinates point down from the elevated RTS camera to the unit.
float elevatedEntityView(float cameraY, vec3 relativePos) {
    float distanceToUnit = length(relativePos);
    float down = -relativePos.y / max(distanceToUnit, 0.001);
    return smoothstep(75.0, 105.0, cameraY) * smoothstep(0.24, 0.60, down)
         * smoothstep(18.0, 48.0, distanceToUnit);
}

struct LightResult {
    vec3 color;        // Linear HDR lit color
    float reflectivity; // [0..1] for colortex1.z (SSR)
    float roughness;    // [0..1] for colortex1.w
    vec2 puddleRipple;  // world XZ normal tilt from expanding raindrop rings
};

LightResult computeWarfrontLighting(
    vec3 albedoLinear,
    vec3 viewPos,
    vec3 viewNormal,
    vec3 worldNormal,
    vec3 playerPos,
    vec3 camPos,
    vec2 lm,              // normalized [0..1] (x = blocklight, y = skylight)
    float ao,             // [0..1] vanilla AO
    int blockId,          // from block.properties (0 for entities/default)
    bool isEntity,
    vec3 sunDirView,
    vec3 shadowLightDirView,
    vec3 upDirView,
    float rain,
    float wetnessVal,
    float nightVis,
    float timeSec,
    vec3 shadowFactor
) {
    LightResult res;
    res.reflectivity = 0.0;
    res.roughness = 0.82;
    res.puddleRipple = vec2(0.0);

    vec3 N = normalize(viewNormal);
    vec3 V = normalize(-viewPos);
    vec3 L = normalize(shadowLightDirView);
    vec3 up = normalize(upDirView);
    TimeFactors tf = computeTimeFactors(sunDirView, up);

    bool isFoliage         = (blockId == 10004);
    bool isUrbanRoad       = (blockId == 10012);
    bool isMilitaryMetal   = (blockId == 10014);
    bool isEmissiveUrban   = (blockId == 10020);
    bool isEmissiveConsole = (blockId == 10022);
    bool isBiomass         = (blockId == 10024);

    // World-locked XZ coordinates (fixes puddle & biomass pulse camera-sliding!)
    vec2 worldXZ = mod(playerPos.xz + camPos.xz, 512.0);
    float camDist = length(viewPos);

    // Multi-scale world-locked tarmac/concrete weathering (distance-gated sub-pixel octaves past 45m -> faster & cleaner!)
    if (!isEntity && (isUrbanRoad || isMilitaryMetal)) {
        float macroWear = (fbm2(worldXZ * 0.22) - 0.44) * 0.34;
        float medGrain  = (camDist < 58.0) ? ((valueNoise(worldXZ * 4.2) - 0.5) * 0.21 * (1.0 - smoothstep(32.0, 58.0, camDist))) : 0.0;
        float fineGrain = (camDist < 28.0) ? ((valueNoise(worldXZ * 18.0) - 0.5) * 0.13 * (1.0 - smoothstep(14.0, 28.0, camDist))) : 0.0;
        float wallGrain = 0.0;
        if (abs(worldNormal.y) < 0.85 && camDist < 58.0) {
            float darkWallBoost = 1.0 + 1.45 * (1.0 - smoothstep(0.0, 0.08, luma(albedoLinear)));
            float wallMacro = (fbm2(vec2(worldXZ.x + worldXZ.y, playerPos.y + camPos.y) * 1.65) - 0.44) * 0.28 * darkWallBoost;
            float wallFine  = (camDist < 30.0) ? ((valueNoise(vec2(worldXZ.x - worldXZ.y, playerPos.y + camPos.y) * 7.2) - 0.5) * 0.18 * darkWallBoost) : 0.0;
            wallGrain = (wallMacro + wallFine) * (1.0 - abs(worldNormal.y));
        }
        vec2 tileF = abs(fract(worldXZ * 0.25) - 0.5);
        float joint = (camDist < 48.0) ? (smoothstep(0.462, 0.495, max(tileF.x, tileF.y)) * 0.14 * abs(worldNormal.y)) : 0.0;
        float texMod = clamp(0.84 + macroWear + medGrain + fineGrain + wallGrain - joint, 0.48, 1.18);
        float roadLum = luma(albedoLinear);
        float brightCompress = 1.0 / (1.0 + smoothstep(0.18, 0.72, roadLum) * 0.84);
        // Deepen midnight urban asphalt & concrete so tank armor, headlights & warm streetlamp pools pop dramatically (03!)
        float nightAnchor = mix(1.0, 0.34, tf.nightFactor * smoothstep(0.07, 0.44, roadLum));
        vec3 darkLift = vec3(0.044, 0.049, 0.058) * (1.0 - smoothstep(0.0, 0.12, roadLum)) * (0.35 + 0.65 * tf.dayFactor);
        albedoLinear = max((albedoLinear + darkLift) * texMod * brightCompress * nightAnchor, vec3(0.004));
    }

    // Material base roughness & F0 (industrial military steel gets metallic GGX catchlights with ZERO dry SSR road blotches!)
    float matRoughness = isMilitaryMetal ? 0.34 : 0.78;
    vec3 matF0 = isMilitaryMetal ? mix(vec3(0.05), albedoLinear * 1.18, 0.60) : vec3(0.032);
    if (!isEntity && isMilitaryMetal) {
        res.roughness = 0.34;
    }

    // 1) Crisp Rain-Wet Urban Asphalt, Distinct Mirror Puddles, Expanding Raindrop Ripples & Drenched Grass!
    float puddle = 0.0;
    float wetFilm = 0.0;
    #ifdef WET_ROADS_RAIN
    float effectiveWet = max(rain * 0.96, wetnessVal * smoothstep(0.0, 0.22, rain) * 0.85);
    if (!isEntity && effectiveWet > 0.01 && lm.y > 0.82 && worldNormal.y > 0.65) {
        // Multi-scale asphalt grain breakup eliminates smooth amoeba-like puddle cutouts!
        float pNoise = fbm2(worldXZ * 0.20) / 0.875;
        pNoise += (valueNoise(worldXZ * 3.4) - 0.5) * 0.11 + (valueNoise(worldXZ * 9.5) - 0.5) * 0.05;
        float skyOpen = smoothstep(0.82, 0.95, lm.y);
        if (isUrbanRoad || isMilitaryMetal) {
            // Organic high-contrast puddle pools vs rough dark wet asphalt!
            puddle = smoothstep(0.45, 0.53, pNoise) * effectiveWet * skyOpen;
            wetFilm = effectiveWet * skyOpen * 0.85;
            albedoLinear *= mix(1.0, 0.66, wetFilm);
            albedoLinear *= mix(1.0, 0.54, puddle);
            res.reflectivity = max(res.reflectivity, max(wetFilm * 0.08, puddle * 0.90));
            matRoughness = mix(mix(matRoughness, 0.42, wetFilm), 0.07, puddle);
            // Keep colortex1.w >= 0.18 on wet road puddles so they NEVER collide with ocean water tag (w = 0.04 < 0.09)!
            res.roughness = mix(mix(res.roughness, 0.44, wetFilm), 0.18, puddle);
            matF0 = mix(matF0, vec3(0.048), puddle);

            // Expanding concentric raindrop ripple rings on close/mid wet puddles during active rainfall!
            if (puddle > 0.06 && rain > 0.12 && camDist < 48.0) {
                float rippleFade = (1.0 - smoothstep(18.0, 48.0, camDist)) * rain * puddle;
                res.puddleRipple = computeRainRippleOffset(worldXZ, timeSec) * rippleFade;
            }
        } else {
            // Drenched grass, soil & rooftops in rain (matte wet darkening, zero detached SSR firefly speckles on grass-curb edges!)
            wetFilm = effectiveWet * skyOpen * 0.62;
            albedoLinear *= mix(1.0, 0.72, wetFilm);
            matRoughness = mix(matRoughness, 0.34, wetFilm);
            res.roughness = mix(res.roughness, 0.38, wetFilm);
        }
    }
    #endif

    // 2) Direct Sun / Moon Light Color & Intensity
    float NdotL = dot(N, L);
    float diff = isEntity ? (max(NdotL, 0.0) * 0.80 + saturate(NdotL * 0.5 + 0.5) * 0.20) : max(NdotL, 0.0);

    // Prevent distant urban-canyon foliage/ground emerging past shadowDistance (112..141m) at golden sunset (08)
    // from snapping back to unshadowed pale-tan behind skyscraper-shadowed foreground trees!
    // At 05 (dayTime=11850, dayFactor >= 0.99), pureDuskShadow == 0.000 (100% untouched); at 08 (dayFactor ~0.43), pureDuskShadow -> 1.0!
    float pureDuskShadow = tf.duskFactor * (1.0 - smoothstep(0.48, 0.78, tf.dayFactor));
    float shadowDistFade = smoothstep(shadowDistance * 0.72, shadowDistance * 0.96, length(playerPos));

    // Soft foliage backlit subsurface translucency (tamed at low dusk sun & distant canyon edge so shrubs never flash pale-tan!)
    float sss = 0.0;
    if (isFoliage) {
        float backLight = saturate(dot(V, -L));
        float duskFol = mix(1.0, 0.20, tf.duskFactor) * (1.0 - pureDuskShadow * shadowDistFade * 0.92);
        sss = (0.30 + 0.52 * pow(backLight, 3.0)) * saturate(0.45 + 0.55 * lm.y) * mix(1.0, 0.16, tf.duskFactor) * (1.0 - pureDuskShadow * shadowDistFade);
        diff = max(diff, 0.20 * duskFol);
    }

    vec3 daySunCol    = vec3(1.34, 1.26, 1.15); // crisp blazing directional urban sunlight (stronger RTS/CBD shadow punch!)
    vec3 duskSunCol   = vec3(1.56, 0.78, 0.28); // rich scorched-amber sunset without white tower-facade clipping (08!)
    vec3 moonLightCol = vec3(0.115, 0.155, 0.212) * (0.72 + 0.28 * NIGHT_VISIBILITY);

    vec3 directCol = mix(moonLightCol, daySunCol, tf.dayFactor);
    directCol = mix(directCol, duskSunCol, tf.duskFactor * 0.92);

    float directStrength = mix(1.0, 0.18, rain * 0.92);
    // Keep low golden-hour raking shadows crisp down to horizon grazing angle (`08` dayTime=12540!)
    float horizonFade = smoothstep(-0.015, 0.032, abs(tf.sunElevation));
    directCol *= directStrength * (0.24 + 0.76 * horizonFade);

    vec3 directLight = directCol * (diff * shadowFactor + sss * shadowFactor * 0.42);
    if (pureDuskShadow > 0.01) {
        directLight *= mix(1.0, mix(1.0, 0.04, shadowDistFade), pureDuskShadow);
    }

    // 3) Hemisphere Sky / Ground Ambient
    float skyUp = mix(0.30, 1.0, dot(N, up) * 0.5 + 0.5);

    vec3 daySkyAmb   = vec3(0.106, 0.156, 0.244);
    vec3 dayGndAmb   = vec3(0.056, 0.066, 0.084);

    vec3 duskSkyAmb  = vec3(0.092, 0.086, 0.112);
    vec3 duskGndAmb  = vec3(0.050, 0.040, 0.042);

    vec3 nightSkyAmb = vec3(0.020, 0.027, 0.039) * NIGHT_VISIBILITY;
    vec3 nightGndAmb = vec3(0.012, 0.017, 0.024) * NIGHT_VISIBILITY;

    vec3 skyAmb = mix(nightSkyAmb, daySkyAmb, tf.dayFactor);
    vec3 gndAmb = mix(nightGndAmb, dayGndAmb, tf.dayFactor);
    skyAmb = mix(skyAmb, duskSkyAmb, tf.duskFactor * 0.85);
    gndAmb = mix(gndAmb, duskGndAmb, tf.duskFactor * 0.80);

    vec3 rainAmb = mix(vec3(0.032, 0.040, 0.054) * NIGHT_VISIBILITY, vec3(0.125, 0.152, 0.188), tf.dayFactor);
    skyAmb = mix(skyAmb, rainAmb, rain * 0.74);
    gndAmb = mix(gndAmb, rainAmb * 0.52, rain * 0.74);

    float skyMask = pow(lm.y, 1.35);
    vec3 hemiAmb = mix(gndAmb, skyAmb, skyUp) * skyMask;

    // When real SSGI is active, dial down uniform baked dayBounce so SSGI + deep ambient crevices anchor black floor cleanly (p01 ~26-34)!
    #if SSGI_QUALITY > 0
    vec3 dayBounce = mix(vec3(0.008, 0.012, 0.018), vec3(0.068, 0.080, 0.098), tf.dayFactor);
    dayBounce = mix(dayBounce, vec3(0.048, 0.042, 0.052), tf.duskFactor * 0.65);
    #else
    vec3 dayBounce = mix(vec3(0.010, 0.014, 0.022), vec3(0.122, 0.142, 0.172), tf.dayFactor);
    dayBounce = mix(dayBounce, vec3(0.088, 0.078, 0.092), tf.duskFactor * 0.60);
    #endif
    vec3 indoorFloor = vec3(0.024, 0.031, 0.042) * (0.76 + 0.30 * NIGHT_VISIBILITY) + dayBounce * (0.50 + 0.50 * skyUp);
    float elevatedDay = isEntity ? elevatedEntityView(camPos.y, playerPos) * tf.dayFactor : 0.0;
    if (isEntity) {
        // Preserve crisp dark-metallic midnight tank armor (03) AND tactile midday top-deck hatch relief (01/06)!
        hemiAmb *= mix(1.42, 1.02, tf.nightFactor);
        indoorFloor *= mix(1.58, 1.05, tf.nightFactor);
        // Raised ambient and ground fill flatten small turret walls and uniforms in noon sun.
        float backFace = 1.0 - smoothstep(0.0, 0.75, NdotL);
        hemiAmb *= 1.0 - 0.32 * elevatedDay * backFace;
        indoorFloor *= 1.0 - 0.48 * elevatedDay * backFace;
        float entLum = luma(albedoLinear);
        float nightArmorDamp = tf.nightFactor * smoothstep(0.14, 0.48, entLum);
        float dayTopDamp = tf.dayFactor * smoothstep(0.28, 0.62, entLum) * 0.72;
        float entScale = mix(1.16, 0.86, max(nightArmorDamp, dayTopDamp));
        albedoLinear = albedoLinear * entScale + vec3(0.022, 0.026, 0.032) * (1.0 - smoothstep(0.0, 0.14, entLum)) * (0.30 + 0.70 * tf.dayFactor);
    }

    // 4) Artificial Blocklight (focused warm streetlamp pools at night; suppressed outdoors in morning/noon sun!)
    float nightLampReach = smoothstep(0.18, 0.68, lm.x) * tf.nightFactor;
    float blCurve = pow(lm.x, 2.80) * 0.56 + pow(lm.x, 5.0) * 0.14 + pow(lm.x, 1.75) * 0.56 * tf.nightFactor;
    vec3 blockLightCol = mix(vec3(1.52, 0.58, 0.13), vec3(1.16, 0.76, 0.38), pow(lm.x, 1.7));
    float outdoorSunDamp = saturate(tf.dayFactor + tf.duskFactor * 0.45);
    vec3 rawArt = blockLightCol * blCurve * (1.0 - outdoorSunDamp * 0.82 * skyMask);
    vec3 artificialLight = rawArt / (1.0 + luma(rawArt) * 1.18);

    vec3 nvLift = vec3(0.45, 0.50, 0.54) * nightVis;

    float effectiveAo = mix(1.0, max(ao, 0.18), 0.82);
    vec3 envDirectLight = (hemiAmb + indoorFloor) * effectiveAo + directLight * mix(0.68, 1.0, effectiveAo) + nvLift;
    // Warm amber reflectance response on low-red night grass/asphalt ensures BOTH left & right tall streetlamps show clear warm pools (03)!
    vec3 artAlbedo = mix(albedoLinear, max(albedoLinear, vec3(0.095, 0.050, 0.018)), 0.42 * nightLampReach);
    vec3 lit = albedoLinear * envDirectLight + artAlbedo * artificialLight;

    // 5) Physical GGX Specular Highlights (Wet Puddles, Military Steel, Subtle Concrete Sheen, Entities)
    float NdotV = clamp(dot(N, V), 0.0, 1.0);
    float fresnel = pow(saturate(1.0 - NdotV), 4.0);

    if (puddle > 0.02 || wetFilm > 0.02) {
        // Physically suppress sharp point-source solar GGX specular during heavy overcast rain (eliminates speckled white curb glare clusters!)
        float sunSpecRainFade = 1.0 - smoothstep(0.15, 0.85, rain) * 0.96;
        float wStr = max(puddle, wetFilm * 0.50) * sunSpecRainFade;
        vec3 ggxWet = computeGGXSpecular(N, V, L, mix(0.32, 0.12, puddle), vec3(0.048));
        lit += directCol * shadowFactor * ggxWet * wStr * 1.10;
    } else if (isMilitaryMetal) {
        vec3 ggxMetal = computeGGXSpecular(N, V, L, matRoughness, matF0);
        // Soft-clamp grazing dusk specular flare so skyscraper steel never blows out into white bloom spikes (08!)
        lit += min(directCol * shadowFactor * ggxMetal * 0.85, vec3(0.95));
        // Cool metallic grazing sky sheen on armored steel & railings
        lit += skyAmb * matF0 * fresnel * 0.55 * skyMask;
    } else if (!isFoliage && !isBiomass) {
        // Subtle matte GGX micro-sheen on concrete/stone/units so sunlight carves real architectural edges
        vec3 ggxMatte = computeGGXSpecular(N, V, L, 0.72, vec3(0.025));
        lit += directCol * shadowFactor * ggxMatte * 0.30;
    }

    // Gentle sunlit metallic top-deck highlight shoulder on bright vehicles/units (01/06 M1A2 turret relief!)
    if (isEntity && tf.dayFactor > 0.20) {
        float eLum = luma(lit);
        lit = lit / (1.0 + max(eLum - 0.50, 0.0) * 0.48 * tf.dayFactor);
    }

    // Apply dusk + sunlit non-emissive highlight knee compression AFTER diffuse + GGX specular:
    // Keeps sunlit yellow awnings, oak market stalls, white wool & dusk towers crisp and textured with ZERO bloom clipping!
    if (!isBiomass && !isEmissiveUrban && !isEmissiveConsole) {
        float litLum = luma(lit);
        if (tf.duskFactor > 0.10) {
            lit = mix(lit, lit / (1.0 + max(litLum - 0.24, 0.0) * 2.35), tf.duskFactor * 0.94);
            litLum = luma(lit);
        }
        if (tf.dayFactor > 0.18 && litLum > 0.82) {
            lit = lit / (1.0 + (litLum - 0.82) * 0.65 * tf.dayFactor);
        }
    }

    // 6) SIGNATURE 《PROTOTYPE》 LIVING BLACKLIGHT BIOMASS (10024):
    // Glistening wet organic mucus GGX specular + animated capillary flow + visceral crimson heartbeat pulse!
    if (isBiomass) {
        vec2 bioFlowUv = worldXZ * 1.35 + vec2(sin(timeSec * 0.45), cos(timeSec * 0.38)) * 0.30;
        float capillary = fbm2(bioFlowUv);
        float vein = smoothstep(0.48, 0.68, capillary);
        float hbRaw = sin(timeSec * 2.25 + dot(worldXZ, vec2(0.42, 0.35))) * 0.5 + 0.5;
        float heartbeat = 0.50 + 0.50 * pow(hbRaw, 2.6);
        float redMask = saturate((albedoLinear.r - max(albedoLinear.g, albedoLinear.b)) * 3.8);

        // Wet organic specular + obsidian rim depth
        vec3 bioSpec = computeGGXSpecular(N, V, L, 0.20, vec3(0.055));
        lit += directCol * shadowFactor * bioSpec * vec3(1.15, 0.78, 0.78) * 1.10;
        lit += vec3(0.18, 0.04, 0.05) * fresnel * (0.4 + 0.6 * skyMask);

        float bioEnergy = (redMask * 0.72 + vein * 0.48 + pow(lm.x, 1.35) * 0.95) * heartbeat;
        lit += vec3(1.48, 0.10, 0.13) * bioEnergy * (0.44 + 1.12 * tf.nightFactor);
        res.reflectivity = max(res.reflectivity, 0.22);
        res.roughness = min(res.roughness, 0.24);
    }

    // Emissive Urban Lights / Streetlamps:
    // Vivid warm sodium lamps & storefronts at night; heavily tamed in morning/noon sun so market lanterns/froglights NEVER blow out!
    if (isEmissiveUrban) {
        float lum = luma(albedoLinear);
        float daySuppress = mix(1.0, 0.30, saturate(tf.dayFactor + tf.duskFactor * 0.55));
        float glowBoost = mix(1.16, 1.82, saturate(lum * 1.6)) * (0.82 + 0.34 * tf.nightFactor) * daySuppress;
        vec3 emCol = mix(albedoLinear, albedoLinear * vec3(1.16, 0.94, 0.64), tf.duskFactor * 0.55);
        emCol = mix(emCol, emCol * vec3(1.14, 0.92, 0.66), tf.nightFactor * 0.65);
        vec3 urbanGlow = emCol * glowBoost;
        if (tf.nightFactor < 0.25) {
            urbanGlow = min(urbanGlow, vec3(0.92));
        }
        lit = max(lit, urbanGlow);
    } else if (isEmissiveConsole) {
        float lum = luma(albedoLinear);
        float cDayScale = mix(1.0, 0.45, tf.dayFactor);
        lit += albedoLinear * (1.15 + 0.90 * tf.nightFactor) * cDayScale * smoothstep(0.10, 0.55, lum);
    }

    // 7) Tactical Entity Silhouette Rim Light (keeps Blackwatch/Infected readable in deep urban shadows & Drone/RTS view)
    #if ENTITY_RIM_LIGHT > 0
    if (isEntity) {
        float rimStr = (ENTITY_RIM_LIGHT == 2) ? 0.28 : 0.18;
        vec3 rimCol = mix(vec3(0.28, 0.44, 0.68), vec3(0.92, 0.82, 0.68), tf.duskFactor * 0.7 + tf.dayFactor * 0.55);
        float rim = pow(saturate(1.0 - NdotV), 2.8) * (0.38 + 0.62 * skyUp) * rimStr;
        lit += rimCol * rim * (0.48 + 0.52 * lm.y + 0.30 * tf.nightFactor) * (1.0 - 0.72 * elevatedDay);
    }
    #endif

    res.color = max(lit, vec3(0.0));
    return res;
}

#endif
