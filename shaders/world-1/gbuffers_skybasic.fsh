#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform float viewWidth;
uniform float viewHeight;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 fogColor;
uniform float frameTimeCounter;

/* RENDERTARGETS: 0,1 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec3 viewDir = normalize(screenToView(uv, 1.0, gbufferProjectionInverse));
    vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * viewDir);

    vec3 fogLin = max(srgbToLinear(fogColor), vec3(0.06, 0.012, 0.008));
    float elev = abs(worldDir.y);
    float band = pow(1.0 - saturate(elev), 2.4);

    // Drifting volcanic ash & molten cavern haze harmonized with Nether biome fog
    vec2 p = worldDir.xz / (elev + 0.35);
    float ash = fbm2(p * 1.4 + vec2(frameTimeCounter * 0.03, -frameTimeCounter * 0.02));
    vec3 cavernRoof = fogLin * 0.38 + vec3(0.025, 0.006, 0.004);
    vec3 magmaHorizon = fogLin * 1.15 + vec3(0.18, 0.035, 0.010);
    vec3 sky = mix(cavernRoof, magmaHorizon, band);
    sky *= 0.85 + 0.30 * ash;

    outColor0 = vec4(max(sky, vec3(0.0)), 1.0);
    outColor1 = vec4(0.0, 0.0, 0.0, 0.0);
}
