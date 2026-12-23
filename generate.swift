#!/usr/bin/env swift
import Foundation
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - CLI Arguments

var width = 5120
var height = 2880
var quality: Double = 0.89
var outputPath = "wallpapers"
var previewPath: String? = nil
var detailCropPath: String? = nil

let args = CommandLine.arguments
var i = 1
while i < args.count {
    switch args[i] {
    case "--width", "-w":
        if i + 1 < args.count, let v = Int(args[i + 1]), v > 0 { width = v; i += 1 }
    case "--height", "-h":
        if i + 1 < args.count, let v = Int(args[i + 1]), v > 0 { height = v; i += 1 }
    case "--quality", "-q":
        if i + 1 < args.count, let v = Double(args[i + 1]), v > 0, v <= 1 { quality = v; i += 1 }
    case "--output", "-o":
        if i + 1 < args.count { outputPath = args[i + 1]; i += 1 }
    case "--preview":
        if i + 1 < args.count { previewPath = args[i + 1]; i += 1 }
    case "--detail-crop":
        if i + 1 < args.count { detailCropPath = args[i + 1]; i += 1 }
    case "--help":
        print("""
        Usage: swift generate.swift [options]

        Options:
          -w, --width <px>        Output width in pixels (default: 5120)
          -h, --height <px>       Output height in pixels (default: 2880)
          -q, --quality <0..1>    HEIC compression quality (default: 0.94)
          -o, --output <dir>      Output directory (default: wallpapers)
          --preview <path>        Optional 3x4 preview contact sheet PNG path
          --detail-crop <path>    Optional 1:1 1200x800 detail crop PNG path
        """)
        exit(0)
    default:
        break
    }
    i += 1
}

let outputDir = URL(fileURLWithPath: outputPath, isDirectory: true)

struct PaletteSpec {
    let index: Float
    let filename: String
    let displayName: String
}

let palettes: [PaletteSpec] = [
    PaletteSpec(index: 0.0, filename: "Noontide-Venetian-Prussian.heic", displayName: "Venetian × Prussian"),
    PaletteSpec(index: 1.0, filename: "Noontide-Monet-Celadon.heic",     displayName: "Monet Celadon"),
    PaletteSpec(index: 2.0, filename: "Noontide-Rothko-Burgundy.heic",   displayName: "Rothko Burgundy"),
]

struct TimeFrame {
    let label: String
    let timeFraction: Double   // 0.0 .. 1.0 of 24h day
    let dayHour: Float         // 6.0 .. 26.0 for shader
    let nightBlend: Float      // 0.0 .. 1.0
    let caffeineLoad: Float    // 0.0 .. 1.0
    let sleepDebt: Float       // 0.0 .. 1.0
    let phase: Float           // subtle painterly variation
}

// 12-frame 24-hour circadian cycle
let schedule: [TimeFrame] = [
    TimeFrame(label: "00:00", timeFraction: 0.00000, dayHour: 24.00, nightBlend: 1.00, caffeineLoad: 0.25, sleepDebt: 0.18, phase: 0.0),
    TimeFrame(label: "04:30", timeFraction: 0.18750, dayHour:  6.00, nightBlend: 0.88, caffeineLoad: 0.28, sleepDebt: 0.18, phase: 0.2),
    TimeFrame(label: "05:45", timeFraction: 0.23958, dayHour:  6.20, nightBlend: 0.52, caffeineLoad: 0.38, sleepDebt: 0.18, phase: 0.4),
    TimeFrame(label: "06:45", timeFraction: 0.28125, dayHour:  6.75, nightBlend: 0.14, caffeineLoad: 0.48, sleepDebt: 0.16, phase: 0.6),
    TimeFrame(label: "08:00", timeFraction: 0.33333, dayHour:  8.00, nightBlend: 0.00, caffeineLoad: 0.55, sleepDebt: 0.16, phase: 0.8),
    TimeFrame(label: "10:30", timeFraction: 0.43750, dayHour: 10.50, nightBlend: 0.00, caffeineLoad: 0.65, sleepDebt: 0.15, phase: 1.0),
    TimeFrame(label: "13:00", timeFraction: 0.54167, dayHour: 13.00, nightBlend: 0.00, caffeineLoad: 0.68, sleepDebt: 0.15, phase: 1.2), // Light still (index 6)
    TimeFrame(label: "16:00", timeFraction: 0.66667, dayHour: 16.00, nightBlend: 0.00, caffeineLoad: 0.62, sleepDebt: 0.16, phase: 1.4),
    TimeFrame(label: "17:45", timeFraction: 0.73958, dayHour: 17.75, nightBlend: 0.00, caffeineLoad: 0.60, sleepDebt: 0.18, phase: 1.6),
    TimeFrame(label: "18:45", timeFraction: 0.78125, dayHour: 18.75, nightBlend: 0.26, caffeineLoad: 0.55, sleepDebt: 0.18, phase: 1.8),
    TimeFrame(label: "19:45", timeFraction: 0.82292, dayHour: 19.75, nightBlend: 0.68, caffeineLoad: 0.45, sleepDebt: 0.18, phase: 2.0),
    TimeFrame(label: "21:30", timeFraction: 0.89583, dayHour: 21.50, nightBlend: 1.00, caffeineLoad: 0.35, sleepDebt: 0.18, phase: 2.2), // Dark still (index 11)
]

