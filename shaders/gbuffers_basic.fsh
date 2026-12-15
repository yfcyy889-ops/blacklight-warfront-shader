#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/sky.glsl"

uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float far;
uniform int bedrockLevel;
uniform int heightLimit;
uniform float frameTimeCounter;

in vec4 glcolor;
in float viewDist;
in vec3 viewPos;
in vec3 playerPos;
in vec3 sunDirW;
in vec2 searchlightProfile;

/* RENDERTARGETS: 0,11 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outVfxCoverage;

void main() {
    // Preserve ultra-soft translucent overlays (EmbodiedBattlefieldOverlayRenderer, CityMassing fade, contrails)
    if (glcolor.a <= 0.001) discard;

    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);

    float maxC = max(glcolor.r, max(glcolor.g, glcolor.b));
    float minC = min(glcolor.r, min(glcolor.g, glcolor.b));
    float chroma = maxC - minC;

    float horizDist = length(playerPos.xz);
    float distRatio = horizDist / max(far, 1.0);
    vec3 worldPos = playerPos + cameraPosition;
    vec3 plane = cross(dFdx(playerPos), dFdy(playerPos));
    float normalLength = length(plane);
    vec3 worldFaceN = plane / max(normalLength, 1e-8);
    if (dot(worldFaceN, -playerPos) < 0.0) worldFaceN = -worldFaceN;

    // Detect chromatic glowing elements (crimson synaptic rings, red beacons, warm window lights, orange muzzle flashes)
    // vs cool cyan CityMassing daytime glass strips (must harmonize into golden dusk, NOT glow icy blue in 02!)
    // vs translucent sweeping searchlight/floodlight cones (dissolve cleanly into thick daytime storm rain 04 while crisp at night 03!)
    float coolCyanPanel = float(glcolor.b > glcolor.r * 1.06 && glcolor.b > glcolor.g * 0.96);
    // Tighter daytime glow threshold prevents dark maroon far skyscrapers (05 x=975..1015) from bypassing harbor fog!
    float dayGlowFloor = mix(0.60, 0.86, tf.dayFactor);
    float chromaticGlow = smoothstep(dayGlowFloor, 0.96, maxC) * smoothstep(0.14, 0.36, chroma);
    float isPureFireOrBio = smoothstep(0.20, 0.42, glcolor.r - max(glcolor.g, glcolor.b));
    // CRITICAL: Restrict whiteCone strictly to near/mid searchlight cones (<140m) OR high-luminance jet contrails!
    // NEVER match CityMassing outer-ring farFade buildings (>710m where CityMassingRenderer fades glcolor.a < 0.82),
    // which previously stripped fog and darkened farFade buildings into black/charcoal towers & ribbed wireframes (02/05/08)!
    bool isJetContrail = (glcolor.a <= 0.46) && (minC >= 0.90) && (glcolor.b >= glcolor.r) && (chroma <= 0.10);
    bool isNearMidCone = (viewDist < 140.0 && distRatio < 0.95);
    float whiteCone = float(glcolor.a < 0.82 && (isNearMidCone || isJetContrail))
                    * (1.0 - smoothstep(0.14, 0.32, chroma)) * (1.0 - isPureFireOrBio);
    // Cool cyan architectural facade strips do not self-glow during dusk/day — they follow dusk amber atmospheric grading!
    float glowMask = chromaticGlow * (1.0 - coolCyanPanel * (1.0 - tf.nightFactor) * 0.92);

    float farGeomMask = smoothstep(0.64, 0.98, distRatio) * (1.0 - whiteCone);
    float farMassingMask = farGeomMask * (1.0 - glowMask);
    bool flatFace = normalLength > 1e-8 && abs(worldFaceN.y) > 0.90;
    // Ground quads lie 0.15 below the local grid base, the outer apron a further 0.12 below.
    // R12 grids put Futian at y=63 and Los Angeles at y=164. Roofs sit at integer heights.
    bool outerApron = flatFace && abs(worldPos.y - 62.73) < 0.045;
    bool groundDeck = flatFace && (outerApron || abs(worldPos.y - 62.85) < 0.045
                                  || abs(worldPos.y - 163.85) < 0.045);

    // Remove the minimum CPU fog contribution in the sRGB space where the vertices were mixed.
    // The renderer does not export district crisis state or its configurable outer draw distance.
    float fogFloor = groundDeck ? (outerApron ? 0.35 : 0.18) : 0.16;
    vec3 baseFog = mix(vec3(0.66, 0.77, 0.92), vec3(0.06, 0.09, 0.14), tf.nightFactor);
    vec3 bakedFog = mix(baseFog, fogColor, 0.75);
    vec3 material = clamp((glcolor.rgb - bakedFog * fogFloor) / (1.0 - fogFloor), 0.0, 1.0);
    vec3 colLin = srgbToLinear(mix(glcolor.rgb, material, farMassingMask));
    // Neutralize CityMassing's baked cool-blue vanilla daytime fog & cyan window strips cleanly into golden dusk harmony!
    colLin.b *= mix(1.0, 0.68, tf.duskFactor * farMassingMask);
    if (coolCyanPanel > 0.5 && tf.duskFactor > 0.05) {
        vec3 warmGlass = vec3(colLin.r * 1.15 + colLin.b * 0.30, colLin.g * 0.84, colLin.b * 0.34);
        colLin = mix(colLin, warmGlass, tf.duskFactor * 0.92);
    }

    // Recover true 3D geometric face normals in world space via dFdx/dFdy(playerPos) (zero per-fragment mat4!):
    // Ensures BOTH near/mid overlays AND distant CityMassing skyscrapers (even at pure noon!) show crisp sunlit vs shaded 3D faces + floor bands!
    float massFaceLit = 0.55;
    float massFloorBand = 1.0;
    bool has3DFace = false;
    if (glowMask < 0.10 && whiteCone < 0.25 && glcolor.a > 0.20) {
        float shade3D = 1.0;
        if (normalLength > 1e-8) {
            // Strong raking azimuth key ensures noon vertical skyscraper walls (N/S vs E/W) show unmistakable 3D sunlit vs shadowed sides!
            vec3 keyDirW = normalize(sunDirW + vec3(0.62, 0.10, 0.36));
            float fNdotL = saturate(dot(worldFaceN, keyDirW) * 0.5 + 0.5);
            float fSkyUp = worldFaceN.y * 0.5 + 0.5;
            massFaceLit = fNdotL;
            has3DFace = (abs(worldFaceN.y) < 0.72);
            shade3D = mix(0.42, 1.38, fNdotL * 0.76 + fSkyUp * 0.24);
            shade3D = mix(0.74, shade3D, 0.45 + 0.55 * tf.dayFactor);
            // Architectural 6-block floor/curtain-wall rhythm on distant vertical CityMassing facades (crisp out to 4.2*far, zero flat cutouts!)
            if (farGeomMask > 0.12 && has3DFace && horizDist < far * 4.2) {
                float worldY = playerPos.y + cameraPosition.y;
                float band = abs(fract(worldY * 0.16) - 0.5) * 2.0;
                float bandFade = (1.0 - smoothstep(far * 2.8, far * 4.2, horizDist)) * (1.0 - rainStrength * 0.80);
                massFloorBand = mix(1.0, mix(0.78, 1.12, smoothstep(0.26, 0.74, band)), bandFade);
            }
        }
        if (farGeomMask < 0.30) {
            vec3 baseLift = pow(max(glcolor.rgb, vec3(0.0)), vec3(1.55)) * 0.78 + vec3(0.014, 0.017, 0.022) * (0.25 + 0.75 * tf.dayFactor);
            colLin = mix(baseLift * shade3D, colLin * mix(1.0, shade3D, 0.85) * massFloorBand, farGeomMask * 3.33);
        } else {
            float massShade = mix(1.0, clamp(shade3D, 0.48, 1.30), 0.90 * (1.0 - rainStrength * 0.65));
            colLin *= massShade * massFloorBand;
        }
    }

    // Directional backlit awareness for golden-hour dusk skyscrapers:
    // Looking INTO the sunset (02): towers become bold, dramatic dark charcoal silhouettes framing glowing golden shafts!
    // Looking SIDEWAYS/AWAY (08): keeps warm golden-lit cinematic atmospheric dusk towers!
    vec3 vDir = normalize(viewPos);
    float facingSun = saturate(dot(vDir, normalize(sunPosition)));
    float backlitDusk = tf.duskFactor * smoothstep(0.42, 0.84, facingSun);

    // Harmonize matte silhouettes (mid-range 3D zombies & far towers) with time-of-day
    vec3 moodTint = vec3(1.0);
    vec3 duskSideTint = vec3(0.52, 0.39, 0.33);
    vec3 duskBackTint = vec3(0.22, 0.16, 0.14);
    moodTint = mix(moodTint, mix(duskSideTint, duskBackTint, backlitDusk), tf.duskFactor * 0.80 * (1.0 - glowMask));
    vec3 nightTint = mix(vec3(0.57, 0.64, 0.76), vec3(0.92, 0.97, 1.02), farMassingMask);
    moodTint = mix(moodTint, nightTint, tf.nightFactor * (1.0 - glowMask));
    // Keep rain-shrouded distant skyscrapers moody storm-slate (never bright pale-grey cutouts against dark storm clouds 04!)
    moodTint = mix(moodTint, vec3(0.24, 0.28, 0.34), rainStrength * 0.82 * (1.0 - glowMask));

    // HDR glow boost: vivid at night/combat, cleanly compressed on distant daytime/harbor/dusk skyline windows (zero confetti!)
    float farDayMask = farGeomMask * (1.0 - tf.nightFactor);
    float brightSlotDamp = mix(1.0, 0.48, farDayMask * smoothstep(0.62, 0.90, maxC));
    float hdrScale = mix(1.0, mix(0.82, 1.95, tf.nightFactor), glowMask) * brightSlotDamp;
    // Attenuate BOTH RGB (additive) and alpha (blend) on pale searchlight/contrail cones during storm rain (04)!
    float coneRainClear = 1.0 - smoothstep(0.08, 0.58, rainStrength);
    float coneFactor = mix(1.0, mix(0.55, 0.16, tf.dayFactor) * coneRainClear, whiteCone);
    float coneAlpha = glcolor.a * coneFactor;
    if (searchlightProfile.y > 0.0) {
        float across = abs(searchlightProfile.x) / max(searchlightProfile.y, 0.01);
        coneAlpha *= 1.0 - smoothstep(0.12, 1.0, across);
    }
    vec3 finalCol = colLin * moodTint * hdrScale * coneFactor;

    if (farGeomMask > 0.0) {
        vec3 vFogLin = srgbToLinear(fogColor);
        vec3 horizonFog = computeWarfrontHorizonFog(sunPosition, upPosition, rainStrength, vFogLin, dot(vDir, normalize(sunPosition)));
        float outer = smoothstep(1.0, 3.0, distRatio);
        // Open water on the two Futian grid passes: geographic extent plus blue scatter for
        // mixed harbor cells. This excludes vertical cyan glass and the LA deck.
        bool cityHeight = bedrockLevel == 0 && (heightLimit == 320 || heightLimit == 1536);
        bool futianDeck = cityHeight && groundDeck && worldPos.y < 64.0;
        bool farBayWater = futianDeck && !outerApron && inFutianBasin(worldPos.xz)
                        && material.b > material.g + 0.004 && material.b > material.r + 0.009;
        float grassWeight = futianDeck ? southFutianPlainWeight(worldPos.xz) : 0.0;
        vec3 grass = southFutianGrass(tf, rainStrength);
        if (farBayWater) {
            finalCol = mix(finalCol, harborBorderWater(horizonFog, tf, dot(vDir, normalize(upPosition))), farGeomMask);
        } else {
            // Soft moonlit floor maintains separation between matte building sides, streets and grass.
            vec3 moonFill = vec3(0.006, 0.008, 0.012) * NIGHT_VISIBILITY
                          * (0.58 + 0.42 * massFaceLit);
            finalCol += moonFill * tf.nightFactor * farMassingMask;
        }
        if (groundDeck) {
            if (!farBayWater) {
                vec3 ground = mix(cityBorderGround(material, tf, rainStrength), grass, grassWeight);
                float groundWeight = mix(0.78 * farMassingMask, farGeomMask, grassWeight);
                finalCol = mix(finalCol, ground, groundWeight);
            }
            // Recover the original distance fade, removing the constant 12% sky leak at the apron edge.
            float opaqueDeck = saturate(glcolor.a / (outerApron ? 224.0 / 255.0 : 252.0 / 255.0));
            coneAlpha = mix(coneAlpha, opaqueDeck, farGeomMask);
        }
        float elevUp = dot(vDir, normalize(upPosition));
        if (has3DFace && elevUp > 0.05 && worldPos.y > 73.0 && distRatio > 1.0) {
            vec3 elevSky = computeWarfrontSky(vDir, sunPosition, moonPosition, upPosition, rainStrength,
                                             vFogLin, frameTimeCounter, false, false);
            float crown = smoothstep(0.05, 0.24, elevUp) * outer * (1.0 - rainStrength) * tf.dayFactor;
            horizonFog = mix(horizonFog, elevSky, 0.32 * crown);
        }
        if (groundDeck) {
            horizonFog = coastalAirlight(horizonFog, tf, rainStrength, farBayWater);
            horizonFog = mix(horizonFog, grassAirlight(horizonFog, grass, tf), grassWeight);
        } else if (has3DFace) {
            // Lit faces receive more ambient sky than shaded facades. A uniform gray fog target
            // had erased most of the directional and floor-band contrast in the actual harbor shot.
            float aspectLight = mix(0.34, 0.76, massFaceLit) * mix(1.0, massFloorBand, 0.58);
            horizonFog *= mix(1.0, aspectLight, (1.0 - tf.nightFactor * 0.68) * (1.0 - rainStrength * 0.55));
        }
        float edgeAlpha = warfrontBorderFogAlpha(tf, rainStrength);
        float outerAlpha = mix(has3DFace ? 0.62 : 0.74, 0.88, rainStrength);
        // Preserve backlit facade relief and distinct lit windows as the outer skyline recedes.
        outerAlpha = mix(outerAlpha, 0.64, backlitDusk * float(has3DFace) * (1.0 - rainStrength));
        float fogAlpha = mix(edgeAlpha, outerAlpha, outer);
        float lightTransmission = 1.0 - tf.nightFactor * glowMask * 0.76;
        finalCol = mix(finalCol, horizonFog, fogAlpha * farGeomMask * lightTransmission);
    }

    outColor0 = vec4(max(finalCol, vec3(0.0)), coneAlpha);
    outVfxCoverage = vec4(0.0, 0.0, 0.0, outColor0.a);
}
