#version 330 compatibility

#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec4 entityColor;

in vec2 texcoord;
in vec4 glcolor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor0;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    if (tex.a < 0.01) discard;
    vec3 col = mix(tex.rgb, entityColor.rgb, entityColor.a);
    outColor0 = vec4(srgbToLinear(col) * 1.65, tex.a);
}
