#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"
#include "/lib/sky.glsl"
#include "/lib/lighting.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform sampler2D shadowtex0;
uniform sampler2DShadow shadowtex1;
uniform sampler2D shadowcolor0;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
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
in vec3 viewTangent;
in float tangentSign;
in vec3 viewPos;
in vec3 playerPos;
in float blockId;

/* RENDERTARGETS: 0,1 */
layout(location = 0) out vec4 outColor0;
layout(location = 1) out vec4 outColor1;

void main() {
    vec4 tex = texture(gtexture, texcoord);
    if (tex.a < 0.1) discard;

    // With separateAo=true in shaders.properties, glcolor.rgb is biome/block tint and glcolor.a is vanilla AO
    vec3 albedoLinear = srgbToLinear(tex.rgb * glcolor.rgb);
    float ao = saturate(glcolor.a);
    vec2 lm = normalizeLightmap(lmcoord);
    int id = int(blockId + 0.5);

    vec3 N = normalize(viewNormal);
    vec3 wN = normalize(worldNormal);
    vec3 L = normalize(shadowLightPosition);
    float camDist = length(viewPos);

    // 1) Optional LabPBR 1.3 Resource Pack Auto-Detection (seamless Auto-PBR fallback when vanilla textures are used!)
    vec3 litN = N;
    bool usedLabNormal = false;
    vec4 labSpec = vec4(0.0);

    #ifdef LABPBR_SUPPORT
    float labMaxDist = (SHADOW_QUALITY >= 3) ? 80.0 : 52.0;
    if (camDist < labMaxDist) {
        vec4 nSample = texture(normals, texcoord);
        vec2 nXY = nSample.xy * 2.0 - 1.0;
        vec3 rawT = viewTangent - N * dot(viewTangent, N);
        float rawTLen = length(rawT);
        if (dot(nXY, nXY) > 0.0015 && rawTLen > 1e-4) {
            vec3 T = rawT / rawTLen;
            vec3 B = cross(N, T) * tangentSign;
            float nZ = sqrt(max(1.0 - dot(nXY, nXY), 0.01));
            vec3 tNorm = normalize(vec3(nXY, nZ));
            float rainFlatten = mix(1.0, 0.35, rainStrength * smoothstep(0.65, 0.90, wN.y));
            tNorm = normalize(mix(vec3(0.0, 0.0, 1.0), tNorm, rainFlatten));
            litN = normalize(T * tNorm.x + B * tNorm.y + N * tNorm.z);
            ao *= mix(0.60, 1.0, saturate(nSample.b));
            usedLabNormal = true;
        }
        labSpec = texture(specular, texcoord);
    }
    #endif

    // 2) Procedural Auto-PBR Relief Normal via screen-space surface derivative bump mapping (zero atlas bleed!)
    #ifdef AUTO_PBR_NORMALS
    if (!usedLabNormal && id != 10004 && camDist < 52.0) {
        float bumpFade = 1.0 - smoothstep(18.0, 52.0, camDist);
        float texH = luma(tex.rgb);
        // Vanilla concrete textures have near-zero pixel variance; add subtle distance-faded micro-aggregate relief!
        if (id == 10012 && camDist < 32.0) {
            vec2 microUv = mod(playerPos.xz + cameraPosition.xz, 512.0);
            float microFade = 1.0 - smoothstep(10.0, 32.0, camDist);
            texH += (valueNoise(microUv * 12.0) - 0.5) * 0.085 * microFade;
        }
        vec3 dPosX = dFdx(viewPos);
        vec3 dPosY = dFdy(viewPos);
        float dhX = clamp(dFdx(texH), -0.35, 0.35);
        float dhY = clamp(dFdy(texH), -0.35, 0.35);
        vec3 r1 = cross(dPosY, N);
        vec3 r2 = cross(N, dPosX);
        float det = dot(dPosX, r1);
        if (abs(det) > 1e-6) {
            float bumpScale = (id == 10014 || id == 10024) ? 0.044 : 0.030;
            // Water film fills micro-roughness on horizontal wet roads/curbs during rain (silky reflections, zero specular sparkle!)
            float rainFlatten = mix(1.0, 0.22, rainStrength * smoothstep(0.65, 0.90, wN.y));
            vec3 surfGrad = sign(det) * (dhX * r1 + dhY * r2);
            litN = normalize(abs(det) * N - (bumpScale * bumpFade * rainFlatten) * surfGrad);
        }
    }
    #endif

    float NdotL = dot(litN, L);

    vec3 shadowFactor = sampleWarfrontShadow(
        shadowtex0, shadowtex1, shadowcolor0,
        playerPos, wN, max(NdotL, id == 10004 ? 0.35 : 0.0),
        shadowModelView, shadowProjection, gl_FragCoord.xy
    );

    // Dynamic moving storm-cloud shadows cast across Futian streets & skyscrapers (zero ALU cost at night/heavy rain/far RTS!)
    if (rainStrength < 0.88 && camDist < 135.0) {
        vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
        if (sunDirWorld.y > 0.05) {
            shadowFactor *= computeCloudShadow(playerPos + cameraPosition, sunDirWorld, rainStrength, frameTimeCounter);
        }
    }

    LightResult lit = computeWarfrontLighting(
        albedoLinear, viewPos, litN, wN, playerPos, cameraPosition,
        lm, ao, id, false,
        sunPosition, shadowLightPosition, upPosition,
        rainStrength, wetness, nightVision, frameTimeCounter,
        shadowFactor
    );

    // Optional LabPBR 1.3 specular/metal/emissive enhancement when a PBR resource pack provides non-zero _s data
    #ifdef LABPBR_SUPPORT
    if (labSpec.r > 0.015 || labSpec.g > 0.015 || (labSpec.a > 0.01 && labSpec.a < 0.996)) {
        float labRough = clamp(pow(1.0 - labSpec.r, 2.0), 0.06, 0.95);
        bool labMetal = (labSpec.g >= 229.5 / 255.0);
        vec3 labF0 = labMetal ? albedoLinear : vec3(max(labSpec.g, 0.03));
        vec3 V = normalize(-viewPos);
        TimeFactors tf = computeTimeFactors(sunPosition, upPosition);
        vec3 sunC = mix(vec3(0.11, 0.18, 0.33), vec3(1.26, 1.19, 1.09), tf.dayFactor);
        sunC = mix(sunC, vec3(1.96, 0.90, 0.30), tf.duskFactor * 0.90) * (1.0 - rainStrength * 0.85);
        lit.color += sunC * shadowFactor * computeGGXSpecular(litN, V, L, labRough, labF0) * 0.85;
        if (labSpec.a > 0.01 && labSpec.a < 0.996) {
            lit.color += albedoLinear * (labSpec.a * 2.4);
        }
        if (labRough < 0.25 && rainStrength < 0.15) {
            lit.reflectivity = max(lit.reflectivity, (1.0 - labRough * 3.5) * 0.45);
            lit.roughness = max(min(lit.roughness, labRough), 0.18);
        }
    }
    #endif

    // Apply gentle raindrop ripple perturbation to puddle reflection normal
    vec3 outNormal = litN;
    if (dot(lit.puddleRipple, lit.puddleRipple) > 1e-6) {
        vec3 rippledWorldN = normalize(vec3(wN.x + lit.puddleRipple.x * 0.32, wN.y, wN.z + lit.puddleRipple.y * 0.32));
        outNormal = normalize(mat3(gbufferModelView) * rippledWorldN);
    }

    outColor0 = vec4(lit.color, tex.a);
    outColor1 = vec4(octEncode(outNormal), lit.reflectivity, lit.roughness);
}
