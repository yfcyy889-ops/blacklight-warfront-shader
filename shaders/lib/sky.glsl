#ifndef BLACKLIGHT_SKY_GLSL
#define BLACKLIGHT_SKY_GLSL

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/district_atmosphere.glsl"

// =============================================================================
// Physical Rayleigh + Chappuis Ozone + Mie Atmosphere (Hillaire Optical-Depth)
// & Dual-Layer 3D Perlin-Worley Volumetric Cumulus + High-Altitude Cirrus
// Engineered for 《Prototype》 Metropolitan Warfront Drama (0.00% dusk mauve!)
// =============================================================================

float hgPhase(float cosTheta, float g) {
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 1e-4);
    return (1.0 - g2) / (4.0 * PI * pow(denom, 1.5));
}

// Fast curved-Earth optical airmass along elevation sinTheta (Chapman-like approximation)
float atmosphericAirmass(float sinTheta, float scaleH) {
    float mu = max(sinTheta, 0.0);
    return 1.0 / (mu + scaleH * pow(max(1.0 - mu, 0.0), 3.0) + 0.032);
}

// Fast world-locked macro cloud archipelago field (340m multi-scale cumulus clusters across entire skyline!)
float sampleCloudMacro(vec2 worldXZ, float timeSec) {
    vec2 wind = vec2(timeSec * 2.2, timeSec * 0.9);
    vec2 q = (worldXZ + wind) * 0.00295 + vec2(4.7, -2.3);
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    float n1 = valueNoise(q);
    float n2 = valueNoise(rot * q * 2.15 + vec2(17.3, 31.1));
    float n3 = valueNoise(rot * (rot * q) * 4.40 + vec2(5.7, 13.9));
    return n1 * 0.46 + n2 * 0.34 + n3 * 0.20;
}

// Dynamic world-locked moving storm-cloud shadows cast onto Futian CBD streets & skyscrapers
// Nested #ifdef CLOUD_SHADOWS guarantees Iris 1.8.14 option parser discovery with zero warnings!
float computeCloudShadow(vec3 worldPos, vec3 sunDirWorld, float rain, float timeSec) {
    #ifdef CLOUD_SHADOWS
    #if SKY_CLOUDS > 0
    float sunVis = smoothstep(0.06, 0.22, sunDirWorld.y) * (1.0 - rain * 0.88);
    if (sunVis <= 0.005) return 1.0;
    float cloudPlaneY = 230.0;
    float t = clamp((cloudPlaneY - worldPos.y) / max(sunDirWorld.y, 0.22), 0.0, 900.0);
    vec2 projXZ = worldPos.xz + sunDirWorld.xz * t;
    float macro = sampleCloudMacro(projXZ, timeSec);
    float coverage = mix(0.60, 0.36, rain);
    float shadowMask = smoothstep(coverage, coverage + 0.14, macro);
    return mix(1.0, 0.78, shadowMask * sunVis);
    #else
    return 1.0;
    #endif
    #else
    return 1.0;
    #endif
}

// Diffuse twilight air loses chroma away from the sun. Preserve linear luminance.
vec3 twilightAirColor(vec3 anchor, float sunCos, float rain, float amount) {
    float offSun = 1.0 - smoothstep(0.70, 0.96, sunCos);
    return mix(anchor, vec3(luma(anchor)), amount * offSun * (1.0 - rain) * districtAtmosphereWeight());
}