let lightFrameIndex = 6
let darkFrameIndex = 11

// MARK: - Metal Shader Source (Oil-on-Linen Impasto × Printmaking Edition)

let metalSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 size;
    float time;
    float caffeineLoad;
    float sleepDebt;
    float paletteIndex;
    float nightBlend;
    float dayHour;
    float2 solarTimes;
};

static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float fbm4(float2 p) {
    float v = 0.0;
    float amp = 0.5;
    // Slight rotation per octave prevents any grid-axis artifacts
    const float2x2 rot = float2x2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += amp * valueNoise(p);
        p = rot * p * 2.03 + float2(17.1, 31.7);
        amp *= 0.5;
    }
    return v;
}

static inline float fbm5(float2 p) {
    float v = 0.0;
    float amp = 0.5;
    const float2x2 rot = float2x2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 5; i++) {
        v += amp * valueNoise(p);
        p = rot * p * 2.04 + float2(13.7, 29.3);
        amp *= 0.5;
    }
    return v;
}

/// Domain-warped painterly mottling for rich oil-glaze pigment clouds & brush sweeps.
static inline float painterlyMottle(float2 p) {
    float2 q = float2(
        fbm4(p + float2(1.7, 9.2)),
        fbm4(p + float2(8.3, 2.8))
    );
    float2 r = float2(
        fbm4(p + 2.2 * q + float2(4.1, 5.3)),
        fbm4(p + 2.2 * q + float2(2.6, 7.9))
    );
    return fbm4(p + 1.6 * r);
}

/// Subtle organic woven linen height field (fine irregular threads + gesso/paper tooth — zero synthetic mesh).
static inline float linenHeight(float2 p) {
    float slubX = fbm4(float2(p.x * 0.018, p.y * 0.11));
    float slubY = fbm4(float2(p.x * 0.11, p.y * 0.018));
    float jitter = (fbm4(p * 0.045) - 0.5) * 1.6;
    // Fine natural linen pitch (~4.5 physical px on 5K) broken up by slub and gesso
    float warp = sin(p.x * 1.35 + slubX * 3.1 + jitter) * 0.5 + 0.5;
    float weft = sin(p.y * 1.35 + slubY * 3.1 - jitter) * 0.5 + 0.5;
    float weave = mix(warp, weft, 0.5) * 0.60 + (warp * weft) * 0.40;
    float gessoTooth = fbm5(p * 0.12);
    float mineralGrain = valueNoise(p * 0.48);
    return weave * 0.34 + gessoTooth * 0.44 + mineralGrain * 0.22;
}

