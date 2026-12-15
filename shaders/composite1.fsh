#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex3;
uniform sampler2D colortex5;
uniform sampler2D colortex1;
uniform sampler2D depthtex0;
uniform float viewWidth;
uniform float viewHeight;

in vec2 texcoord;

// Half-resolution (0.5 x 0.5) Shared 3x3 Bilateral Spatial Denoiser:
//   Out 0 (colortex7):  Depth+Normal denoised Colored SSGI (also next-frame temporal feedback!)
//   Out 1 (colortex10): Depth-aware filtered Godray illumination + depth (also next-frame feedback!)
/* RENDERTARGETS: 7,10 */
layout(location = 0) out vec4 outSSGIDenoised;
layout(location = 1) out vec4 outGodrayFiltered;

void main() {
    #if SSGI_QUALITY == 0 && GODRAYS_QUALITY == 0
    outSSGIDenoised = vec4(0.0);
    outGodrayFiltered = vec4(0.0);
    return;
    #else
    float centerDepth = texture(depthtex0, texcoord).r;
    bool isSky = (centerDepth >= 0.9999);
    vec2 halfPx = 2.0 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));

    #if SSGI_QUALITY > 0
    vec3 centerN = isSky ? vec3(0.0, 0.0, 1.0) : octDecode(texture(colortex1, texcoord).xy);
    vec3 ssgiAccum = vec3(0.0);
    float ssgiWSum = 0.0;
    #endif

    #if GODRAYS_QUALITY > 0
    float grAccum = 0.0;
    float grWSum = 0.0;
    #endif

    for (int ox = -1; ox <= 1; ox++) {
        for (int oy = -1; oy <= 1; oy++) {
            vec2 sUv = clamp(texcoord + vec2(float(ox), float(oy)) * halfPx * 1.5, vec2(0.001), vec2(0.999));
            float sDepth = texture(depthtex0, sUv).r;
            float spatialW = (ox == 0 && oy == 0) ? 4.0 : ((ox == 0 || oy == 0) ? 2.0 : 1.0);
            float depthW = exp(-abs(sDepth - centerDepth) * 1600.0);

            #if SSGI_QUALITY > 0
            if (!isSky && sDepth < 0.9999) {
                vec3 sN = octDecode(texture(colortex1, sUv).xy);
                float normW = pow(max(dot(centerN, sN), 0.0), 4.0);
                float w = spatialW * depthW * normW + 0.001;
                ssgiAccum += texture(colortex5, sUv).rgb * w;
                ssgiWSum += w;
            }
            #endif

            #if GODRAYS_QUALITY > 0
            float gDepthW = isSky ? float(sDepth >= 0.9995) : depthW;
            float gw = spatialW * gDepthW + 0.002;
            grAccum += max(texture(colortex3, sUv).r, 0.0) * gw;
            grWSum += gw;
            #endif
        }
    }

    #if SSGI_QUALITY > 0
    outSSGIDenoised = isSky ? vec4(0.0) : vec4(ssgiAccum / max(ssgiWSum, 1e-4), 1.0);
    #else
    outSSGIDenoised = vec4(0.0);
    #endif

    #if GODRAYS_QUALITY > 0
    outGodrayFiltered = vec4(grAccum / max(grWSum, 1e-4), centerDepth, 0.0, 1.0);
    #else
    outGodrayFiltered = vec4(0.0);
    #endif
    #endif
}