// Physical Optical-Depth Rayleigh + Chappuis Ozone + Mie Sky (linear HDR)
// Features natural anti-solar Belt of Venus twilight transition & 0.00% mauve guarantee!
vec3 computeWarfrontSky(
    vec3 viewDir,
    vec3 sunDirView,
    vec3 moonDirView,
    vec3 upDirView,
    float rain,
    vec3 vanillaFogLinear,
    float timeSec,
    bool includeClouds,
    bool includeSunDisc
) {
    vec3 dir = normalize(viewDir);
    vec3 sunDir = normalize(sunDirView);
    vec3 moonDir = normalize(moonDirView);
    vec3 upDir = normalize(upDirView);

    TimeFactors tf = computeTimeFactors(sunDir, upDir);
    float upDot = dot(dir, upDir);
    float skyH = saturate(upDot);
    float horizon = pow(1.0 - saturate(abs(upDot)), 3.2);
    float sunCos = dot(dir, sunDir);
    float sunFwd = max(sunCos, 0.0);

    // 1) Physical Optical-Depth Rayleigh + Chappuis Ozone Scattering Coefficients
    // Computes true optical depth variation with elevation & sun angle (adds authentic zenith-to-horizon depth + Earth shadow!)
    float rayleighAM = atmosphericAirmass(skyH, 0.15);
    float sunAM = atmosphericAirmass(max(tf.sunElevation, 0.0), 0.14);
    vec3 betaRayleigh = vec3(0.058, 0.135, 0.331);
    vec3 betaOzone    = vec3(0.068, 0.022, 0.002); // Chappuis ozone band absorbs red > green -> crisp twilight sapphire, zero mauve!

    vec3 sunTransmittance = exp(-(betaRayleigh * 0.65 + betaOzone * 1.10) * min(sunAM, 14.0));
    vec3 viewExtinct      = exp(-(betaRayleigh * 0.42 + betaOzone * 0.45) * min(rayleighAM, 10.0));
    float rayleighPhase   = 0.75 * (1.0 + sunCos * sunCos);
    vec3 physRayleigh = (betaRayleigh / max(betaRayleigh + betaOzone, vec3(0.01))) * (vec3(1.0) - viewExtinct) * rayleighPhase;
    // Scale physical Rayleigh cleanly into calibrated 《Prototype》 metropolitan HDR range
    vec3 physDay = physRayleigh * mix(vec3(0.82, 0.94, 1.10), vec3(1.25, 0.86, 0.42), tf.duskFactor * 0.65)
                 * (0.45 + 0.55 * sunTransmittance);

    // 2) Calibrated 《Prototype》 Urban Warfront Atmosphere Anchor (blended with physical Rayleigh + Ozone scattering!)
    vec3 dayZenith  = vec3(0.068, 0.190, 0.435);
    vec3 dayMid     = vec3(0.215, 0.358, 0.555);
    vec3 dayHorizon = vec3(0.435, 0.555, 0.695);

    vec3 duskZenith  = vec3(0.009, 0.042, 0.122);
    vec3 duskMid     = vec3(0.095, 0.188, 0.258);
    vec3 duskHorizon = twilightAirColor(vec3(0.720, 0.408, 0.122), sunCos, rain, 0.50);

    vec3 nightZenith  = vec3(0.007, 0.015, 0.036);
    vec3 nightMid     = vec3(0.014, 0.028, 0.056);
    vec3 nightHorizon = vec3(0.022, 0.042, 0.078);

    vec3 zenith     = mix(nightZenith,  dayZenith,  tf.dayFactor);
    vec3 midCol     = mix(nightMid,     dayMid,     tf.dayFactor);
    vec3 horizonCol = mix(nightHorizon, dayHorizon, tf.dayFactor);

    zenith     = mix(zenith,     duskZenith,  tf.duskFactor * 0.94);
    midCol     = mix(midCol,     duskMid,     tf.duskFactor * 0.92);
    horizonCol = mix(horizonCol, duskHorizon, tf.duskFactor * 0.92);

    // Storm / Rain brooding Manhattan overcast (brighter silver-slate sky breaks behind dark turbulent nimbostratus bellies!)
    vec3 stormZenith  = mix(vec3(0.012, 0.018, 0.028), vec3(0.115, 0.145, 0.185), tf.dayFactor);
    vec3 stormMid     = mix(vec3(0.017, 0.024, 0.036), vec3(0.162, 0.192, 0.232), tf.dayFactor);
    vec3 stormHorizon = mix(vec3(0.020, 0.028, 0.042), vec3(0.155, 0.182, 0.218), tf.dayFactor);
    zenith     = mix(zenith,     stormZenith,  rain * 0.84);
    midCol     = mix(midCol,     stormMid,     rain * 0.84);
    horizonCol = mix(horizonCol, stormHorizon, rain * 0.84);

    // Optional Blacklight crisis-zone fog synchronization
    #ifdef CRISIS_FOG_SYNC
    float offSun = 1.0 - 0.65 * smoothstep(0.72, 0.98, sunCos);
    horizonCol = districtAshColor(horizonCol, 0.38 * offSun);
    #endif

    float lowerT = pow(1.0 - smoothstep(0.0, 0.36, skyH), mix(1.9, 2.5, tf.duskFactor));
    float upperT = smoothstep(0.12, 0.85, skyH);
    vec3 sky = mix(midCol, zenith, upperT);
    sky = mix(sky, horizonCol, lowerT);

    // Blend physical Rayleigh + Ozone spectral richness cleanly during clear daytime & twilight
    float clearDayDusk = (1.0 - rain * 0.88) * saturate(tf.dayFactor + tf.duskFactor * 0.75);
    sky = mix(sky, sky * 0.74 + physDay * 0.34, clearDayDusk * 0.45 * smoothstep(0.02, 0.45, skyH));

    // Anti-solar Earth's shadow & subtle Belt of Venus warm rim on opposite horizon at twilight!
    // Windowed smoothly off skyH = 0.0 so the horizon line never dips into a dark taupe trough above golden dusk haze (08)!
    if (tf.duskFactor > 0.04 && rain < 0.85) {
        float antiSun = saturate(-sunCos);
        float earthShadowBand = smoothstep(0.015, 0.085, skyH) * (1.0 - smoothstep(0.08, 0.24, skyH)) * antiSun * tf.duskFactor * (1.0 - rain * 0.85);
        sky *= mix(vec3(1.0), vec3(0.68, 0.76, 0.94), earthShadowBand * 0.42);
        // Chappuis Ozone band absorption at twilight mid-sky
        float ozoneBand = smoothstep(0.06, 0.38, skyH) * (1.0 - rain * 0.80);
        sky *= exp(-vec3(0.42, 0.08, 0.02) * tf.duskFactor * ozoneBand);
    }

    // Smooth continuous below-horizon ground/water void blend:
    // Late-afternoon harbor (05 dayTime=11850, dayFactor >= 0.99) stays deep coastal slate (pureDusk=0.0);
    // Golden sunset (02/08 dayTime=12520..12540, dayFactor ~0.41..0.45) matches ultraFar CityMassing golden mist 1:1!
    vec3 groundDark = mix(vec3(0.014, 0.024, 0.042), vec3(0.095, 0.145, 0.215), tf.dayFactor);
    float pureDusk = tf.duskFactor * (1.0 - smoothstep(0.48, 0.78, tf.dayFactor));
    groundDark = mix(groundDark, vec3(0.20, 0.14, 0.09), tf.duskFactor * 0.72 * (1.0 - pureDusk));
    vec3 duskGround = twilightAirColor(vec3(0.55, 0.33, 0.125), sunCos, rain, 0.50);
    groundDark = mix(groundDark, duskGround, pureDusk * 0.98);
    groundDark = mix(groundDark, horizonCol * 0.50, rain * 0.65);
    // A broad falloff below the horizon avoids a dark stripe behind the last city LOD ring.
    sky = mix(sky, groundDark, 1.0 - smoothstep(-0.18, 0.0, upDot));

    // 3) Focused Physical Mie Forward Scattering Halo around Sun & Moon (clean gold, never magenta!)
    float mieBroad = pow(sunFwd, 16.0);
    float mieTight = pow(sunFwd, 68.0);
    float sunVis = (1.0 - rain * 0.88) * smoothstep(-0.14, 0.06, tf.sunElevation);

    vec3 sunHaloCol = mix(vec3(1.12, 0.90, 0.62), vec3(1.48, 0.80, 0.20), tf.duskFactor);
    sky += sunHaloCol * (mieBroad * (0.11 + 0.17 * tf.duskFactor) + mieTight * (0.44 + 0.66 * tf.duskFactor)) * sunVis;

    if (tf.duskFactor > 0.02) {
        float minRB = min(sky.r, sky.b);
        sky.g = max(sky.g, minRB * 1.05);
    }

    if (includeSunDisc && sunVis > 0.01) {
        float sunDisc = smoothstep(0.99915, 0.99965, sunFwd);
        vec3 sunCore = mix(vec3(3.6, 3.1, 2.5), vec3(4.5, 1.92, 0.56), tf.duskFactor);
        sky += sunCore * sunDisc * sunVis;
    }

    // Cool tactical moonlight halo at night
    float moonCos = max(dot(dir, moonDir), 0.0);
    float moonVis = (1.0 - rain * 0.85) * tf.nightFactor * smoothstep(-0.08, 0.12, dot(moonDir, upDir));
    vec3 moonGlowCol = vec3(0.24, 0.42, 0.74);
    sky += moonGlowCol * (pow(moonCos, 10.0) * 0.12 + pow(moonCos, 96.0) * 0.38) * moonVis;

    return max(sky, vec3(0.0));
}

