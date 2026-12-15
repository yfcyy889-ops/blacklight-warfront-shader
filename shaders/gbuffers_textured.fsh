#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform vec3 upPosition;
uniform float rainStrength;

in vec2 texcoord;
in vec4 glcolor;

/* RENDERTARGETS: 0,1,11 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;
layout(location = 2) out vec4 outVfxCoverage;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    // Matches MegaSiegeHordeRenderer binary alpha cutout for crisp 20K zombie sprite & corpse ramp silhouettes
    if (tex.a < 0.1) discard;

    vec3 colLin = srgbToLinear(tex.rgb);
    TimeFactors tf = computeTimeFactors(sunPosition, upPosition);

    // Harmonize far zombie horde & ramps with time-of-day while preserving NIGHT_VISIBILITY combat clarity
    vec3 dayTint   = vec3(1.04, 1.02, 0.99);
    vec3 duskTint  = vec3(1.18, 0.80, 0.62);
    vec3 nightTint = vec3(0.40, 0.46, 0.54) * (0.72 + 0.35 * NIGHT_VISIBILITY);

    vec3 envTint = mix(nightTint, dayTint, tf.dayFactor);
    envTint = mix(envTint, duskTint, tf.duskFactor * 0.80);
    envTint = mix(envTint, mix(vec3(0.28, 0.36, 0.48), vec3(0.76, 0.80, 0.86), tf.dayFactor), rainStrength * 0.55);

    // Preserve the atlas contrast between pale faces, clothing and boot silhouettes
    // after subpixel integration. Reciprocal clip W survives the horde's GL_DEPTH_CLAMP.
    float farNight = tf.nightFactor * smoothstep(75.0, 130.0, 1.0 / max(gl_FragCoord.w, 1e-5));
    float chroma = max(tex.r, max(tex.g, tex.b)) - min(tex.r, min(tex.g, tex.b));
    float matte = 1.0 - smoothstep(0.20, 0.42, chroma);
    float detail = smoothstep(0.26, 0.49, luma(tex.rgb));
    colLin *= mix(1.0, mix(0.76, 1.52, detail), farNight * matte);

    outColor0 = vec4(colLin * envTint, tex.a);
    outVfxCoverage = vec4(0.0);
    // The textured cutout tag selects far-sprite TAA and stays above the puddle exclusion threshold.
    outColor1 = vec4(0.5, 0.5, 0.0, 0.945);
}
