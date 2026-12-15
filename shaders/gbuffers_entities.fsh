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
uniform vec4 entityColor;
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

/* RENDERTARGETS: 0,1,11 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;
layout(location = 2) out vec4 outVfxCoverage;

void main() {
    vec4 tex = texture(gtexture, texcoord) * glcolor;
    // Preserve soft fading tracers, muzzle flashes, smoke & thermobaric shockwaves (no 0.1 cutoff!)
    if (tex.a < 0.004) discard;

    // Apply Minecraft hurt flash / creeper flash overlay
    vec3 baseSrgb = mix(tex.rgb, entityColor.rgb, entityColor.a);
    vec3 albedoLinear = srgbToLinear(baseSrgb);
    vec2 lm = normalizeLightmap(lmcoord);

    vec3 N = normalize(viewNormal);
    vec3 wN = normalize(worldNormal);

    // Blacklight R12 GunplayVisuals / Emergency Vehicle Strobe / Combat VFX detection:
    // CRITICAL: Civilians/NPCs standing outdoors at noon next to a market lantern (lm.x=1, lm.y=1) must NEVER trigger emissiveVfx!
    // Allow translucent VFX (tex.a < 0.985), pure neon emergency strobes/brake lights (red/blue), and nighttime white headlights!
    TimeFactors tfEnt = computeTimeFactors(sunPosition, upPosition);
    float maxC = max(baseSrgb.r, max(baseSrgb.g, baseSrgb.b));
    float minC = min(baseSrgb.r, min(baseSrgb.g, baseSrgb.b));
    float chroma = maxC - minC;
    bool fullBright = (lm.x > 0.96 && lm.y > 0.96);
    bool isPureRedLight  = (baseSrgb.r > 0.78 && baseSrgb.r > baseSrgb.g * 2.15 && baseSrgb.r > baseSrgb.b * 2.15);
    bool isPureBlueLight = (baseSrgb.b > 0.76 && baseSrgb.b > baseSrgb.r * 2.00 && baseSrgb.b > baseSrgb.g * 1.15);
    bool isNightHeadlight = (tfEnt.nightFactor > 0.30) && (minC > 0.84);
    bool isNightHotLight  = (tfEnt.nightFactor > 0.30) && (maxC > 0.80 && chroma > 0.48);
    bool isTranslucentVfx = (tex.a < 0.985) && (maxC > 0.45);
    bool emissiveVfx = fullBright && (isTranslucentVfx || isPureRedLight || isPureBlueLight || isNightHeadlight || isNightHotLight);

    if (emissiveVfx) {
        // Keep night headlights, brake lights, red-blue police/ambulance/firetruck strobes & explosions vivid with crisp HDR pop!
        float dayVfxCap = mix(1.0, 0.72, tfEnt.dayFactor * float(!isTranslucentVfx));
        float hdrBoost = mix(1.22, 2.15, saturate(maxC * 0.75 + chroma * 0.65)) * dayVfxCap;
        // Keep opaque, full-bright emergency lenses above the midnight bright pass.
        float lens = float(isPureRedLight || isPureBlueLight || isNightHeadlight);
        hdrBoost += 0.48 * tfEnt.nightFactor * lens * smoothstep(0.88, 0.99, tex.a);
        outColor0 = vec4(albedoLinear * hdrBoost, tex.a);
        outVfxCoverage = vec4(0.0, 0.0, 0.0, outColor0.a);
        outColor1 = vec4(octEncode(N), 0.0, 0.96);
        return;
    }

    vec3 L = normalize(shadowLightPosition);
    float NdotL = dot(N, L);

    vec3 shadowFactor = sampleWarfrontShadow(
        shadowtex0, shadowtex1, shadowcolor0,
        playerPos, wN, max(NdotL, 0.0),
        shadowModelView, shadowProjection, gl_FragCoord.xy
    );

    LightResult lit = computeWarfrontLighting(
        albedoLinear, viewPos, N, wN, playerPos, cameraPosition,
        lm, 1.0, 0, true,
        sunPosition, shadowLightPosition, upPosition,
        rainStrength, wetness, nightVision, frameTimeCounter,
        shadowFactor
    );

    outColor0 = vec4(lit.color, tex.a);
    outVfxCoverage = vec4(0.0, 0.0, 0.0, outColor0.a);
    // Tag entity pixels (w = 0.96) so composite1 softens screen-space AO on small distant units (zero ink-black crush!)
    outColor1 = vec4(octEncode(N), 0.0, 0.96);
}