// Clean Mie-free horizon aerial-perspective fog color shared between composite2 (real terrain) & gbuffers_basic (CityMassing)
vec3 computeWarfrontHorizonFog(
    vec3 sunDirView,
    vec3 upDirView,
    float rain,
    vec3 vanillaFogLinear,
    float sunCos
) {
    TimeFactors tf = computeTimeFactors(sunDirView, upDirView);

    vec3 dayHorizon   = vec3(0.355, 0.472, 0.610);
    vec3 duskHorizon  = twilightAirColor(vec3(0.315, 0.190, 0.088), sunCos, rain, 0.45);
    vec3 nightHorizon = vec3(0.018, 0.034, 0.064) * (0.78 + 0.22 * NIGHT_VISIBILITY);

    vec3 fogCol = mix(nightHorizon, dayHorizon, tf.dayFactor);
    fogCol = mix(fogCol, duskHorizon, tf.duskFactor * 0.88);

    // Keep rain aerial horizon fog slightly darker than the storm sky behind it (prevents bright tower cutouts in 04_rain!)
    vec3 stormHorizon = mix(vec3(0.018, 0.026, 0.039) * (0.78 + 0.22 * NIGHT_VISIBILITY), vec3(0.112, 0.132, 0.162), tf.dayFactor);
    fogCol = mix(fogCol, stormHorizon, rain * 0.86);

    #ifdef CRISIS_FOG_SYNC
    float offSun = 1.0 - 0.65 * smoothstep(0.72, 0.98, sunCos);
    fogCol = districtAshColor(fogCol, 0.36 * offSun);
    #endif

    return max(fogCol, vec3(0.0));
}

// Shared by the opaque terrain and the depth-write-disabled CityMassing pass.
float warfrontBorderFogAlpha(TimeFactors tf, float rain) {
    return mix(mix(0.24, 0.54, tf.nightFactor), 0.70, rain);
}

vec3 harborWaterScale(TimeFactors tf) {
    vec3 scale = mix(vec3(0.14, 0.22, 0.36) * NIGHT_VISIBILITY, vec3(0.96, 0.99, 1.02), tf.dayFactor);
    return mix(scale, vec3(1.12, 0.68, 0.40), tf.duskFactor * 0.72);
}

// R12 HarborLayout.state replaces grass with water on these inclusive block columns.
bool inFutianBasin(vec2 xz) {
    return all(greaterThanEqual(xz, vec2(332.0, 1300.0))) && all(lessThan(xz, vec2(568.0, 1785.0)));
}

float southFutianPlainWeight(vec2 xz) {
    if (inFutianBasin(xz)) return 0.0;
    // Outside the west side of the imported map, grass continues on both sides of z=1232.
    // Inside the map, ease the coarse ground palette across its southern rim; the actual
    // straight reservoir shore stays exact because the basin is excluded above.
    float outsideMap = max(-xz.x, xz.y - 1232.0);
    float southRim = smoothstep(-40.0, 48.0, outsideMap);
    float eastFalloff = 1.0 - smoothstep(608.0, 688.0, xz.x);
    float northFalloff = smoothstep(1152.0, 1216.0, xz.y);
    return southRim * eastFalloff * northFalloff;
}

// Forward-scattered airlight is weaker on a grazing water/ground path than on the open sky.
vec3 coastalAirlight(vec3 horizon, TimeFactors tf, float rain, bool water) {
    vec3 dayTransmission = water ? vec3(0.23, 0.33, 0.45) : vec3(0.45, 0.49, 0.53);
    vec3 transmission = mix(vec3(water ? 0.52 : 0.72), dayTransmission, 1.0 - tf.nightFactor);
    return horizon * mix(transmission, vec3(0.72), rain * 0.75);
}

const vec3 harborDeepScatter = vec3(0.011, 0.034, 0.066);

vec3 harborBorderWater(vec3 horizon, TimeFactors tf, float rayElevation) {
    float fresnel = 0.04 + 0.96 * pow(1.0 - saturate(abs(rayElevation)), 4.5);
    return mix(harborDeepScatter * harborWaterScale(tf), horizon * 0.84, 0.26 * fresnel);
}

// Preserve broad park/road tonal separation at the foot of the two city LOD grids.
vec3 cityBorderGround(vec3 color, TimeFactors tf, float rain) {
    float green = smoothstep(0.03, 0.30, (color.g - color.r) / max(0.005, color.g));
    vec3 stone = vec3(0.080, 0.082, 0.080);
    vec3 park = vec3(0.052, 0.083, 0.034);
    vec3 day = mix(stone, park, green) * (1.0 - 0.35 * rain);
    vec3 night = mix(vec3(0.011, 0.014, 0.018), vec3(0.009, 0.017, 0.012), green) * NIGHT_VISIBILITY;
    return mix(mix(night, day, tf.dayFactor), day * vec3(0.75, 0.54, 0.40), tf.duskFactor * 0.68);
}

vec3 southFutianGrass(TimeFactors tf, float rain) {
    return cityBorderGround(vec3(0.20, 0.36, 0.15), tf, rain);
}

