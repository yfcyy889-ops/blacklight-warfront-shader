#version 330 compatibility
#extension GL_ARB_shader_image_load_store : require

#include "/lib/settings.glsl"
#include "/lib/shadow_distort.glsl"
#include "/lib/voxel_gi.glsl"

in vec4 mc_Entity;
in vec3 at_midBlock;

uniform mat4 shadowModelViewInverse;
uniform vec3 cameraPosition;
uniform int renderStage;

#if VOXEL_GI > 0
layout(r32ui) uniform uimage3D voxelDataImg;
#endif

out vec2 texcoord;
out vec4 glcolor;
out float blockId;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor = gl_Color;
    blockId = mc_Entity.x;

    vec4 shadowViewPos = gl_ModelViewMatrix * gl_Vertex;

    #if VOXEL_GI > 0
    // Camera-centered 96x64x96 3D Voxelization (1 write per quad via gl_VertexID & 3 == 0):
    // Captures opaque architectural walls + Blacklight crimson biomass, streetlamps & tactical consoles!
    if ((gl_VertexID & 3) == 0) {
        int id = int(mc_Entity.x + 0.5);
        bool isSolidStage = false;
        bool isCutoutStage = false;
        bool isTransStage = false;

        #ifdef MC_RENDER_STAGE_TERRAIN_SOLID
        if (renderStage == MC_RENDER_STAGE_TERRAIN_SOLID) isSolidStage = true;
        #endif
        #ifdef MC_RENDER_STAGE_TERRAIN_CUTOUT
        if (renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT) isCutoutStage = true;
        #endif
        #ifdef MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED
        if (renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED) isCutoutStage = true;
        #endif
        #ifdef MC_RENDER_STAGE_TERRAIN_TRANSLUCENT
        if (renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT) isTransStage = true;
        #endif

        if (isSolidStage || isCutoutStage || (isTransStage && id == 10020)) {
            vec3 playerPos = (shadowModelViewInverse * shadowViewPos).xyz;
            // Early 3-scalar radius reject skips ~95% of shadow-frustum skyscrapers outside +/-32m voxel volume!
            if (abs(playerPos.x) < 33.5 && abs(playerPos.y) < 25.5 && abs(playerPos.z) < 33.5) {
                vec3 blockCenterWorld = playerPos + cameraPosition + at_midBlock * (1.0 / 64.0);
                ivec3 voxelCoord = ivec3(floor(blockCenterWorld)) - getVoxelGridOrigin(cameraPosition);

                if (inVoxelBounds(voxelCoord)) {
                    uint voxelBits = 0u;
                    if (id == 10024) {
                        // Blacklight living crimson biomass & hive cores
                        voxelBits = packVoxelEmitter(vec3(1.0, 0.14, 0.08), 1.45, true);
                    } else if (id == 10020) {
                        if (isSolidStage) {
                            // Urban streetlamps, sea lanterns, glowstone & military searchlights
                            voxelBits = packVoxelEmitter(vec3(1.0, 0.78, 0.46), 1.50, true);
                        } else {
                            // Torches, lanterns, fire, campfires & lava
                            voxelBits = packVoxelEmitter(vec3(1.0, 0.56, 0.20), 1.65, false);
                        }
                    } else if (id == 10022) {
                        if (isSolidStage) {
                            // Blackwatch command consoles & tactical HUD terminals
                            voxelBits = packVoxelEmitter(vec3(0.24, 0.88, 1.0), 1.25, true);
                        } else {
                            // Redstone tactical indicators
                            voxelBits = packVoxelEmitter(vec3(1.0, 0.18, 0.10), 0.95, false);
                        }
                    } else if (isSolidStage && id != 10004 && id != 10008 && id != 10010) {
                        // Solid opaque concrete/brick/steel wall occluder
                        voxelBits = VOXEL_OPAQUE_BIT;
                    }

                    if (voxelBits == VOXEL_OPAQUE_BIT) {
                        // Avoid 6-face L2 atomic contention on already-marked solid walls
                        if (imageLoad(voxelDataImg, voxelCoord).r == 0u) {
                            imageAtomicMax(voxelDataImg, voxelCoord, voxelBits);
                        }
                    } else if (voxelBits != 0u) {
                        imageAtomicMax(voxelDataImg, voxelCoord, voxelBits);
                    }
                }
            }
        }
    }
    #endif

    vec4 clipPos = gl_ProjectionMatrix * shadowViewPos;
    clipPos.xyz = distortShadowClip(clipPos.xyz);
    gl_Position = clipPos;
}
