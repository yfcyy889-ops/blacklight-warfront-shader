#version 330 compatibility

#include "/lib/settings.glsl"

uniform sampler2D colortex0;

in vec2 texcoord;

// Pre-translucent opaque HDR scene snapshot for true Snell underwater refraction in gbuffers_water.fsh
/* RENDERTARGETS: 8 */
layout(location = 0) out vec4 outOpaqueSnapshot;

void main() {
    #ifdef WATER_REFRACTION
    outOpaqueSnapshot = texture(colortex0, texcoord);
    #else
    outOpaqueSnapshot = vec4(0.0);
    #endif
}