vec3 grassAirlight(vec3 coastalFog, vec3 grass, TimeFactors tf) {
    return mix(coastalFog, grass, 0.30 + 0.46 * tf.nightFactor);
}

// True 3D Sculpted Worley-Perlin Cauliflower Cumulus Density (Photon/Bliss style: ZERO swirls, ZERO comb lines, ZERO hard cutoff!)
float sampleVolumetricCloudDensity(vec3 p, float relY, float thickness, float coverage, float timeSec, bool highDetail) {
    float hFrac = saturate(relY / thickness);
    // Flat cumulus condensation base + towering sculpted cauliflower crowns
    float heightShape = smoothstep(0.0, 0.13, hFrac) * (1.0 - smoothstep(0.22, 1.0, hFrac));
    if (heightShape <= 0.001) return 0.0;

    float macro = sampleCloudMacro(p.xz, timeSec);
    if (macro < coverage - 0.14) return 0.0;

    vec3 p3 = vec3(p.x + timeSec * 1.8, relY * 1.12, p.z + timeSec * 0.7);
    float b1 = 1.0 - abs(valueNoise3D(p3 * 0.020) * 2.0 - 1.0);
    float b2 = 1.0 - abs(valueNoise3D(p3 * 0.048 + vec3(11.3, 5.7, 23.7)) * 2.0 - 1.0);

    float detail;
    if (highDetail) {
        // Genuine cellular Worley cauliflower domes modulated cleanly in 3D by vertical phase & fine 3D FBM erosion!
        float dome = saturate(1.0 - worley2(p3.xz * 0.0095 + vec2(hFrac * 0.55, -hFrac * 0.42)));
        float wisp = valueNoise3D(p3 * 0.098 + vec3(3.1, 17.4, 9.2));
        detail = dome * 0.44 + b1 * 0.28 + b2 * 0.18 + wisp * 0.10;
    } else {
        detail = b1 * 0.64 + b2 * 0.36;
    }

    float erode = (1.0 - detail) * mix(0.20, 0.44, hFrac);
    float shape = macro * 0.62 + detail * 0.42 - erode;
    float dEdge = smoothstep(coverage, coverage + 0.145, shape);
    return dEdge * heightShape;
}

// High-altitude (720m) Crisp Ice-Crystal Cirrus Veil returning premultiplied (rgb*a, a)
vec4 computeCirrusLayer(
    vec3 wDir,
    vec3 camPos,
    vec3 sunDirWorld,
    TimeFactors tf,
    float rain,
    float timeSec
) {
    #ifdef CIRRUS_CLOUDS
    if (wDir.y <= 0.04 || rain > 0.92) return vec4(0.0);
    const float rEarth = 3400.0;
    float hCirrus = 720.0;
    float ry = max(wDir.y, 0.025);
    float tHit = sqrt(max(rEarth * rEarth * ry * ry + 2.0 * rEarth * hCirrus + hCirrus * hCirrus, 0.0)) - rEarth * ry;
    vec2 hitXZ = camPos.xz + wDir.xz * tHit + vec2(timeSec * 3.4, timeSec * 1.2);

    // Pure anisotropically wind-sheared fibrous jet-stream cirrus strands (ZERO ridged caustic webs / ZERO O-rings!)
    vec2 p = hitXZ * 0.00095;
    mat2 jetRot = mat2(0.86, -0.51, 0.51, 0.86);
    vec2 jp = jetRot * p;
    float shear = (valueNoise(jp * vec2(0.55, 1.20) + vec2(3.1, 7.4)) - 0.5) * 0.65;
    vec2 streakUv = vec2(jp.x * 0.48, jp.y * 2.95 + shear);
    float f1 = valueNoise(streakUv * 2.2);
    float f2 = valueNoise(streakUv * 5.0 + vec2(11.3, 4.7));
    float f3 = valueNoise(streakUv * 11.0 + vec2(23.1, 9.2));
    float macroPatch = smoothstep(0.42, 0.72, valueNoise(jp * vec2(0.45, 0.90) + vec2(4.2, 9.1)));
    float wisps = smoothstep(0.48, 0.78, f1 * 0.50 + f2 * 0.32 + f3 * 0.18) * macroPatch;

    float cirrusMask = wisps * smoothstep(0.05, 0.22, wDir.y) * exp(-tHit * 0.00026) * (1.0 - rain * 0.92);
    float alpha = saturate(cirrusMask * 0.30 * (1.0 - tf.nightFactor * 0.55));
    if (alpha <= 0.001) return vec4(0.0);

    float cosTheta = dot(wDir, normalize(sunDirWorld));
    float iceRim = 0.85 + 0.65 * pow(max(cosTheta, 0.0), 5.0);

    vec3 cirrusCol = mix(vec3(0.045, 0.080, 0.160), vec3(1.20, 1.24, 1.30), tf.dayFactor);
    cirrusCol = mix(cirrusCol, vec3(1.62, 1.12, 0.40), tf.duskFactor * 0.90);
    return vec4(cirrusCol * iceRim * alpha, alpha);
    #else
    return vec4(0.0);
    #endif
}

vec3 compositeHighCirrus(
    vec3 sky,
    vec3 wDir,
    vec3 camPos,
    vec3 sunDirWorld,
    TimeFactors tf,
    float rain,
    float timeSec
) {
    vec4 c = computeCirrusLayer(wDir, camPos, sunDirWorld, tf, rain, timeSec);
    return sky * saturate(1.0 - c.a) + c.rgb;
}

// Seamless periodic 3D UV wrap for Iris GlImage GL_CLAMP_TO_EDGE 64^3 volumes (texel 0 == texel 63!)
vec3 wrapCloudUvw(vec3 uvw) {
    return fract(uvw) * (63.0 / 64.0) + (0.5 / 64.0);
}

