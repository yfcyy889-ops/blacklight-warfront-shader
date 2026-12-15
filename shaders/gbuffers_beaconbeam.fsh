#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform vec3 upPosition;
uniform float rainStrength;
uniform vec3 cameraPosition;
uniform int bedrockLevel;
uniform int heightLimit;

in vec2 texcoord;
in vec4 glcolor;
in vec3 beaconRelative;

/* RENDERTARGETS: 0,11 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outVfxCoverage;

// The production atlas maps the centre of each quarter-cell to the centre of its quad.
// Solve that affine UV-to-world map before alpha discard, regardless of sprite size or opacity.
float craterContactFade(vec2 cellCenterUV, float heat) {
    vec2 ux = dFdx(texcoord), uy = dFdy(texcoord);
    vec3 px = dFdx(beaconRelative), py = dFdy(beaconRelative);
    float det = ux.x * uy.y - ux.y * uy.x;
    vec3 normal = cross(px, py);
    if (abs(det) < 1e-12 || abs(normal.y) > 0.02 * length(normal)) return 1.0;

    vec2 offset = cellCenterUV - texcoord;
    vec2 steps = vec2(offset.x * uy.y - offset.y * uy.x, ux.x * offset.y - ux.y * offset.x) / det;
    vec3 world = cameraPosition + beaconRelative;
    vec3 center = world + steps.x * px + steps.y * py;
    if (center.y < 66.25 || center.y > 80.75) return 1.0;
    // R12 and R14 share these four artillery anchors on the y=64 fortress floor.
    float nearest = min(min(distance(center.xz, vec2(138.0, 1502.0)), distance(center.xz, vec2(196.0, 1470.0))),
                        min(distance(center.xz, vec2(162.0, 1418.0)), distance(center.xz, vec2(174.0, 1530.0))));
    return nearest < 0.5 ? smoothstep(0.0, mix(2.4, 3.6, heat), world.y - 64.0) : 1.0;
}

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    bool battlefieldAtlas = all(equal(textureSize(gtexture, 0), ivec2(512)));
    ivec2 cell = ivec2(floor(texcoord * 4.0));
    float contact = 1.0;
    if (battlefieldAtlas && cell.y == 0 && bedrockLevel == 0 && heightLimit == 320) {
        contact = craterContactFade((vec2(cell) + 0.5) * 0.25, tex.g);
    }
    if (tex.a <= 0.001) discard;

    vec3 colLin = srgbToLinear(tex.rgb);
    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
    float maxC = max(tex.r, max(tex.g, tex.b));
    float chroma = maxC - min(tex.r, min(tex.g, tex.b));

    // BattlefieldSkylineRenderer uses padded quarter-UV cells. Only (2,3) carries
    // a searchlight; grey smoke and the nearly white flare use other cells.
    bool coneCell = battlefieldAtlas && all(equal(cell, ivec2(2, 3)));
    float isSearchCone = float(coneCell) * (1.0 - smoothstep(0.14, 0.30, chroma));
    float coneRainFade = 1.0 - smoothstep(0.08, 0.55, rainStrength);
    float cellX = saturate((fract(texcoord.x * 4.0) - 0.016) / 0.968);
    float lateral = 1.0 - smoothstep(0.60, 1.0, abs(cellX * 2.0 - 1.0));
    float coneAlpha = lateral * mix(0.72, 1.0, smoothstep(0.0, 0.32, tex.a));
    float coneScale = mix(0.52, 0.10, tf.dayFactor) * coneRainFade;

    // Red saturates throughout a fireball. Green and blue distinguish white heat
    // from orange tongues and the single-colour floor carpet; coverage limits HDR to the core.
    bool fireCell = cell.y == 0 || (cell.y == 1 && cell.x != 2) ||
                    all(equal(cell, ivec2(2, 2))) || (cell.y == 3 && cell.x != 2);
    float warm = smoothstep(0.05, 0.35, tex.r - tex.b);
    float fire = battlefieldAtlas ? float(fireCell) : warm;
    float coverage = smoothstep(0.32, 0.88, tex.a);
    float core = pow(smoothstep(0.72, 0.99, maxC), 2.2)
               * smoothstep(0.60, 0.94, tex.g) * smoothstep(0.16, 0.65, tex.b)
               * coverage * smoothstep(0.55, 0.90, tex.a) * fire * (1.0 - isSearchCone);

    float pinkSpore = saturate((tex.r - tex.g) * 2.2) * saturate((tex.b - tex.g) * 1.8);
    colLin *= mix(vec3(1.0), vec3(1.06, 0.68, 0.64), pinkSpore * 0.65);
    vec3 smokeTint = mix(vec3(0.75, 0.80, 0.86), vec3(0.92), tf.dayFactor);
    smokeTint = mix(smokeTint, vec3(1.0, 0.87, 0.77), tf.duskFactor * 0.48);
    vec3 ember = colLin * vec3(1.15, 0.61, 0.40) * mix(0.52, 1.23, coverage);
    vec3 body = mix(colLin * smokeTint, ember, fire * smoothstep(0.30, 0.78, maxC));
    vec3 raw = mix(body, vec3(1.0, 0.92, 0.78) * mix(2.85, 3.10, tf.nightFactor), core);
    vec3 outRgb = raw / (1.0 + 0.24 * max(luma(raw) - 0.85, 0.0));
    outRgb = mix(outRgb, colLin * coneScale * lateral, isSearchCone);
    float outAlpha = tex.a * mix(1.0, coneAlpha * coneRainFade, isSearchCone);
    // Six napalm tongues overlap using straight-alpha blending. Their two atlas
    // cells have identical flat-yellow patches, so albedo alone cannot resolve
    // an interior. UV-anchored soot folds preserve detail as the camera moves.
    bool flameTongue = cell.y == 1 && cell.x <= 1;
    bool earlyBlast = cell.y == 0 && cell.x <= 1;
    bool groundGlow = all(equal(cell, ivec2(3, 3)));
    if (battlefieldAtlas && (flameTongue || earlyBlast || groundGlow)) {
        vec2 uv = fract(texcoord * 4.0);
        vec2 seed = vec2(cell) * vec2(7.1, 3.6);
        float curl = valueNoise(uv * vec2(5.2, 3.4) + seed);
        float grain = valueNoise(uv * vec2(18.0, 8.0) + vec2(2.6 * curl, -1.7 * curl) + seed);
        float fold = mix(curl, grain, 0.38);
        if (groundGlow) {
            // In the source atlas the same orange tile is used for both ground
            // carpets and ambient glows. Retain its opacity texture and surface detail.
            float intensity = maxC * mix(0.27, 0.64, fold);
            outRgb = intensity * vec3(0.62, 0.20, 0.064);
            outAlpha *= 0.34;
        } else {
            float heat = (0.62 * tex.g + 0.38 * tex.b) * mix(0.45, 1.30, fold)
                       * mix(0.68, 1.0, coverage);
            vec3 fuel = mix(vec3(0.10, 0.034, 0.016), vec3(0.88, 0.23, 0.044),
                            smoothstep(0.10, 0.67, heat));
            fuel = mix(fuel, vec3(1.65, 0.65, 0.13), smoothstep(0.50, 0.82, heat));
            float whiteHeat = smoothstep(0.76, 0.95, heat) * smoothstep(0.55, 0.90, tex.a);
            fuel += whiteHeat * vec3(0.54, 1.13, 1.38);
            if (flameTongue) {
                // atlasBillboard assigns v1 to the bottom. Padded UVs (.004 on a
                // quarter-cell) span .016..984. Ground cuts the sprite near v=.85
                // because the centre is only .70 half-heights above the street.
                vec2 local = clamp((uv - 0.016) / 0.968, 0.0, 1.0);
                float side = min(local.x, 1.0 - local.x);
                float edge = smoothstep(0.0, 0.11, side) * smoothstep(0.0, 0.12, local.y);
                float rootEnd = mix(0.78, 0.85, fold);
                float root = smoothstep(0.0, 0.20, rootEnd - local.y);
                // Let the ground receive ember colour through several translucent
                // tongues without accumulating a stack of identical bright soles.
                outAlpha *= edge * root * mix(0.60, 0.90, fold);
                float pocket = smoothstep(0.48, 0.76, fold) * root;
                vec3 burntFuel = fuel * vec3(0.67, 0.37, 0.32);
                fuel = mix(burntFuel, fuel + whiteHeat * vec3(0.48, 0.36, 0.14), pocket);
                fuel = mix(vec3(0.14, 0.042, 0.018), fuel, root);
            }
            float hotMaterial = smoothstep(0.12, 0.37, maxC - min(tex.g, tex.b));
            // A white fireball center has low chroma but is still burning.
            hotMaterial = max(hotMaterial, smoothstep(0.76, 0.98, tex.g) * coverage);
            outRgb = mix(colLin * smokeTint, fuel * maxC, hotMaterial);
            outAlpha *= mix(1.0, mix(0.40, 0.84, coverage) * mix(0.75, 1.0, fold), hotMaterial);
        }
    }
    outColor0 = vec4(outRgb, outAlpha * contact);
    outVfxCoverage = outColor0;
}
