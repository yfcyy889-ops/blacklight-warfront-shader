#version 330 compatibility

uniform sampler2D gtexture;

in vec2 texcoord;
in vec4 glcolor;
in float blockId;

layout(location = 0) out vec4 shadowColorOut;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    if (tex.a < 0.1) discard;

    // Water casts soft aqua caustics tint rather than harsh opaque black
    int id = int(blockId + 0.5);
    if (id == 10008) {
        shadowColorOut = vec4(vec3(0.55, 0.78, 0.90), 0.35);
    } else {
        shadowColorOut = tex;
    }
}
