#ifndef BLACKLIGHT_SETTINGS_GLSL
#define BLACKLIGHT_SETTINGS_GLSL

// =============================================================================
// Blacklight: Warfront Shader v4.3.0 Warfront — Global Constants & Options
// =============================================================================

// Iris / OptiFine pipeline constants
const int shadowMapResolution = 2048; // [1024 2048 3072 4096]
const float shadowDistance = 112.0; // [96.0 112.0 128.0 144.0 192.0 256.0]
const float shadowDistanceRenderMul = 0.75;
const float entityShadowDistanceMul = 0.55;
const float shadowIntervalSize = 2.0;
// Separate hardware filtering: shadowtex0 raw depth (PCSS blocker search), shadowtex1 hardware PCF!
const bool shadowHardwareFiltering0 = false;
const bool shadowHardwareFiltering1 = true;
const float sunPathRotation = -28.0;
const float ambientOcclusionLevel = 0.85;
const float wetnessHalflife = 18.0;
const float drynessHalflife = 8.0;
const float eyeBrightnessHalflife = 6.0;

// Shadow filtering quality: 1 = 4-tap Fast, 2 = 9-tap Soft, 3 = 16-tap Vogel Cinema
#define SHADOW_QUALITY 2 // [1 2 3]

// PCSS contact-hardening soft shadows (sharp at tank/boot contact, soft penumbra from high skyscrapers)
#define PCSS_SHADOWS

// Dynamic moving storm-cloud shadows cast across Futian streets & skyscrapers
#define CLOUD_SHADOWS

// True 3D World-Space Compute Shader Colored Voxel Floodfill GI (around-the-corner & indoor biomass/streetlamp GI):
// 0 = Off (Performance), 1 = Balanced (2-hop 64x48x64), 2 = Cinematic (4-hop 64x48x64)
#define VOXEL_GI 1 // [0 1 2]

// 3D Voxel Sun/Sky Secondary Bounce Injection (quasi-PTGI warm dusk & daylight bounce into shadowed lobbies/alleys)
#define VOXEL_SUN_BOUNCE

// Near-range 3D Voxel Directional Light Occlusion Shadows (pillars/barricades cast soft 3D shadows from nearby lights)
#define VOXEL_LIGHT_SHADOWS

// Temporal colored SSGI & dynamic warfire/red-zone bounce lighting: 0 = Off, 1 = Balanced, 2 = Cinematic
#define SSGI_QUALITY 1 // [0 1 2]

// Screen-space GTAO & micro contact shadows (grounds vehicles, units & urban facades)
#define SSAO_QUALITY 1 // [0 1 2]

// Night tactical visibility floor (keeps zombies, soldiers, trenches & RTS units clear)
#define NIGHT_VISIBILITY 1.0 // [0.5 0.75 1.0 1.25 1.5]

// Subtle view-edge rim light on entities inside deep skyscraper shadows & night combat
#define ENTITY_RIM_LIGHT 1 // [0 1 2]

// High-altitude clouds: 0 = Off, 1 = Fast 2D, 2 = Half-Res Temporal 3D Cumulus, 3 = Ultra 3D Cumulonimbus
#define SKY_CLOUDS 2 // [0 1 2 3]

// Towering storm-front cumulonimbus anvil domes with volumetric sheet-lightning illumination
#define STORM_ANVIL_CLOUDS

// Second high-altitude (720m) soft organic ice-crystal cirrus cloud veil
#define CIRRUS_CLOUDS

// True 3D shadow-map volumetric light shafts & urban warzone smog: 0 = Off, 1 = Balanced, 2 = Cinematic
#define VOLUMETRIC_FOG 1 // [0 1 2]

// Screen-space golden-hour skyscraper-occluded crepuscular sun shafts: 0 = Off, 1 = Balanced, 2 = Cinematic
#define GODRAYS_QUALITY 1 // [0 1 2]

// Sync distance haze, 3D smog & storm cloud bellies with Blacklight Red/Yellow/Green crisis districts
#define CRISIS_FOG_SYNC

// Reflection quality: 0 = Fast Analytical Sky, 1 = Balanced SSR, 2 = Cinematic SSR
#define REFLECTION_QUALITY 1 // [0 1 2]

// Water, Rain, Glass & PBR Material details
#define WATER_WAVES
#define WATER_REFRACTION
#define WATER_FOAM
#define WET_ROADS_RAIN
#define RAIN_RIPPLES
#define GLASS_REFLECTIONS
#define AUTO_PBR_NORMALS
#define LABPBR_SUPPORT

// Velocity-aware anti-ghosting Temporal Anti-Aliasing (silky skylines/clouds, 0 tracer ghosting)
#define TAA_ENABLED

// Color grading preset: 0 = Blacklight Prototype, 1 = Neutral Realistic, 2 = Red-Zone Apocalypse
#define COLOR_GRADE_MODE 0 // [0 1 2]

// Bloom quality: 0 = Off, 1 = Light, 2 = Balanced Karis, 3 = Cinematic Wide Pyramid
#define BLOOM_QUALITY 2 // [0 1 2 3]
#define BLOOM_STRENGTH 1.0 // [0.0 0.4 0.7 1.0 1.3 1.6]

// Cinema horizontal anamorphic lens streak on extreme combat flares & searchlights
//#define ANAMORPHIC_FLARE

// Tactical CAS micro-sharpening (enhances RTS overhead & FLIR pod legibility, counteracts TAA softness)
#define TACTICAL_SHARPEN 0.40 // [0.0 0.2 0.35 0.40 0.55 0.7]

// Screen vignette (default 0.0 OFF to preserve full tactical & RTS peripheral visibility)
#define VIGNETTE_STRENGTH 0.0 // [0.0 0.15 0.3 0.5]

#endif
