#include "/lib/settings.glsl"
#include "/lib/common.glsl"
uniform int frameCounter;
uniform float viewWidth;
uniform float viewHeight;
out vec4 lodColor;
out vec3 lodViewPos;
out vec3 lodViewNormal;
out vec2 lodLight;
flat out int lodMaterial;
void main() {
    vec4 p = gl_ModelViewMatrix * gl_Vertex;
    lodViewPos = p.xyz;
    lodViewNormal = gl_NormalMatrix * gl_Normal;
    lodColor = gl_Color;
    lodLight = gl_MultiTexCoord2.xy;
    lodMaterial = dhMaterialId; // Supplied in the vertex stage by Iris.
    vec4 clip = gl_ProjectionMatrix * p;
    clip.xy += getTaaClipJitter(frameCounter, viewWidth, viewHeight) * clip.w;
    gl_Position = clip;
}
