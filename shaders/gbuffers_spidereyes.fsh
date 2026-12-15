#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform vec3 upPosition;

in vec2 texcoord;
in vec4 glcolor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor0;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    // Serves RenderType.entityTranslucentEmissive (BulletFlightVisualRenderer streaks, glowing infected/biomass eyes)
    if (tex.a <= 0.002) discard;

    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
    vec3 colLin = srgbToLinear(tex.rgb);
    float hdrGain = mix(1.45, 2.05, tf.nightFactor);

    outColor0 = vec4(colLin * hdrGain, tex.a);
}
