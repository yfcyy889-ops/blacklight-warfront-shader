#version 330 compatibility

#include "/lib/settings.glsl"

uniform sampler2D colortex0;

in vec2 texcoord;

// Persistent TAA History Store -> colortex6 (colortex6Clear = false; zero read-write hazards!)
/* RENDERTARGETS: 6 */
layout(location = 0) out vec4 outTaaHistory;

void main() {
    #ifdef TAA_ENABLED
    outTaaHistory = vec4(max(texture(colortex0, texcoord).rgb, vec3(0.0)), 1.0);
    #else
    outTaaHistory = vec4(0.0);
    #endif
}