/// Organic painterly horizon displacement: billowing domain-warped paint clouds + localized dry-brush bristle drags.
static inline float painterlyHorizon(float2 uv, float aspectScale, float seed) {
    float2 wuv = float2(uv.x * aspectScale, uv.y);
    // Broad organic painted cloud undulation (primary Rothko/Turner horizon shape)
    float2 q = float2(
        fbm4(float2(wuv.x * 2.4 + seed, wuv.y * 2.2)),
        fbm4(float2(wuv.x * 2.4 + 5.2, wuv.y * 2.2 + seed))
    );
    float clouds = (fbm4(float2(wuv.x * 3.2, wuv.y * 3.0) + q * 1.45 + seed) - 0.5) * 0.145;
    // Medium soft painterly dabs breaking up the edge
    float dabs = (fbm4(float2(wuv.x * 9.5 - seed * 0.6, wuv.y * 6.5 + 2.7)) - 0.5) * 0.052;
    // Localized vertical dry-brush bristle streaks (clustered naturally, never uniform teeth!)
    float clusterMask = smoothstep(0.32, 0.78, fbm4(float2(wuv.x * 4.8 + seed * 1.7, wuv.y * 2.0 + 4.1)));
    float vBristles = (fbm4(float2(wuv.x * 42.0 + q.x * 6.0, wuv.y * 4.5 + seed)) - 0.5) * 0.036 * clusterMask;
    // Subtle horizontal hog-bristle drag
    float hBristles = (fbm4(float2(wuv.x * 6.0, wuv.y * 28.0 + seed * 0.8)) - 0.5) * 0.024;
    return clouds + dabs + vBristles + hBristles;
}

/// Layered hand-scumbled transition: velvety painted edge + broken-pigment dry-brush glaze over canvas tooth.
static inline float printmakingStep(float edge, float y, float brushDisp, float canvasH, float mottle) {
    float yWarped = y + brushDisp + (mottle - 0.5) * 0.042;
    float core = smoothstep(edge - 0.052, edge + 0.052, yWarped);
    float toothBreak = (canvasH - 0.5) * 0.055 + (mottle - 0.5) * 0.035;
    float scumble = smoothstep(edge - 0.125, edge + 0.125, yWarped + toothBreak);
    return clamp(mix(core, scumble, 0.52), 0.0, 1.0);
}

