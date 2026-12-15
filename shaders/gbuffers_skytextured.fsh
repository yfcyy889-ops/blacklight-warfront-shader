#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 upPosition;
uniform float rainStrength;

in vec2 texcoord;
in vec4 glcolor;
in vec3 viewDirOut;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor0;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    if (tex.a < 0.01) discard;

    vec3 dir = normalize(viewDirOut);
    vec3 sunDir = normalize(sunPosition);
    vec3 moonDir = normalize(moonPosition);
    float isSunSide = smoothstep(0.5, 0.92, dot(dir, sunDir));
    float isMoonSide = smoothstep(0.5, 0.92, dot(dir, moonDir));

    // Discard vanilla blocky square sun (our smooth physical HDR sun disc is already in gbuffers_skybasic)
    if (isSunSide > 0.5) {
        discard;
    }

    // Keep crisp silver-blue textured Moon (so moon phases remain visible over night Futian)
    if (isMoonSide > 0.5) {
        vec3 moonCol = srgbToLinear(tex.rgb) * vec3(1.15, 1.32, 1.65) * (1.0 - rainStrength * 0.85);
        outColor0 = vec4(moonCol, tex.a * (1.0 - rainStrength * 0.85));
        return;
    }

    // Custom skyboxes / other textured sky elements pass through cleanly in linear space
    outColor0 = vec4(srgbToLinear(tex.rgb), tex.a);
}