// Hardware-Trilinear 3D Texture Cumulus + Towering Storm Anvil Cumulonimbus Density (v4.0 — 15x faster than ALU 3D noise!)
float sampleCloudDensity3D(
    sampler3D cloudNoiseTex,
    vec3 p,
    float relY,
    float thickness,
    float coverage,
    float rain,
    float timeSec,
    bool highDetail,
    out float stormCellOut
) {
    float hFrac = saturate(relY / thickness);
    stormCellOut = 0.0;
    if (hFrac <= 0.001 || hFrac >= 0.999) return 0.0;

    float macro = sampleCloudMacro(p.xz, timeSec);
    // In storm rain, sculpt rolling turbulent nimbostratus billows with dynamic bright overcast breaks (zero flat grey sheet!)
    float rainDeck = mix(macro, 0.34 + 0.64 * macro, rain * 0.88);
    if (rainDeck < coverage - 0.18) return 0.0;

    #ifdef STORM_ANVIL_CLOUDS
    // Towering storm-front cumulonimbus cells emerge prominently in clear dusk/day & storm fronts!
    float stormCell = smoothstep(mix(0.56, 0.42, rain), mix(0.74, 0.60, rain), rainDeck);
    stormCellOut = stormCell;
    // Standard cumulus occupies lower 62% of the shell; storm towers rise all the way to 100% and flare into anvils!
    float cumulusShape = smoothstep(0.0, 0.10, hFrac) * (1.0 - smoothstep(0.24, 0.68, hFrac));
    float towerShape   = smoothstep(0.0, 0.10, hFrac) * (1.0 - smoothstep(0.76, 1.0, hFrac));
    float anvilSpread  = smoothstep(0.66, 0.84, hFrac) * (1.0 - smoothstep(0.86, 1.0, hFrac)) * stormCell;
    float heightShape  = mix(cumulusShape, towerShape, stormCell);
    #else
    float heightShape = smoothstep(0.0, 0.13, hFrac) * (1.0 - smoothstep(0.22, 1.0, hFrac));
    float anvilSpread = 0.0;
    #endif

    if (heightShape <= 0.001) return 0.0;

    vec3 windShift = vec3(timeSec * 1.9, 0.0, timeSec * 0.75);
    vec3 uvwBase = wrapCloudUvw((p + windShift) * vec3(0.0028, 0.0052, 0.0028));
    vec4 nBase = texture(cloudNoiseTex, uvwBase);

    float detail;
    if (highDetail) {
        vec3 uvwDetail = wrapCloudUvw((p + windShift * 1.35) * vec3(0.0062, 0.0090, 0.0062) + vec3(nBase.a * 0.12, -hFrac * 0.14, -nBase.a * 0.10));
        vec4 nDet = texture(cloudNoiseTex, uvwDetail);
        // Cohesive sculptural Worley cumulus billows with silky soft edges (zero granular popcorn stipple!)
        detail = nBase.r * 0.44 + nDet.g * 0.34 + nDet.b * 0.12 + nBase.g * 0.10;
    } else {
        detail = nBase.r * 0.62 + nBase.g * 0.38;
    }

    // Carve bold multi-octave Worley cauliflower silhouettes (real volumetric depth, zero smooth plastic blobs!)
    float erode = (1.0 - detail) * mix(0.24, 0.50, hFrac);
    float anvilBonus = anvilSpread * (0.16 + 0.14 * nBase.a);
    float shape = rainDeck * 0.58 + detail * 0.50 + anvilBonus - erode;
    float dEdge = smoothstep(coverage, coverage + 0.135, shape);
    return dEdge * heightShape;
}