kernel void renderOilWallpaper(
    texture2d<half, access::write> outTex [[texture(0)]],
    constant Uniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= uint(u.size.x) || gid.y >= uint(u.size.y)) {
        return;
    }

    float2 position = float2(gid) + 0.5;
    float2 uv = position / max(u.size, float2(1.0));
    float aspectScale = clamp((u.size.x / max(u.size.y, 1.0)) * 1.02, 1.0, 2.5);

    // Resolution-normalized canvas coordinate
    float2 canvasPos = position * (5120.0 / max(u.size.x, 1.0));
    float cH = linenHeight(canvasPos);
    float eps = 1.45;
    float cHx = linenHeight(canvasPos + float2(eps, 0.0)) - linenHeight(canvasPos - float2(eps, 0.0));
    float cHy = linenHeight(canvasPos + float2(0.0, eps)) - linenHeight(canvasPos - float2(0.0, eps));
    float linenRelief = (-cHx * 0.72 - cHy * 0.69) * 0.055 + (cH - 0.5) * 0.028;

    // Multi-scale painterly oil-glaze mottling & directional impasto brushstrokes
    float2 paintCoord = float2(uv.x * aspectScale * 3.0, uv.y * 3.0);
    float mottleA = painterlyMottle(paintCoord + float2(u.time * 0.015, 0.0));
    float mottleB = fbm5(float2(uv.x * aspectScale * 8.5 + 4.2, uv.y * 9.5 + 1.9));
    // Broad diagonal/swirling oil brush sweeps inside each field (matches App Icon's rich brushwork)
    float2 swirlUV = float2(uv.x * aspectScale * 5.2 + mottleA * 1.4, uv.y * 5.2 - mottleB * 0.9);
    float brushSweep = fbm5(swirlUV * float2(1.0, 2.4));
    float impastoThickness = clamp(mottleA * 0.55 + brushSweep * 0.45, 0.0, 1.0);

    // Subtle impasto paint-ridge relief (thick strokes catch light and partially bury the linen weave)
    float pEps = 0.0030;
    float iDx = fbm4(swirlUV * 1.8 + float2(pEps * 12.0, 0.0)) - fbm4(swirlUV * 1.8 - float2(pEps * 12.0, 0.0));
    float iDy = fbm4(swirlUV * 1.8 + float2(0.0, pEps * 12.0)) - fbm4(swirlUV * 1.8 - float2(0.0, pEps * 12.0));
    float impastoRelief = (-iDx * 0.68 - iDy * 0.73) * 0.095;

    // Organic painterly horizon displacements
    float brushTop = painterlyHorizon(uv, aspectScale, 1.4 + u.time * 0.03);
    float brushBot = painterlyHorizon(uv, aspectScale, 7.9 - u.time * 0.03);
    float fineBrush = (mottleB - 0.5);

    // Palette accents: 0 = Venetian×Prussian, 1 = Monet Celadon, 2 = Rothko Burgundy
    float3 topLight  = float3(0.925, 0.882, 0.798);     // warm antique parchment linen
    float3 topOchre  = float3(0.848, 0.780, 0.665);     // aged ochre glaze cloud
    float3 midWarm   = float3(0.758, 0.438, 0.222);     // rich Venetian terracotta
    float3 midDeep   = float3(0.540, 0.252, 0.125);     // burnt sienna umber
    float3 botBlue   = float3(0.060, 0.136, 0.226);     // deep Prussian ultramarine
    float3 botMid    = float3(0.148, 0.262, 0.378);     // slate Prussian glaze
    float3 nightObs  = float3(0.042, 0.062, 0.094);     // Prussian obsidian
    float3 nightMid  = float3(0.102, 0.155, 0.242);     // twilight indigo
    float3 nightGlow = float3(0.285, 0.172, 0.112);     // warm amber-umber horizon

    if (u.paletteIndex > 0.5 && u.paletteIndex < 1.5) {
        topLight  = float3(0.922, 0.912, 0.875);
        topOchre  = float3(0.832, 0.842, 0.802);
        midWarm   = float3(0.435, 0.565, 0.545);
        midDeep   = float3(0.285, 0.420, 0.415);
        botBlue   = float3(0.082, 0.168, 0.188);
        botMid    = float3(0.190, 0.320, 0.335);
        nightObs  = float3(0.038, 0.068, 0.076);
        nightMid  = float3(0.094, 0.176, 0.190);
        nightGlow = float3(0.178, 0.272, 0.265);
    } else if (u.paletteIndex >= 1.5) {
        topLight  = float3(0.902, 0.860, 0.872);
        topOchre  = float3(0.815, 0.755, 0.775);
        midWarm   = float3(0.538, 0.158, 0.265);
        midDeep   = float3(0.345, 0.076, 0.168);
        botBlue   = float3(0.105, 0.054, 0.132);
        botMid    = float3(0.215, 0.118, 0.255);
        nightObs  = float3(0.058, 0.032, 0.072);
        nightMid  = float3(0.145, 0.070, 0.176);
        nightGlow = float3(0.335, 0.098, 0.176);
    }

    float debtLift = clamp(u.sleepDebt, 0.0, 1.0) * 0.08;
    float caff = clamp(u.caffeineLoad, 0.0, 1.0);
    float visualCaff = 0.28 + caff * 0.72;
    float sunriseH = clamp(u.solarTimes.x, 4.0, 9.5);
    float sunsetH  = clamp(u.solarTimes.y, 15.0, 22.0);
    float h = clamp(u.dayHour, 6.0, 26.0);
    float dawnW = 1.0 - smoothstep(max(5.8, sunriseH - 0.35), sunriseH + 3.4, h);
    float duskW = smoothstep(sunsetH - 2.2, sunsetH + 0.1, h) * (1.0 - smoothstep(sunsetH + 0.45, sunsetH + 2.4, h));

    float warmTopEdge = 0.37 + dawnW * 0.055 - duskW * 0.040 - visualCaff * 0.030 - debtLift * 0.4;
    float blueTopEdge = 0.65 + dawnW * 0.045 - duskW * 0.065 - debtLift + (1.0 - visualCaff) * 0.025;

    // Upper parchment field with rich oil-glaze clouds & warm-cool brush washes
    float3 dawnTop = u.paletteIndex > 0.5 && u.paletteIndex < 1.5
        ? mix(topLight, float3(0.750, 0.810, 0.808), 0.50)
        : (u.paletteIndex >= 1.5
            ? mix(topLight, float3(0.818, 0.758, 0.802), 0.48)
            : mix(topLight, float3(0.785, 0.812, 0.840), 0.50));
    float3 duskTop = u.paletteIndex > 0.5 && u.paletteIndex < 1.5
        ? mix(topLight, float3(0.755, 0.825, 0.818), 0.36)
        : (u.paletteIndex >= 1.5
            ? mix(topLight, float3(0.808, 0.682, 0.738), 0.42)
            : mix(topLight, float3(0.858, 0.765, 0.682), 0.40));
    float3 solarTop = mix(mix(topLight, dawnTop, dawnW), duskTop, duskW);
    float3 solarOchre = mix(mix(topOchre, dawnTop * 0.90, dawnW), duskTop * 0.88, duskW);
    float3 upper = mix(solarTop, solarOchre, clamp(mottleA * 0.82 + (brushSweep - 0.5) * 0.45, 0.0, 1.0));
    upper += (mottleB - 0.5) * 0.065;

    // Middle pigment field with layered burnt-sienna / celadon / claret impasto brushwork
    float midMottle = clamp(mottleA * 0.65 + brushSweep * 0.45 + fineBrush * 0.38 + visualCaff * 0.18 + duskW * 0.25, 0.0, 1.0);
    float3 activeWarm = mix(midWarm * 1.07, midDeep * 0.90, midMottle);
    float3 dawnMid = mix(upper, midWarm, 0.46);
    float3 noonMid = mix(mix(upper, midWarm, 0.64), activeWarm, smoothstep(0.15, 0.72, visualCaff));
    float3 duskMid = mix(activeWarm, botMid, 0.28);
    float3 midColor = mix(mix(noonMid, dawnMid, dawnW * 0.82), duskMid, duskW * 0.72);
    midColor *= (0.91 + brushSweep * 0.18);

    // Lower Prussian / pine-teal / aubergine field with swirling oil brushstrokes
    float3 baseMid = mix(botMid, mix(botMid, dawnTop, 0.24), dawnW * 0.68);
    float3 baseDeep = mix(botBlue, nightObs, duskW * 0.35);
    float lowerSwirl = clamp(smoothstep(blueTopEdge - 0.05, 0.96, uv.y) * 0.62 + mottleA * 0.42 + brushSweep * 0.32, 0.0, 1.0);
    float3 lower = mix(baseMid * 1.08, baseDeep * 0.86, lowerSwirl);
    lower += (brushSweep - 0.5) * float3(0.055, 0.075, 0.095);

    // Composite bands using painterly scumbled transitions
    float tMid = printmakingStep(warmTopEdge, uv.y, brushTop, cH, mottleA);
    float tBlue = printmakingStep(blueTopEdge, uv.y, brushBot, cH, mottleB);

    float upperEdgeBand = 4.0 * tMid * (1.0 - tMid);
    float lowerEdgeBand = 4.0 * tBlue * (1.0 - tBlue);

    float3 rgb = mix(mix(upper, midColor, tMid), lower, tBlue);

    // Night Nocturne blend
    float nb = clamp(u.nightBlend, 0.0, 1.0);
    if (nb > 0.005) {
        float eBand = exp(-pow((uv.y - 0.60 + brushBot * 0.50) / 0.18, 2.0));
        float3 nField = mix(nightMid * (0.86 + brushSweep * 0.32), nightGlow * (0.88 + mottleB * 0.28), eBand * (0.30 + caff * 0.36));
        float nStep1 = printmakingStep(0.36, uv.y, brushTop * 1.0, cH, mottleA);
        float nStep2 = printmakingStep(0.82, uv.y, brushBot * 0.85, cH, mottleB);
        float3 nToday = mix(nightObs * (0.88 + mottleA * 0.26), nField, nStep1);
        nToday = mix(nToday, nightObs * 0.84, nStep2);
        rgb = mix(rgb, nToday, nb);
    }

    // Apply subtle paint-covered linen relief + organic impasto brush ridges
    float weaveExposure = mix(1.0, 0.45, impastoThickness);
    float reliefScale = mix(1.0, 0.62, nb);
    rgb += (linenRelief * weaveExposure + impastoRelief * 0.68) * reliefScale;

    // Fine stone-lithograph / aquatint mineral ink granulation
    float grain1 = hash21(floor(canvasPos * 0.72)) - 0.5;
    float grain2 = valueNoise(canvasPos * 0.28) - 0.5;
    float aquatint = (grain1 * 0.52 + grain2 * 0.48) * (0.044 + (upperEdgeBand + lowerEdgeBand) * 0.026);
    rgb += aquatint * mix(1.0, 0.58, nb);

    // Subtle museum-print edge warmth/vignette
    float2 centered = uv - 0.5;
    float vig = 1.0 - dot(centered * float2(0.85, 1.05), centered * float2(0.85, 1.05)) * 0.20;
    rgb *= clamp(vig, 0.89, 1.02);

    outTex.write(half4(half3(clamp(rgb, 0.0, 1.0)), 1.0h), gid);
}
"""

struct Uniforms {
    var size: SIMD2<Float>
    var time: Float
    var caffeineLoad: Float
    var sleepDebt: Float
    var paletteIndex: Float
    var nightBlend: Float
    var dayHour: Float
    var solarTimes: SIMD2<Float>
}

// MARK: - Metal Setup

guard let device = MTLCreateSystemDefaultDevice(),
      let commandQueue = device.makeCommandQueue() else {
    fatalError("Failed to initialize Metal device.")
}

let library = try device.makeLibrary(source: metalSource, options: nil)
guard let kernelFn = library.makeFunction(name: "renderOilWallpaper") else {
    fatalError("Failed to load kernel function.")
}
let pipeline = try device.makeComputePipelineState(function: kernelFn)

let texDesc = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .rgba8Unorm,
    width: width,
    height: height,
    mipmapped: false
)
texDesc.usage = [.shaderWrite]
texDesc.storageMode = .shared
guard let texture = device.makeTexture(descriptor: texDesc) else {
    fatalError("Failed to create output texture.")
}

let bytesPerRow = width * 4
let byteCount = bytesPerRow * height
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func renderFrame(palette: PaletteSpec, frame: TimeFrame) -> CGImage {
    var uniforms = Uniforms(
        size: SIMD2<Float>(Float(width), Float(height)),
        time: frame.phase,
        caffeineLoad: frame.caffeineLoad,
        sleepDebt: frame.sleepDebt,
        paletteIndex: palette.index,
        nightBlend: frame.nightBlend,
        dayHour: frame.dayHour,
        solarTimes: SIMD2<Float>(6.5, 18.5)
    )

    guard let cmdBuf = commandQueue.makeCommandBuffer(),
          let encoder = cmdBuf.makeComputeCommandEncoder() else {
        fatalError("Failed to create Metal command encoder.")
    }
    encoder.setComputePipelineState(pipeline)
    encoder.setTexture(texture, index: 0)
    encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)

    let tgWidth = pipeline.threadExecutionWidth
    let tgHeight = max(1, pipeline.maxTotalThreadsPerThreadgroup / tgWidth)
    let threadsPerGroup = MTLSize(width: tgWidth, height: tgHeight, depth: 1)
    let threadsPerGrid = MTLSize(width: width, height: height, depth: 1)
    encoder.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
    encoder.endEncoding()
    cmdBuf.commit()
    cmdBuf.waitUntilCompleted()

    var data = Data(count: byteCount)
    data.withUnsafeMutableBytes { rawBuf in
        texture.getBytes(
            rawBuf.baseAddress!,
            bytesPerRow: bytesPerRow,
            from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0
        )
    }

    guard let provider = CGDataProvider(data: data as CFData),
          let cgImage = CGImage(
              width: width,
              height: height,
              bitsPerComponent: 8,
              bitsPerPixel: 32,
              bytesPerRow: bytesPerRow,
              space: colorSpace,
              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
              provider: provider,
              decode: nil,
              shouldInterpolate: true,
              intent: .defaultIntent
          ) else {
        fatalError("Failed to create CGImage from Metal texture.")
    }
    return cgImage
}

// MARK: - Build Dynamic Wallpaper Metadata (apple_desktop:h24)

func makeDynamicMetadata() throws -> CGImageMetadata {
    let timeItems: [[String: Any]] = schedule.enumerated().map { idx, frame in
        ["i": idx, "t": frame.timeFraction]
    }
    let plistDict: [String: Any] = [
        "ap": ["l": lightFrameIndex, "d": darkFrameIndex],
        "ti": timeItems
    ]
    let binaryPlist = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .binary, options: 0)
    let base64 = binaryPlist.base64EncodedString()

    let metadata = CGImageMetadataCreateMutable()
    let ns = "http://ns.apple.com/namespace/1.0/" as CFString
    let prefix = "apple_desktop" as CFString
    guard CGImageMetadataRegisterNamespaceForPrefix(metadata, ns, prefix, nil) else {
        fatalError("Failed to register apple_desktop namespace.")
    }
    guard let tag = CGImageMetadataTagCreate(ns, prefix, "h24" as CFString, .string, base64 as CFString) else {
        fatalError("Failed to create h24 metadata tag.")
    }
    guard CGImageMetadataSetTagWithPath(metadata, nil, "apple_desktop:h24" as CFString, tag) else {
        fatalError("Failed to set h24 metadata tag.")
    }
    return metadata
}

// MARK: - Render Dynamic Wallpapers

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let metadata = try makeDynamicMetadata()
let heicOptions: CFDictionary = [
    kCGImageDestinationLossyCompressionQuality: quality
] as CFDictionary

let previewIndices = [3, 6, 9, 11]
var previewGrid: [[CGImage]] = []
var heroNoonImage: CGImage? = nil

for (pIdx, palette) in palettes.enumerated() {
    let outURL = outputDir.appendingPathComponent(palette.filename)
    print("Rendering \(palette.displayName) (\(width)x\(height), \(schedule.count) frames)...")
    guard let dest = CGImageDestinationCreateWithURL(
        outURL as CFURL,
        UTType.heic.identifier as CFString,
        schedule.count,
        nil
    ) else {
        fatalError("Failed to create HEIC destination at \(outURL.path)")
    }

    var rowImages: [CGImage] = []
    for (idx, frame) in schedule.enumerated() {
        let img = renderFrame(palette: palette, frame: frame)
        if idx == 0 {
            CGImageDestinationAddImageAndMetadata(dest, img, metadata, heicOptions)
        } else {
            CGImageDestinationAddImage(dest, img, heicOptions)
        }
        if previewPath != nil && previewIndices.contains(idx) {
            rowImages.append(img)
        }
        if pIdx == 0 && idx == lightFrameIndex {
            heroNoonImage = img
        }
    }
    if previewPath != nil {
        previewGrid.append(rowImages)
    }

    guard CGImageDestinationFinalize(dest) else {
        fatalError("Failed to finalize HEIC at \(outURL.path)")
    }
    let attrs = try FileManager.default.attributesOfItem(atPath: outURL.path)
    let sizeMB = Double(attrs[.size] as? Int64 ?? 0) / 1_048_576.0
    print(String(format: "  -> Saved %@ (%.1f MB)", outURL.path, sizeMB))
}

if let previewPath = previewPath {
    let previewURL = URL(fileURLWithPath: previewPath)
    let cellW = 480
    let cellH = Int(round(Double(cellW) * Double(height) / Double(width)))
    let sheetW = cellW * 4
    let sheetH = cellH * 3
    if let ctx = CGContext(
        data: nil,
        width: sheetW,
        height: sheetH,
        bitsPerComponent: 8,
        bytesPerRow: sheetW * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) {
        ctx.interpolationQuality = .high
        for (r, row) in previewGrid.enumerated() {
            for (c, img) in row.enumerated() {
                let rect = CGRect(x: c * cellW, y: (2 - r) * cellH, width: cellW, height: cellH)
                ctx.draw(img, in: rect)
            }
        }
        if let sheetImg = ctx.makeImage(),
           let dest = CGImageDestinationCreateWithURL(previewURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, sheetImg, nil)
            CGImageDestinationFinalize(dest)
            print("Saved preview -> \(previewURL.path)")
        }
    }
}

if let detailCropPath = detailCropPath, let hero = heroNoonImage {
    let cropRect = CGRect(x: width / 2 - 600, y: Int(Double(height) * 0.30), width: 1200, height: 1100)
    if let cropped = hero.cropping(to: cropRect),
       let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: detailCropPath) as CFURL, UTType.png.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(dest, cropped, nil)
        CGImageDestinationFinalize(dest)
        print("Saved 1:1 detail crop -> \(detailCropPath)")
    }
}
