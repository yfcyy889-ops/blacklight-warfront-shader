#ifndef BLACKLIGHT_COLONY_DUST_GLSL
#define BLACKLIGHT_COLONY_DUST_GLSL

// Integrate the volume only up to the first recorded scene surface.
float colonyDustColumn(vec3 origin, vec3 ray, float surfaceDist, vec3 center,
                       vec3 radius, vec2 slide, vec2 wind) {
    vec3 local = origin - center;
    vec3 driftRay = ray;
    local.xz -= local.y * slide;
    driftRay.xz -= driftRay.y * slide;

    vec3 q = local / radius;
    vec3 v = driftRay / radius;
    float vv = dot(v, v);
    float closest = -dot(q, v) / vv;
    vec3 axis = q + closest * v;
    float widthSq = 1.0 - dot(axis, axis);
    if (widthSq <= 0.0) return 0.0;

    float halfChord = sqrt(widthSq / vv);
    float front = max(closest - halfChord, 0.0);
    float back = min(closest + halfChord, surfaceDist);
    if (back <= front) return 0.0;

    float stepLength = (back - front) * 0.25;
    float column = 0.0;
    for (int i = 0; i < 4; ++i) {
        float t = front + (float(i) + 0.5) * stepLength;
        vec3 point = local + driftRay * t;
        vec3 unit = point / radius;
        float edge = max(1.0 - dot(unit, unit), 0.0);
        vec2 tex = point.xz + point.y * vec2(0.48, -0.32) + wind;
        float textureDensity = valueNoise(tex * 0.16) * 0.70
                             + valueNoise(tex * 0.37 + vec2(5.3, 2.8)) * 0.30;
        column += edge * edge * (0.38 + 0.95 * textureDensity);
    }
    return column * stepLength;
}


// Hotspots come from the client bridge. XYZ is relative to the camera in world axes.
// W is the horizontal footprint in blocks, with strengths in the same slot order.
uniform vec4 blRedSpot0;
uniform vec4 blRedSpot1;
uniform vec4 blRedSpot2;
uniform vec4 blRedSpot3;
uniform vec4 blSpotStrength;
uniform int blViewMode;
uniform int worldTime;

vec3 applyColonyDust(vec3 color, vec3 viewPos, float surfaceTag, TimeFactors tf) {
    float zone = districtAtmosphereWeight();
    if (zone <= 0.0 || isEyeInWater != 0 || abs(surfaceTag - 0.985) < 0.002) return color;

    float surfaceDist = length(viewPos);
    if (surfaceDist <= 0.5 || !any(greaterThan(blSpotStrength, vec4(0.0)))) return color;
    vec3 ray = normalize(mat3(gbufferModelViewInverse) * viewPos);
    vec3 origin = gbufferModelViewInverse[3].xyz;
    float phase = float(worldTime) * (TWO_PI * 12.0 / 24000.0);
    vec2 wind = 2.1 * vec2(sin(phase), cos(phase));
    vec4 spots[4] = vec4[4](blRedSpot0, blRedSpot1, blRedSpot2, blRedSpot3);
    float column = 0.0;
    for (int i = 0; i < 4; ++i) {
        vec4 spot = spots[i];
        float strength = blSpotStrength[i];
        if (!(strength > 0.0 && strength <= 1.0 && spot.w > 0.0 && spot.w <= 64.0)) continue;
        float distanceToSite = length(spot.xyz);
        if (!(distanceToSite < 235.0)) continue;
        float rangeFade = 1.0 - smoothstep(185.0, 235.0, distanceToSite);
        float aerial = smoothstep(25.0, 95.0, -spot.y);
        float viewWeight = 1.0 - aerial * (blViewMode == 0 ? 0.28 : 0.53);
        vec3 center = spot.xyz + vec3(0.0, 0.24 * spot.w, 0.0);
        vec3 radius = spot.w * vec3(0.60, 0.37, 0.43);
        column += strength * rangeFade * viewWeight
                * colonyDustColumn(origin, ray, surfaceDist, center, radius, vec2(0.35, 0.15), wind);
    }
    if (column <= 0.0) return color;

    float alpha = min(0.30, 1.0 - exp(-0.046 * column)) * zone * (1.0 - 0.55 * rainStrength);
    float overlay = texelFetch(colortex11, ivec2(gl_FragCoord.xy), 0).a;
    alpha *= 1.0 - clamp(overlay, 0.0, 1.0);
    alpha *= 1.0 - 0.76 * smoothstep(0.26, 1.05, luma(color));
    if (abs(surfaceTag - 0.960) < 0.002 || abs(surfaceTag - 0.945) < 0.002) alpha *= 0.5;
    float ambient = clamp(tf.dayFactor * 0.70 + tf.duskFactor * 0.64, 0.0, 1.0);
    vec3 dust = mix(vec3(0.020, 0.012, 0.013), vec3(0.168, 0.048, 0.041), ambient);
    return mix(color, dust, alpha);
}
#endif
