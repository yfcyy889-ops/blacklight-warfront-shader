#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex3;
uniform float viewWidth;
uniform float viewHeight;

in vec2 texcoord;

// Half-res (0.5 x 0.5) Wide Vertical Bloom Finishing Pass (colortex3 -> colortex2 for final.fsh)
/* RENDERTARGETS: 2 */
layout(location = 0) out vec4 outBloomFinal;

void main() {
    #if BLOOM_QUALITY == 0
    outBloomFinal = vec4(0.0);
    return;
    #endif

    float py = 1.50 / max(viewHeight, 1.0);

    #if BLOOM_QUALITY == 1
    float offs[5] = float[5](-4.5, -2.0, 0.0, 2.0, 4.5);
    float w[5]    = float[5](0.12, 0.24, 0.28, 0.24, 0.12);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 5; i++) {
        sum += texture(colortex3, vec2(texcoord.x, clamp(texcoord.y + offs[i] * py, 0.001, 0.999))).rgb * w[i];
    }
    outBloomFinal = vec4(sum, 1.0);

    #elif BLOOM_QUALITY == 2
    float offs[9] = float[9](-6.0, -4.0, -2.5, -1.2, 0.0, 1.2, 2.5, 4.0, 6.0);
    float w[9]    = float[9](0.025, 0.055, 0.110, 0.195, 0.230, 0.195, 0.110, 0.055, 0.025);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 9; i++) {
        sum += texture(colortex3, vec2(texcoord.x, clamp(texcoord.y + offs[i] * py, 0.001, 0.999))).rgb * w[i];
    }
    outBloomFinal = vec4(sum, 1.0);

    #else
    float offs[11] = float[11](-10.0, -7.5, -5.2, -3.2, -1.5, 0.0, 1.5, 3.2, 5.2, 7.5, 10.0);
    float w[11]    = float[11](0.018, 0.036, 0.068, 0.118, 0.175, 0.170, 0.175, 0.118, 0.068, 0.036, 0.018);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 11; i++) {
        sum += texture(colortex3, vec2(texcoord.x, clamp(texcoord.y + offs[i] * py, 0.001, 0.999))).rgb * w[i];
    }
    outBloomFinal = vec4(sum, 1.0);
    #endif
}
