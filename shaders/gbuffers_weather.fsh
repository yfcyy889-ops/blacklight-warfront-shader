#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform vec3 upPosition;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;

/* RENDERTARGETS: 0,11 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outVfxCoverage;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    if (tex.a < 0.05) discard;

    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
    vec2 lm = normalizeLightmap(lmcoord);

    // Desaturate bright royal-blue vanilla rain.png into sleek translucent cinematic silver-mist rain sheets!
    float mono = luma(tex.rgb);
    vec3 rainCol = mix(vec3(0.20, 0.27, 0.38) * NIGHT_VISIBILITY, vec3(0.56, 0.61, 0.68), tf.dayFactor);
    rainCol += vec3(0.75, 0.48, 0.28) * pow(lm.x, 1.8) * 0.70;

    outColor0 = vec4(vec3(pow(max(mono, 0.0), 2.2)) * rainCol, tex.a * 0.22);
    outVfxCoverage = vec4(0.0, 0.0, 0.0, outColor0.a);
}
