#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;
uniform mat4 gbufferModelViewInverse;

out vec2 texcoord;
out vec4 glcolor;
out vec3 beaconRelative;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor = gl_Color;
    beaconRelative = (gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
    vec4 clipPos = ftransform();
    clipPos.xy += getTaaClipJitter(frameCounter, viewWidth, viewHeight) * clipPos.w;
    gl_Position = clipPos;
}
