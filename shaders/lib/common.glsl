#ifndef BLACKLIGHT_COMMON_GLSL
#define BLACKLIGHT_COMMON_GLSL

const float PI = 3.14159265359;
const float TWO_PI = 6.28318530718;

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec3 srgbToLinear(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 linearToSrgb(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

float saturate(float x) {
    return clamp(x, 0.0, 1.0);
}

vec3 saturate3(vec3 v) {
    return clamp(v, vec3(0.0), vec3(1.0));
}

// Interleaved Gradient Noise (fast, artifact-free screen-space dithering & jitter)
float ignNoise(vec2 pixelCoord) {
    vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
    return fract(magic.z * fract(dot(pixelCoord, magic.xy)));
}

// 100% Isotropic 4x4 Ordered Bayer Blue-Noise Dither (1:1 X:Y symmetry -> zero comb lines, silky cloud fringes!)
const float BAYER_4X4[16] = float[16](
     0.0 / 16.0,  8.0 / 16.0,  2.0 / 16.0, 10.0 / 16.0,
    12.0 / 16.0,  4.0 / 16.0, 14.0 / 16.0,  6.0 / 16.0,
     3.0 / 16.0, 11.0 / 16.0,  1.0 / 16.0,  9.0 / 16.0,
    15.0 / 16.0,  7.0 / 16.0, 13.0 / 16.0,  5.0 / 16.0
);

float bayer4x4(vec2 pixelCoord) {
    ivec2 ip = ivec2(pixelCoord) & 3;
    return BAYER_4X4[(ip.y << 2) | ip.x];
}

// Fast 2D value noise, cellular Worley noise & FBM for clouds, foam, puddles & ripples
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Fast 3D hash & smooth trilinear 3D value noise for true sculpted 3D volumetric cumulus (zero 2D radial stretching!)
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

// Fast 3x3 cellular Worley distance (0 at cell center, ~1 at ridge) for cauliflower cumulus & sea foam!
float worley2(vec2 p) {
    vec2 n = floor(p);
    vec2 f = fract(p);
    float minD2 = 4.0;
    for (int ox = -1; ox <= 1; ox++) {
        for (int oy = -1; oy <= 1; oy++) {
            vec2 g = vec2(float(ox), float(oy));
            vec2 o = hash22(n + g);
            vec2 r = g + o - f;
            minD2 = min(minD2, dot(r, r));
        }
    }
    return sqrt(minD2);
}

// Halton(2, 3) 8-tap sub-pixel TAA clip-space jitter (hoisted to file scope for Intel/Mesa GLSL 330 portability!)
const vec2 HALTON_8[8] = vec2[8](
    vec2(0.000000, -0.166667),
    vec2(-0.250000,  0.166667),
    vec2(0.250000, -0.388889),
    vec2(-0.375000, -0.055556),
    vec2(0.125000,  0.277778),
    vec2(-0.125000, -0.277778),
    vec2(0.375000,  0.055556),
    vec2(-0.437500,  0.388889)
);

vec2 getTaaClipJitter(int frameCount, float viewW, float viewH) {
    #ifdef TAA_ENABLED
    vec2 pxJitter = HALTON_8[frameCount & 7];
    return (pxJitter * 2.0) / vec2(max(viewW, 1.0), max(viewH, 1.0));
    #else
    return vec2(0.0);
    #endif
}

// Fast 2-op perspective view-space Z linearization (8x faster than full screenToView inside SSR/SSGI/foam loops!)
float linearizeDepthZ(float depth, mat4 invProj) {
    float ndcZ = depth * 2.0 - 1.0;
    vec2 zw = invProj[2].zw * ndcZ + invProj[3].zw;
    return zw.x / max(zw.y, 1e-6);
}

// Reversible YCoCg color space for TAA variance clipping (eliminates firefly & color-fringe ghosting!)
vec3 rgbToYCoCg(vec3 c) {
    return vec3(
         0.25 * c.r + 0.50 * c.g + 0.25 * c.b,
         0.50 * c.r              - 0.50 * c.b,
        -0.25 * c.r + 0.50 * c.g - 0.25 * c.b
    );
}

vec3 yCoCgToRgb(vec3 y) {
    float tmp = y.x - y.z;
    return max(vec3(tmp + y.y, y.x + y.z, tmp - y.y), vec3(0.0));
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 3; i++) {
        v += a * valueNoise(p);
        p = rot * p * 2.04 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Octahedral normal encoding/decoding for crisp view-space normals inside colortex1.xy
vec2 octEncode(vec3 n) {
    vec3 v = n / (abs(n.x) + abs(n.y) + abs(n.z) + 1e-6);
    if (v.z < 0.0) {
        vec2 s = vec2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0);
        v.xy = (1.0 - abs(v.yx)) * s;
    }
    return v.xy * 0.5 + 0.5;
}

vec3 octDecode(vec2 e) {
    vec2 f = e * 2.0 - 1.0;
    vec3 n = vec3(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
    float t = clamp(-n.z, 0.0, 1.0);
    n.x += n.x >= 0.0 ? -t : t;
    n.y += n.y >= 0.0 ? -t : t;
    return normalize(n);
}

// Reconstruct view-space position from screen UV + hardware depth
vec3 screenToView(vec2 uv, float depth, mat4 invProj) {
    vec4 ndc = vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec4 viewPos = invProj * ndc;
    return viewPos.xyz / max(viewPos.w, 1e-6);
}

// Normalize Vanilla/Iris lightmap [0.03125..0.96875] -> [0..1]
vec2 normalizeLightmap(vec2 lm) {
    return clamp((lm - vec2(0.03125)) / 0.9375, vec2(0.0), vec2(1.0));
}

// Smooth time-of-day lighting weights derived from view-space sun & up directions
struct TimeFactors {
    float sunElevation;  // [-1..1]
    float dayFactor;     // 1 during full day, 0 at night
    float duskFactor;    // peaks near sunrise/sunset (golden/warfront hour)
    float nightFactor;   // 1 at deep night, 0 during day
};

TimeFactors computeTimeFactors(vec3 sunDirView, vec3 upDirView) {
    TimeFactors tf;
    tf.sunElevation = dot(normalize(sunDirView), normalize(upDirView));
    tf.dayFactor = smoothstep(-0.08, 0.24, tf.sunElevation);
    tf.nightFactor = 1.0 - smoothstep(-0.18, 0.06, tf.sunElevation);
    // Dusk/dawn peaks strongly around elevation [-0.06 .. +0.22]
    float rise = smoothstep(-0.14, 0.04, tf.sunElevation);
    float fall = 1.0 - smoothstep(0.06, 0.34, tf.sunElevation);
    tf.duskFactor = saturate(rise * fall * 1.35);
    return tf;
}

#endif
