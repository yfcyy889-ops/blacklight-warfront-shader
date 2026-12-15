#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex2;
uniform float viewWidth;
uniform float viewHeight;

in vec2 texcoord;

// Half-res (0.5 x 0.5) Wide Horizontal Bloom + Optional Anamorphic Cinema Combat Streak (colortex2 -> colortex3)
/* RENDERTARGETS: 3 */
layout(location = 0) out vec4 outBloomH;

void main() {
    #if BLOOM_QUALITY == 0
    outBloomH = vec4(0.0);
    return;
    #endif

    float px = 1.50 / max(viewWidth, 1.0);

    #if BLOOM_QUALITY == 1
    float offs[5] = float[5](-4.5, -2.0, 0.0, 2.0, 4.5);
    float w[5]    = float[5](0.12, 0.24, 0.28, 0.24, 0.12);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 5; i++) {
        sum += texture(colortex2, vec2(clamp(texcoord.x + offs[i] * px, 0.001, 0.999), texcoord.y)).rgb * w[i];
    }
    #elif BLOOM_QUALITY == 2
    // Gapless tight-core Gaussian-exponential kernel (eliminates mottled cotton lamp halos in 03!)
    float offs[9] = float[9](-6.0, -4.0, -2.5, -1.2, 0.0, 1.2, 2.5, 4.0, 6.0);
    float w[9]    = float[9](0.025, 0.055, 0.110, 0.195, 0.230, 0.195, 0.110, 0.055, 0.025);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 9; i++) {
        sum += texture(colortex2, vec2(clamp(texcoord.x + offs[i] * px, 0.001, 0.999), texcoord.y)).rgb * w[i];
    }
    #else
    float offs[11] = float[11](-10.0, -7.5, -5.2, -3.2, -1.5, 0.0, 1.5, 3.2, 5.2, 7.5, 10.0);
    float w[11]    = float[11](0.018, 0.036, 0.068, 0.118, 0.175, 0.170, 0.175, 0.118, 0.068, 0.036, 0.018);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 11; i++) {
        sum += texture(colortex2, vec2(clamp(texcoord.x + offs[i] * px, 0.001, 0.999), texcoord.y)).rgb * w[i];
    }
    #endif

    #ifdef ANAMORPHIC_FLARE
    vec3 streak = vec3(0.0);
    float sOffs[6] = float[6](-26.0, -18.0, -10.0, 10.0, 18.0, 26.0);
    float sW[6]    = float[6](0.10, 0.18, 0.24, 0.24, 0.18, 0.10);
    for (int j = 0; j < 6; j++) {
        vec3 s = texture(colortex2, vec2(clamp(texcoord.x + sOffs[j] * px, 0.001, 0.999), texcoord.y)).rgb;
        streak += max(s - vec3(0.72), vec3(0.0)) * sW[j];
    }
    sum += streak * vec3(0.14, 0.16, 0.22);
    #endif

    outBloomH = vec4(sum, 1.0);
}
