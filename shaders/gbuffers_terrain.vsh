#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

in vec4 mc_Entity;
in vec4 at_tangent;

uniform mat4 gbufferModelViewInverse;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 viewNormal;
out vec3 worldNormal;
out vec3 viewTangent;
out float tangentSign;
out vec3 viewPos;
out vec3 playerPos;
out float blockId;

void main() {
    vec4 vPos = gl_ModelViewMatrix * gl_Vertex;
    viewPos = vPos.xyz;
    playerPos = (gbufferModelViewInverse * vPos).xyz;

    vec3 rawNorm = gl_NormalMatrix * gl_Normal;
    float nLen = length(rawNorm);
    viewNormal = nLen > 1e-5 ? (rawNorm / nLen) : vec3(0.0, 1.0, 0.0);
    vec3 rawWN = mat3(gbufferModelViewInverse) * viewNormal;
    float wnLen = length(rawWN);
    worldNormal = wnLen > 1e-5 ? (rawWN / wnLen) : vec3(0.0, 1.0, 0.0);

    vec3 rawTan = gl_NormalMatrix * at_tangent.xyz;
    float tLen = length(rawTan);
    viewTangent = tLen > 1e-5 ? (rawTan / tLen) : vec3(1.0, 0.0, 0.0);
    tangentSign = at_tangent.w < 0.0 ? -1.0 : 1.0;

    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor = gl_Color;
    blockId = mc_Entity.x;

    vec4 clipPos = gl_ProjectionMatrix * vPos;
    clipPos.xy += getTaaClipJitter(frameCounter, viewWidth, viewHeight) * clipPos.w;
    gl_Position = clipPos;
}