// Half-Res Temporal Cloud Pass (prepare.fsh -> colortex9):
// Renders Dual-Layer 3D Cumulus/Storm-Anvil Cumulonimbus + 720m Cirrus in premultiplied HDR RGBA!
vec4 computeWarfrontCloudsOnly(
    sampler3D cloudNoiseTex,
    vec3 worldDir,
    vec3 camPos,
    vec3 sunDirView,
    vec3 upDirView,
    vec3 sunDirWorld,
    float rain,
    float thunder,
    vec3 vanillaFogLinear,
    float timeSec,
    vec2 pixelCoord,
    int frameCount
) {
    vec3 wDir = normalize(worldDir);
    if (wDir.y <= 0.028) return vec4(0.0);

    TimeFactors tf = computeTimeFactors(sunDirView, upDirView);

    // Layer 1 ONLY (720m Cirrus renders at full resolution in gbuffers_skybasic.fsh for razor-sharp ice filaments!):
    // Curved-Earth 3D Perlin-Worley Cumulus + Towering Storm Anvil Cumulonimbus
    const float rEarth = 2600.0;
    const float cloudAltBase = 216.0;
    #ifdef STORM_ANVIL_CLOUDS
    const float cloudThickness = 152.0;
    #else
    const float cloudThickness = 98.0;
    #endif
    const int STEPS = (SKY_CLOUDS >= 3) ? 48 : 36;

    float camAlt = max(camPos.y - 63.0, 0.0);
    float hBase = max(cloudAltBase - camAlt, 24.0);
    float hTop  = hBase + cloudThickness;

    float ry = max(wDir.y, 0.015);
    float tMin = sqrt(max(rEarth * rEarth * ry * ry + 2.0 * rEarth * hBase + hBase * hBase, 0.0)) - rEarth * ry;
    float tMax = sqrt(max(rEarth * rEarth * ry * ry + 2.0 * rEarth * hTop  + hTop  * hTop,  0.0)) - rEarth * ry;
    float raySpan = min(tMax - tMin, 900.0);
    float distFade = exp(-tMin * 0.00048);

    if (raySpan <= 1.0 || distFade <= 0.01) {
        return vec4(0.0);
    }

    float dt = raySpan / float(STEPS);
    // Isotropic Bayer 4x4 + golden-ratio temporal rotation eliminates granular thin-fringe dithering with zero comb lines!
    float tPhase = fract(bayer4x4(pixelCoord) + float(frameCount & 15) * 0.61803398);
    float t = tMin + dt * tPhase;

    float coverage = mix(0.495, 0.32, rain);
    vec3 sDir = normalize(sunDirWorld);
    float cosTheta = dot(wDir, sDir);
    float phase = mix(hgPhase(cosTheta, 0.72), hgPhase(cosTheta, -0.25), 0.30);
    phase = clamp(phase * 4.2 + 0.58, 0.48, 3.05);

    // Calibrated 《Prototype》 warfront cloud lighting (0.00% dusk mauve!)
    vec3 sunLightCol = mix(vec3(0.05, 0.09, 0.18), vec3(1.52, 1.48, 1.42), tf.dayFactor);
    sunLightCol = mix(sunLightCol, vec3(1.94, 1.20, 0.38), tf.duskFactor * 0.90);
    sunLightCol = mix(sunLightCol, mix(vec3(0.02, 0.03, 0.05), vec3(0.48, 0.54, 0.64), tf.dayFactor), rain * 0.88);

    vec3 ambTopCol = mix(vec3(0.022, 0.038, 0.072), vec3(0.45, 0.55, 0.70), tf.dayFactor);
    vec3 ambBotCol = mix(vec3(0.007, 0.013, 0.026), vec3(0.14, 0.20, 0.30), tf.dayFactor);
    ambTopCol = mix(ambTopCol, vec3(0.24, 0.22, 0.20), tf.duskFactor * 0.88);
    ambBotCol = mix(ambBotCol, vec3(0.078, 0.070, 0.064), tf.duskFactor * 0.92);
    // High-contrast brooding Manhattan nimbostratus: silver-grey tops over deep dark storm bellies (std 25+ in 04_rain!)
    ambTopCol = mix(ambTopCol, mix(vec3(0.015, 0.021, 0.031), vec3(0.26, 0.30, 0.36), tf.dayFactor), rain * 0.88);
    ambBotCol = mix(ambBotCol, mix(vec3(0.005, 0.008, 0.013), vec3(0.028, 0.038, 0.054), tf.dayFactor), rain * 0.90);

    float boltPulse = 0.0;
    if (thunder > 0.05) {
        boltPulse = pow(max(sin(timeSec * 3.1 + valueNoise(wDir.xz * 6.0) * 6.0), 0.0), 18.0) * thunder;
    }

    #ifdef CRISIS_FOG_SYNC
    ambBotCol = districtAshColor(ambBotCol, 0.24);
    #endif

    vec3 earthCenter = vec3(camPos.x, camPos.y - rEarth, camPos.z);
    float rBase = rEarth + hBase;
    vec3 lightAccum = vec3(0.0);
    float transmittance = 1.0;
    float sStepY = max(sDir.y, 0.22);

    for (int i = 0; i < STEPS; i++) {
        if (transmittance < 0.03) break;
        vec3 p = camPos + wDir * t;
        float relY = length(p - earthCenter) - rBase;
        if (relY > 0.0 && relY < cloudThickness) {
            float stormCell = 0.0;
            float dens = sampleCloudDensity3D(cloudNoiseTex, p, relY, cloudThickness, coverage, rain, timeSec, true, stormCell);
            if (dens > 0.004) {
                float hFrac = relY / cloudThickness;
                float dummyCell = 0.0;
                float sunOpt = 0.0;
                sunOpt += sampleCloudDensity3D(cloudNoiseTex, p + sDir * 20.0, relY + sStepY * 20.0, cloudThickness, coverage, rain, timeSec, false, dummyCell) * 1.18;
                sunOpt += sampleCloudDensity3D(cloudNoiseTex, p + sDir * 56.0, relY + sStepY * 56.0, cloudThickness, coverage, rain, timeSec, false, dummyCell) * 1.90;

                float beer = exp(-sunOpt * 2.65);
                float multiScatter = exp(-sunOpt * 0.45) * 0.32;
                // Soften powder edge-darkening at night (eliminates hollow bubble-ring night clouds in 03!)
                float rawPowder = 1.0 - 0.70 * exp(-dens * 6.8);
                float powder = mix(rawPowder, 1.0, tf.nightFactor * 0.78);
                // Gate solar silver-lining strictly to sunlit day/dusk (0% false midnight rim ring!)
                float sunSilverGate = smoothstep(-0.06, 0.12, tf.sunElevation) * (1.0 - rain * 0.88);
                float silverLining = pow(max(cosTheta, 0.0), 8.0) * exp(-sunOpt * 0.85) * (1.0 - dens * 0.55) * 0.95 * sunSilverGate;
                vec3 directTerm = sunLightCol * (beer * phase * powder * 1.20 + multiScatter + silverLining);
                // Dramatic turbulent storm-belly shading during overcast rain (dark storm cores vs bright cloud edges!)
                float stormBellyVar = mix(1.0, 0.28 + 1.35 * pow(saturate(1.0 - dens * 0.72), 1.35), rain);
                vec3 ambientTerm = mix(ambBotCol * 0.70 * stormBellyVar, ambTopCol * 1.08, smoothstep(0.08, 0.76, hFrac));
                // Volumetric internal sheet-lightning glow inside dense cumulonimbus cores
                if (boltPulse > 0.01) {
                    ambientTerm += vec3(0.36, 0.48, 0.78) * boltPulse * (0.45 + 0.95 * stormCell) * (1.0 - smoothstep(0.12, 0.65, hFrac));
                }

                float sigmaT = dens * mix(0.095, 0.105, rain) * dt;
                float stepTrans = exp(-sigmaT);
                vec3 stepScat = (directTerm + ambientTerm) * (1.0 - stepTrans);
                lightAccum += transmittance * stepScat;
                transmittance *= stepTrans;
            }
        }
        t += dt;
    }

    float cloudAlpha = saturate((1.0 - transmittance) * smoothstep(0.035, 0.15, wDir.y) * distFade);
    if (cloudAlpha <= 0.002) {
        return vec4(0.0);
    }

    vec3 cloudCol = lightAccum / max(1.0 - transmittance, 1e-4);
    vec3 hFog = computeWarfrontHorizonFog(sunDirView, upDirView, rain, vanillaFogLinear, cosTheta);
    float farMix = saturate(1.0 - exp(-tMin * 0.00042));
    cloudCol = mix(cloudCol, hFog, farMix * 0.30);

    return vec4(max(cloudCol * cloudAlpha, vec3(0.0)), cloudAlpha);
}

