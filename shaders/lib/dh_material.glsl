#ifndef BLACKLIGHT_DH_MATERIAL_GLSL
#define BLACKLIGHT_DH_MATERIAL_GLSL
// Two reserved colortex1.w values, resolvable in the pack's RGBA16 normal buffer.
const float lodSurfaceTag = 0.913;
const float lodWaterTag = 0.061;
bool isLodTag(float tag) {
    return abs(tag - lodSurfaceTag) < 0.0001 || abs(tag - lodWaterTag) < 0.0001;
}
#endif
