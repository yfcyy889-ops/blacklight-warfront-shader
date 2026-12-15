#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 cameraPosition;
uniform float far;
uniform int bedrockLevel;
uniform int heightLimit;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec4 glcolor;
out float viewDist;
out vec3 viewPos;
out vec3 playerPos;
out vec3 sunDirW;
out vec2 searchlightProfile;

void main() {
    vec4 vPos = gl_ModelViewMatrix * gl_Vertex;
    playerPos = (gbufferModelViewInverse * vPos).xyz;
    int corner = gl_VertexID & 3;
    vec3 world = playerPos + cameraPosition;
    // Only the Futian City's 8m, 252/255-opacity blue water deck uses this height and grid.
    // The CPU masks loaded chunks before Sodium finishes meshing them after a teleport.
    bool cityHeight = bedrockLevel == 0 && (heightLimit == 320 || heightLimit == 1536);
    if (cityHeight && abs(world.y - 62.85) < 0.04 && abs(gl_Color.a - 252.0 / 255.0) < 0.001
            && gl_Color.b > gl_Color.g + 0.004 && gl_Color.b > gl_Color.r + 0.009) {
        vec2 side = vec2(corner >= 2 ? 1.0 : -1.0, corner == 1 || corner == 2 ? 1.0 : -1.0);
        vec2 center = world.xz - side * 4.0;
        vec2 chunkOffset = floor(center / 16.0) - floor(cameraPosition.xz / 16.0);
        float coverageRing = length(chunkOffset) - far / 16.0;
        if (coverageRing >= -0.5 && coverageRing < 1.85 && center.x >= 332.0 && center.x < 568.0
                && center.y >= 1300.0 && center.y < 1785.0) {
            // Extend only camera-facing edges; all changes stay in the known bay footprint.
            vec2 towardCamera = step(vec2(0.0), side * (cameraPosition.xz - center));
            vec2 extended = clamp(world.xz + towardCamera * side * 24.0,
                                  min(world.xz, vec2(332.0, 1300.0)), max(world.xz, vec2(568.0, 1785.0)));
            vec2 delta = extended - world.xz;
            playerPos.xz += delta;
            vPos.xyz += mat3(gl_ModelViewMatrix) * vec3(delta.x, 0.0, delta.y);
        }
    }
    viewPos = vPos.xyz;
    // POSITION_COLOR cones carry no UV. Interpolate metric offset and half-width as a pair.
    bool lamp = all(lessThan(abs(gl_Color.rgb * 255.0 - vec3(240.0, 245.0, 219.0)), vec3(1.5)))
             && gl_Color.a < 0.25;
    float halfWidth = corner < 2 ? 3.8 : 0.35;
    searchlightProfile = lamp ? vec2((corner == 1 || corner == 2 ? 1.0 : -1.0) * halfWidth, halfWidth) : vec2(0.0);
    sunDirW = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    viewDist = length(vPos.xyz);
    glcolor = gl_Color;
    vec4 clipPos = gl_ProjectionMatrix * vPos;
    clipPos.xy += getTaaClipJitter(frameCounter, viewWidth, viewHeight) * clipPos.w;
    gl_Position = clipPos;
}
