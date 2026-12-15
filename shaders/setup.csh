#version 430 compatibility

// =============================================================================
// Blacklight: Warfront Shader v4.0 Ultimate Ceiling — One-Shot 3D Cloud Noise Baker
// Runs ONCE on pipeline init (setup.csh) -> 64x64x64 seamlessly tileable RGBA8 3D volume:
//   R: Base Perlin-Worley cauliflower cumulus dome field
//   G: Mid-frequency 3D Worley billow/turret erosion
//   B: High-frequency feathery 3D FBM wisp detail
//   A: Low-frequency storm-anvil shear & thunder-cell field
// =============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;

const ivec3 workGroups = ivec3(8, 8, 8);

layout(rgba8) uniform writeonly image3D cloudNoise3DImg;

vec3 hash33Periodic(vec3 p, float period) {
    vec3 q = mod(p, period);
    q = fract(q * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yxx) * q.zyx);
}

float hash13Periodic(vec3 p, float period) {
    vec3 q = mod(p, period);
    q = fract(q * 0.1031);
    q += dot(q, q.zyx + 31.32);
    return fract((q.x + q.y) * q.z);
}

float valueNoise3DPeriodic(vec3 uvw, float period) {
    vec3 p = uvw * period;
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);

    float n000 = hash13Periodic(i + vec3(0.0, 0.0, 0.0), period);
    float n100 = hash13Periodic(i + vec3(1.0, 0.0, 0.0), period);
    float n010 = hash13Periodic(i + vec3(0.0, 1.0, 0.0), period);
    float n110 = hash13Periodic(i + vec3(1.0, 1.0, 0.0), period);
    float n001 = hash13Periodic(i + vec3(0.0, 0.0, 1.0), period);
    float n101 = hash13Periodic(i + vec3(1.0, 0.0, 1.0), period);
    float n011 = hash13Periodic(i + vec3(0.0, 1.0, 1.0), period);
    float n111 = hash13Periodic(i + vec3(1.0, 1.0, 1.0), period);

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float worley3DPeriodic(vec3 uvw, float period) {
    vec3 p = uvw * period;
    vec3 n = floor(p);
    vec3 f = fract(p);
    float minD2 = 4.0;
    for (int ox = -1; ox <= 1; ox++) {
        for (int oy = -1; oy <= 1; oy++) {
            for (int oz = -1; oz <= 1; oz++) {
                vec3 g = vec3(float(ox), float(oy), float(oz));
                vec3 o = hash33Periodic(n + g, period);
                vec3 r = g + o - f;
                minD2 = min(minD2, dot(r, r));
            }
        }
    }
    return clamp(1.0 - sqrt(minD2), 0.0, 1.0);
}

void main() {
    ivec3 gid = ivec3(gl_GlobalInvocationID.xyz);
    if (any(greaterThanEqual(gid, ivec3(64)))) return;

    // Map [0..63] -> [0.0..1.0] inclusive so texel 0 == texel 63 for 100% seamless GL_CLAMP_TO_EDGE tiling!
    vec3 uvw = vec3(gid) / 63.0;

    // R: Sculpted high-contrast 3D Perlin-Worley cumulus dome shape
    float p6  = valueNoise3DPeriodic(uvw, 6.0);
    float p12 = valueNoise3DPeriodic(uvw, 12.0);
    float w6  = worley3DPeriodic(uvw, 6.0);
    float w12 = worley3DPeriodic(uvw, 12.0);
    float baseShape = clamp(w6 * 0.44 + w12 * 0.28 + p6 * 0.18 + p12 * 0.10, 0.0, 1.0);

    // G: Crisp mid/high-frequency cellular Worley cauliflower lobes
    float w14 = worley3DPeriodic(uvw + vec3(0.17, 0.31, 0.43), 12.0);
    float w24 = worley3DPeriodic(uvw + vec3(0.53, 0.11, 0.29), 24.0);
    float cauliflower = clamp(w14 * 0.54 + w24 * 0.46, 0.0, 1.0);

    // B: Fine crisp 3D FBM billow wisps
    float f16 = valueNoise3DPeriodic(uvw + vec3(0.23, 0.61, 0.19), 16.0);
    float f32 = valueNoise3DPeriodic(uvw + vec3(0.41, 0.07, 0.73), 32.0);
    float wisp = clamp(f16 * 0.52 + f32 * 0.48, 0.0, 1.0);

    // A: Storm-anvil shear & thunder-cell turbulence
    float a6  = valueNoise3DPeriodic(uvw + vec3(0.71, 0.29, 0.13), 6.0);
    float a12 = valueNoise3DPeriodic(uvw + vec3(0.19, 0.83, 0.47), 12.0);
    float anvil = clamp(a6 * 0.55 + a12 * 0.45, 0.0, 1.0);

    imageStore(cloudNoise3DImg, gid, vec4(baseShape, cauliflower, wisp, anvil));
}
