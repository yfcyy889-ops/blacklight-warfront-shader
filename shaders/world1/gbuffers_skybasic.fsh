#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform float viewWidth;
uniform float viewHeight;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform float frameTimeCounter;

/* RENDERTARGETS: 0,1 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec3 viewDir = normalize(screenToView(uv, 1.0, gbufferProjectionInverse));
    vec3 wDir = normalize(mat3(gbufferModelViewInverse) * viewDir);

    // Deep obsidian cosmic void with subtle dimensional End nebula ribbons & crisp starfield
    float horizon = pow(1.0 - saturate(abs(wDir.y)), 3.2);
    vec3 voidCol = mix(vec3(0.005, 0.004, 0.012), vec3(0.024, 0.014, 0.044), horizon);

    vec2 nebCoord = vec2(atan(wDir.z, wDir.x) * 1.4, wDir.y * 3.8);
    float n1 = fbm2(nebCoord + vec2(frameTimeCounter * 0.008, 0.0));
    float n2 = fbm2(nebCoord * 2.1 - vec2(frameTimeCounter * 0.005, 1.7));
    float ribbon = smoothstep(0.46, 0.80, n1 * 0.65 + n2 * 0.35) * (0.35 + 0.65 * horizon);
    vec3 nebCol = mix(vec3(0.11, 0.04, 0.22), vec3(0.04, 0.14, 0.20), n2);
    vec3 sky = voidCol + nebCol * ribbon * 0.65;

    // Pinpoint End cosmic stars
    vec2 starCoord = (wDir.xz / (abs(wDir.y) + 0.28)) * 160.0;
    vec2 cell = floor(starCoord);
    vec2 cellUv = fract(starCoord) - vec2(0.5);
    float h = hash12(cell + vec2(wDir.y >= 0.0 ? 0.0 : 41.7, 0.0));
    if (h > 0.990) {
        vec2 jitterOff = (vec2(fract(h * 131.7), fract(h * 277.3)) - vec2(0.5)) * 0.42;
        float dist = length(cellUv - jitterOff);
        float dotShape = 1.0 - smoothstep(0.03, 0.22, dist);
        float twinkle = 0.72 + 0.28 * sin(frameTimeCounter * 1.6 + h * 900.0);
        float starI = ((h - 0.990) / 0.010) * dotShape * twinkle;
        vec3 starTint = mix(vec3(0.75, 0.82, 1.0), vec3(0.95, 0.72, 1.0), fract(h * 61.3));
        sky += starTint * starI * 0.95;
    }

    outColor0 = vec4(max(sky, vec3(0.0)), 1.0);
    outColor1 = vec4(0.0, 0.0, 0.0, 0.0);
}