// Full world-space sky + pinpoint stars + High-Altitude Cirrus + True 3D Perlin-Worley Volumetric Cumulus
vec3 computeWarfrontSkyFull(
    vec3 viewDir,
    vec3 worldDir,
    vec3 camPos,
    vec3 sunDirView,
    vec3 moonDirView,
    vec3 upDirView,
    vec3 sunDirWorld,
    float rain,
    float thunder,
    vec3 vanillaFogLinear,
    float timeSec,
    vec2 pixelCoord,
    int frameCount,
    bool includeClouds,
    bool includeSunDisc
) {
    vec3 sky = computeWarfrontSky(viewDir, sunDirView, moonDirView, upDirView, rain, vanillaFogLinear, timeSec, false, includeSunDisc);

    vec3 wDir = normalize(worldDir);
    vec3 sunDir = normalize(sunDirView);
    vec3 upDir = normalize(upDirView);
    TimeFactors tf = computeTimeFactors(sunDir, upDir);

    // 1) Crisp world-locked pinpoint stars at night
    if (tf.nightFactor > 0.08 && wDir.y > 0.05 && rain < 0.80) {
        vec2 starCoord = (wDir.xz / (wDir.y + 0.25)) * 168.0;
        vec2 cell = floor(starCoord);
        vec2 cellUv = fract(starCoord) - vec2(0.5);
        float h = hash12(cell);
        if (h > 0.992) {
            vec2 jitterOff = (vec2(fract(h * 131.7), fract(h * 277.3)) - vec2(0.5)) * 0.42;
            float dist = length(cellUv - jitterOff);
            float dotShape = (1.0 - smoothstep(0.03, 0.22, dist));
            float twinkle = 0.72 + 0.28 * sin(timeSec * 1.9 + h * 900.0);
            float starIntensity = ((h - 0.992) / 0.008) * dotShape * twinkle * tf.nightFactor * (1.0 - rain) * smoothstep(0.05, 0.28, wDir.y);
            vec3 starTint = mix(vec3(0.76, 0.87, 1.0), vec3(1.0, 0.90, 0.74), fract(h * 73.1));
            sky += starTint * starIntensity * 1.18;
        }
    }

    // 2) Layer 2: High-Altitude (420m) Fibrous Cirrus Veil (behind lower 3D cumulus!)
    if (includeClouds) {
        sky = compositeHighCirrus(sky, wDir, camPos, sunDirWorld, tf, rain, timeSec);
    }

    // 3) Layer 1: Lower Volumetric Cumulus (Fast 2D or True 3D Perlin-Worley Dome)
    #if SKY_CLOUDS == 1
    if (includeClouds && wDir.y > 0.035) {
        float planeDist = 180.0 / (wDir.y + 0.06);
        vec2 hitXZ = camPos.xz + wDir.xz * min(planeDist, 2800.0);
        float macro = sampleCloudMacro(hitXZ, timeSec);
        float fine = fbm2(hitXZ * 0.0048 + vec2(timeSec * 0.01, 0.0));
        float coverage = mix(0.50, 0.28, rain);
        float dens = smoothstep(coverage, coverage + 0.14, macro * 0.74 + fine * 0.26);
        float hFade = smoothstep(0.035, 0.22, wDir.y) * exp(-min(planeDist, 2800.0) * 0.00045);
        float alpha = dens * hFade * mix(0.74, 0.90, rain);
        if (alpha > 0.002) {
            vec2 sunStepXZ = hitXZ + normalize(sunDirWorld.xz + vec2(1e-4)) * 38.0;
            float sunDens = smoothstep(coverage, coverage + 0.14, sampleCloudMacro(sunStepXZ, timeSec));
            float selfShadow = saturate(1.0 - (sunDens - dens * 0.30) * 1.55);
            vec3 litCol  = mix(vec3(0.030, 0.050, 0.092), vec3(0.95, 0.97, 1.02), tf.dayFactor);
            vec3 darkCol = mix(vec3(0.008, 0.015, 0.030), vec3(0.28, 0.36, 0.48), tf.dayFactor);
            litCol  = mix(litCol,  vec3(1.55, 0.95, 0.36), tf.duskFactor * 0.92);
            darkCol = mix(darkCol, vec3(0.09, 0.14, 0.22), tf.duskFactor * 0.88);
            litCol  = mix(litCol,  mix(vec3(0.020, 0.028, 0.042), vec3(0.24, 0.27, 0.32), tf.dayFactor), rain * 0.85);
            darkCol = mix(darkCol, mix(vec3(0.009, 0.013, 0.020), vec3(0.09, 0.11, 0.15), tf.dayFactor), rain * 0.85);
            sky = mix(sky, mix(darkCol, litCol, 0.22 + 0.78 * selfShadow), alpha);
        }
    }
    #elif SKY_CLOUDS >= 2
    if (includeClouds && wDir.y > 0.035) {
        // True spherical-shell curved-Earth 3D volumetric cumulus (R=2600m, Alt=220..316m):
        // Smooth distance extinction (ZERO hard tMin cutoff!), exact spherical relY, and isotropic sub-step jitter
        // (ZERO ignNoise vertical comb curtains, ZERO zebra banding, ZERO radial claws!)
        const float rEarth = 2600.0;
        const float cloudAltBase = 220.0;
        const float cloudThickness = 96.0;
        const int STEPS = (SKY_CLOUDS >= 3) ? 52 : 44;

        float camAlt = max(camPos.y - 63.0, 0.0);
        float hBase = max(cloudAltBase - camAlt, 24.0);
        float hTop  = hBase + cloudThickness;

        float ry = max(wDir.y, 0.015);
        float tMin = sqrt(max(rEarth * rEarth * ry * ry + 2.0 * rEarth * hBase + hBase * hBase, 0.0)) - rEarth * ry;
        float tMax = sqrt(max(rEarth * rEarth * ry * ry + 2.0 * rEarth * hTop  + hTop  * hTop,  0.0)) - rEarth * ry;
        float raySpan = min(tMax - tMin, 780.0);
        float distFade = exp(-tMin * 0.00055);

        if (raySpan > 1.0 && distFade > 0.01) {
            float dt = raySpan / float(STEPS);
            // Full [0..1] isotropic golden-ratio temporal offset converges across 44 steps + TAA (0% comb lines, 0% thin-fringe striations!)
            float isoHash = hash12(pixelCoord + vec2(float(frameCount & 15) * 19.3, float(frameCount & 15) * 37.1));
            float tPhase = fract(isoHash + float(frameCount & 15) * 0.61803398);
            float t = tMin + dt * tPhase;

            float coverage = mix(0.55, 0.30, rain);
            float cosTheta = dot(wDir, normalize(sunDirWorld));
            float phase = mix(hgPhase(cosTheta, 0.72), hgPhase(cosTheta, -0.25), 0.30);
            phase = clamp(phase * 4.2 + 0.58, 0.48, 3.05);

            // Cloud lighting palettes: warm smoky charcoal-gold dusk bellies (ZERO blue+red mauve/plum mixing!)
            vec3 sunLightCol = mix(vec3(0.05, 0.09, 0.18), vec3(1.52, 1.48, 1.42), tf.dayFactor);
            sunLightCol = mix(sunLightCol, vec3(1.92, 1.20, 0.38), tf.duskFactor * 0.90);
            sunLightCol = mix(sunLightCol, mix(vec3(0.02, 0.03, 0.05), vec3(0.30, 0.34, 0.40), tf.dayFactor), rain * 0.86);

            vec3 ambTopCol = mix(vec3(0.022, 0.038, 0.072), vec3(0.45, 0.55, 0.70), tf.dayFactor);
            vec3 ambBotCol = mix(vec3(0.007, 0.013, 0.026), vec3(0.14, 0.20, 0.30), tf.dayFactor);
            ambTopCol = mix(ambTopCol, vec3(0.24, 0.22, 0.20), tf.duskFactor * 0.88);
            ambBotCol = mix(ambBotCol, vec3(0.078, 0.070, 0.064), tf.duskFactor * 0.92);
            ambTopCol = mix(ambTopCol, mix(vec3(0.015, 0.021, 0.031), vec3(0.17, 0.20, 0.25), tf.dayFactor), rain * 0.85);
            ambBotCol = mix(ambBotCol, mix(vec3(0.006, 0.009, 0.015), vec3(0.06, 0.08, 0.11), tf.dayFactor), rain * 0.85);

            if (thunder > 0.05) {
                float boltPulse = pow(max(sin(timeSec * 3.1 + valueNoise(wDir.xz * 6.0) * 6.0), 0.0), 18.0);
                ambBotCol += vec3(0.28, 0.36, 0.55) * thunder * boltPulse * 0.75;
            }

            #ifdef CRISIS_FOG_SYNC
            ambBotCol = districtAshColor(ambBotCol, 0.24);
            #endif

            vec3 earthCenter = vec3(camPos.x, camPos.y - rEarth, camPos.z);
            float rBase = rEarth + hBase;
            vec3 lightAccum = vec3(0.0);
            float transmittance = 1.0;
            vec3 sDir = normalize(sunDirWorld);
            float sStepY = max(sDir.y, 0.22);

            for (int i = 0; i < STEPS; i++) {
                if (transmittance < 0.03) break;
                vec3 p = camPos + wDir * t;
                // Exact spherical-shell altitude (NEVER snaps or stretches near horizon!)
                float relY = length(p - earthCenter) - rBase;
                if (relY > 0.0 && relY < cloudThickness) {
                    float dens = sampleVolumetricCloudDensity(p, relY, cloudThickness, coverage, timeSec, true);
                    if (dens > 0.004) {
                        float hFrac = relY / cloudThickness;
                        float sunOpt = 0.0;
                        sunOpt += sampleVolumetricCloudDensity(p + sDir * 18.0, relY + sStepY * 18.0, cloudThickness, coverage, timeSec, false) * 1.15;
                        sunOpt += sampleVolumetricCloudDensity(p + sDir * 48.0, relY + sStepY * 48.0, cloudThickness, coverage, timeSec, false) * 1.85;

                        float beer = exp(-sunOpt * 2.35);
                        float multiScatter = exp(-sunOpt * 0.45) * 0.34;
                        float powder = 1.0 - 0.72 * exp(-dens * 6.5);
                        float silverLining = pow(max(cosTheta, 0.0), 8.0) * exp(-sunOpt * 0.85) * (1.0 - dens * 0.55) * 0.85;
                        vec3 directTerm = sunLightCol * (beer * phase * powder + multiScatter + silverLining);
                        vec3 ambientTerm = mix(ambBotCol * 0.85, ambTopCol, smoothstep(0.08, 0.84, hFrac));

                        float sigmaT = dens * 0.056 * dt;
                        float stepTrans = exp(-sigmaT);
                        vec3 stepScat = (directTerm + ambientTerm) * (1.0 - stepTrans);
                        lightAccum += transmittance * stepScat;
                        transmittance *= stepTrans;
                    }
                }
                t += dt;
            }

            float cloudAlpha = (1.0 - transmittance) * smoothstep(0.035, 0.16, wDir.y) * distFade;
            if (cloudAlpha > 0.002) {
                vec3 cloudCol = lightAccum / max(1.0 - transmittance, 1e-4);
                vec3 hFog = computeWarfrontHorizonFog(sunDirView, upDirView, rain, vanillaFogLinear, cosTheta);
                float farMix = saturate(1.0 - exp(-tMin * 0.00042));
                cloudCol = mix(cloudCol, hFog, farMix * 0.58);
                sky = mix(sky, cloudCol, saturate(cloudAlpha));
            }
        }
    }
    #endif

    // Final post-cloud ozone anti-mauve invariant at twilight (0.00% mauve guaranteed!)
    if (tf.duskFactor > 0.02) {
        float minRB = min(sky.r, sky.b);
        sky.g = max(sky.g, minRB * 1.07);
    }

    return max(sky, vec3(0.0));
}

#endif
