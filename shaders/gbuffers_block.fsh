#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/lighting.glsl"

uniform sampler2D gtexture;
uniform sampler2D shadowtex0;
uniform sampler2DShadow shadowtex1;
uniform sampler2D shadowcolor0;

uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 shadowLightPosition;
uniform vec3 upPosition;
uniform float rainStrength;
uniform float wetness;
uniform float nightVision;
uniform float frameTimeCounter;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 viewNormal;
in vec3 worldNormal;
in vec3 viewPos;
in vec3 playerPos;

/* RENDERTARGETS: 0,1 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    if (tex.a < 0.05) discard;

    vec3 albedoLinear = srgbToLinear(tex.rgb);
    vec2 lm = normalizeLightmap(lmcoord);
    vec3 N = normalize(viewNormal);
    vec3 wN = normalize(worldNormal);
    vec3 L = normalize(shadowLightPosition);

    vec3 shadowFactor = sampleWarfrontShadow(
        shadowtex0, shadowtex1, shadowcolor0,
        playerPos, wN, max(dot(N, L), 0.0),
        shadowModelView, shadowProjection, gl_FragCoord.xy
    );

    LightResult lit = computeWarfrontLighting(
        albedoLinear, viewPos, N, wN, playerPos, cameraPosition,
        lm, 1.0, 0, false,
        sunPosition, shadowLightPosition, upPosition,
        rainStrength, wetness, nightVision, frameTimeCounter,
        shadowFactor
    );

    outColor0 = vec4(lit.color, tex.a);
    outColor1 = vec4(octEncode(N), 0.0, 0.88);
}
