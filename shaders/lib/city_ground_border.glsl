#ifndef WARFRONT_CITY_GROUND_BORDER
#define WARFRONT_CITY_GROUND_BORDER

// The native and LOD passes resolve the same elevated map deck at the overlap.
float matchCityGroundBorder(inout vec3 color, inout vec3 horizon, vec3 wp,
                           float normalUp, float distRatio, TimeFactors tf, float rain) {
    bool futian = all(greaterThanEqual(wp.xz, vec2(-512.0))) && all(lessThan(wp.xz, vec2(1952.0, 2304.0)));
    bool la = all(lessThan(abs(wp.xz - vec2(13129916.0, -1280589.0)), vec2(516.0, 420.0)));
    if (!(futian || la)) return 0.0;

    float deckY = futian ? 63.0 : 164.0;
    float groundMatch = (1.0 - smoothstep(2.0, 6.0, abs(wp.y - deckY)))
                      * smoothstep(0.78, 0.96, normalUp);
    if (groundMatch <= 0.0) return 0.0;
    float paletteWeight = groundMatch;
    if (futian) {
        // Fade the authored deck colour into the actual LOD surface before the map limit.
        vec2 inset = min(wp.xz - vec2(-512.0), vec2(1952.0, 2304.0) - wp.xz);
        paletteWeight *= smoothstep(0.0, 512.0, min(inset.x, inset.y));
    }

    float grassMatch = 0.0;
    vec3 deckColor = cityBorderGround(color, tf, rain);
    if (futian) {
        grassMatch = paletteWeight * southFutianPlainWeight(wp.xz)
                   * smoothstep(0.02, 0.18, (color.g - color.r) / max(color.g, 0.005));
        deckColor = mix(deckColor, southFutianGrass(tf, rain), grassMatch);
    }
    color = mix(color, deckColor, mix(0.78, 1.0, grassMatch) * paletteWeight * smoothstep(0.75, 0.995, distRatio));
    horizon = mix(horizon, coastalAirlight(horizon, tf, rain, false), paletteWeight);
    if (grassMatch > 0.0) {
        horizon = mix(horizon, grassAirlight(horizon, southFutianGrass(tf, rain), tf), grassMatch);
    }
    return groundMatch;
}

#endif
