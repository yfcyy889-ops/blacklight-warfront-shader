#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

in vec4 mc_Entity;

uniform mat4 gbufferModelViewInverse;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 viewNormal;
out vec3 worldNormal;
out vec3 viewPos;
out vec3 playerPos;
out float blockId;

void main() {
    vec4 vPos = gl_ModelViewMatrix * gl_Vertex;
    viewPos = vPos.xyz;
    playerPos = (gbufferModelViewInverse * vPos).xyz;

    vec3 nRaw = gl_NormalMatrix * gl_Normal;
    float nLen = length(nRaw);
    viewNormal = nLen > 1e-5 ? (nRaw / nLen) : vec3(0.0, 1.0, 0.0);
    worldNormal = normalize(mat3(gbufferModelViewInverse) * viewNormal);

    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor = gl_Color;
    blockId = mc_Entity.x;

    vec4 clipPos = gl_ProjectionMatrix * vPos;
    clipPos.xy += getTaaClipJitter(frameCounter, viewWidth, viewHeight) * clipPos.w;
    gl_Position = clipPos;
}
