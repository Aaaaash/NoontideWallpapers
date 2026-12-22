#!/usr/bin/env swift
import Foundation
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - CLI Arguments

var width = 5120
var height = 2880
var quality: Double = 0.90
var outputPath = "wallpapers"
var previewPath: String? = nil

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
    case "--help":
        print("""
        Usage: swift generate.swift [options]

        Options:
          -w, --width <px>      Output width in pixels (default: 5120)
          -h, --height <px>     Output height in pixels (default: 2880)
          -q, --quality <0..1>  HEIC compression quality (default: 0.90)
          -o, --output <dir>    Output directory (default: wallpapers)
          --preview <path>      Optional 3x4 preview contact sheet PNG path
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
    TimeFrame(label: "04:30", timeFraction: 0.18750, dayHour:  6.00, nightBlend: 0.88, caffeineLoad: 0.28, sleepDebt: 0.18, phase: 0.4),
    TimeFrame(label: "05:45", timeFraction: 0.23958, dayHour:  6.20, nightBlend: 0.52, caffeineLoad: 0.38, sleepDebt: 0.18, phase: 0.8),
    TimeFrame(label: "06:45", timeFraction: 0.28125, dayHour:  6.75, nightBlend: 0.14, caffeineLoad: 0.48, sleepDebt: 0.16, phase: 1.2),
    TimeFrame(label: "08:00", timeFraction: 0.33333, dayHour:  8.00, nightBlend: 0.00, caffeineLoad: 0.55, sleepDebt: 0.16, phase: 1.6),
    TimeFrame(label: "10:30", timeFraction: 0.43750, dayHour: 10.50, nightBlend: 0.00, caffeineLoad: 0.65, sleepDebt: 0.15, phase: 2.0),
    TimeFrame(label: "13:00", timeFraction: 0.54167, dayHour: 13.00, nightBlend: 0.00, caffeineLoad: 0.68, sleepDebt: 0.15, phase: 2.4), // Light still (index 6)
    TimeFrame(label: "16:00", timeFraction: 0.66667, dayHour: 16.00, nightBlend: 0.00, caffeineLoad: 0.62, sleepDebt: 0.16, phase: 2.8),
    TimeFrame(label: "17:45", timeFraction: 0.73958, dayHour: 17.75, nightBlend: 0.00, caffeineLoad: 0.60, sleepDebt: 0.18, phase: 3.2),
    TimeFrame(label: "18:45", timeFraction: 0.78125, dayHour: 18.75, nightBlend: 0.26, caffeineLoad: 0.55, sleepDebt: 0.18, phase: 3.6),
    TimeFrame(label: "19:45", timeFraction: 0.82292, dayHour: 19.75, nightBlend: 0.68, caffeineLoad: 0.45, sleepDebt: 0.18, phase: 4.0),
    TimeFrame(label: "21:30", timeFraction: 0.89583, dayHour: 21.50, nightBlend: 1.00, caffeineLoad: 0.35, sleepDebt: 0.18, phase: 4.4), // Dark still (index 11)
]

let lightFrameIndex = 6
let darkFrameIndex = 11

// MARK: - Metal Shader Source (Noontide Rothko × Turner oil-on-linen shader)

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

static inline float fbm(float2 p) {
    float v = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 4; i++) {
        v += amp * valueNoise(p);
        p = p * 2.04 + float2(17.1, 31.7);
        amp *= 0.5;
    }
    return v;
}

static inline float linenCanvasTexture(float2 logicalPos) {
    float2 t = logicalPos * 0.62;
    float slubX = fbm(float2(t.x * 0.025, t.y * 0.22));
    float slubY = fbm(float2(t.x * 0.22, t.y * 0.025));
    float warp = sin(t.x * 2.8 + slubX * 2.2) * 0.5 + 0.5;
    float weft = sin(t.y * 2.8 + slubY * 2.2) * 0.5 + 0.5;
    float weave = mix(warp, weft, 0.5) * 0.55 + (warp * weft) * 0.45;
    float pigmentTooth = (fbm(logicalPos * 0.18) - 0.5) * 0.030;
    float fineGrain = (hash21(floor(logicalPos * 0.85)) - 0.5) * 0.022;
    return (weave - 0.5) * 0.024 + pigmentTooth + fineGrain;
}

static inline float dryBrushNoise(float2 uv, float aspectScale, float phase) {
    float2 wideUV = float2(uv.x * aspectScale, uv.y);
    float broad = fbm(float2(wideUV.x * 2.2 + phase * 0.03, wideUV.y * 11.0));
    float bristles = fbm(float2(wideUV.x * 4.5 - phase * 0.02, wideUV.y * 46.0));
    float verticalDrag = fbm(float2(wideUV.x * 16.0, wideUV.y * 3.2 + 9.4));
    return (broad - 0.5) * 0.58 + (bristles - 0.5) * 0.30 + (verticalDrag - 0.5) * 0.12;
}

static inline float scumbledStep(float edge, float x, float softness, float brush) {
    return smoothstep(edge - softness, edge + softness, x + brush);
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
    float aspectScale = clamp((u.size.x / max(u.size.y, 1.0)) * 1.04, 1.0, 2.5);

    float breath = sin(u.time * 0.25) * 0.008;
    float brush = dryBrushNoise(uv, aspectScale, u.time * 0.15);
    float fineBrush = (fbm(float2(uv.x * aspectScale * 7.0, uv.y * 32.0)) - 0.5);
    float linenScale = 2304.0 / max(u.size.x, 1.0);
    float linen = linenCanvasTexture(position * linenScale);

    // Palette accents: 0 = Venetian×Prussian, 1 = Monet Celadon, 2 = Rothko Burgundy
    float3 topLight  = float3(0.937, 0.902, 0.835);
    float3 midWarm   = float3(0.788, 0.465, 0.225);
    float3 midDeep   = float3(0.588, 0.282, 0.138);
    float3 botBlue   = float3(0.075, 0.161, 0.259);
    float3 botMid    = float3(0.155, 0.278, 0.400);
    float3 nightObs  = float3(0.045, 0.065, 0.096);
    float3 nightMid  = float3(0.105, 0.155, 0.238);
    float3 nightGlow = float3(0.265, 0.168, 0.112);

    if (u.paletteIndex > 0.5 && u.paletteIndex < 1.5) {
        topLight  = float3(0.935, 0.925, 0.895);
        midWarm   = float3(0.455, 0.585, 0.565);
        midDeep   = float3(0.310, 0.445, 0.440);
        botBlue   = float3(0.095, 0.185, 0.205);
        botMid    = float3(0.205, 0.340, 0.355);
        nightObs  = float3(0.042, 0.072, 0.080);
        nightMid  = float3(0.096, 0.178, 0.192);
        nightGlow = float3(0.168, 0.258, 0.252);
    } else if (u.paletteIndex >= 1.5) {
        topLight  = float3(0.914, 0.875, 0.888);
        midWarm   = float3(0.555, 0.165, 0.275);
        midDeep   = float3(0.365, 0.082, 0.178);
        botBlue   = float3(0.118, 0.062, 0.145);
        botMid    = float3(0.228, 0.125, 0.268);
        nightObs  = float3(0.064, 0.036, 0.078);
        nightMid  = float3(0.148, 0.072, 0.178);
        nightGlow = float3(0.320, 0.096, 0.172);
    }

    float debtLift = clamp(u.sleepDebt, 0.0, 1.0) * 0.09;
    float caff = clamp(u.caffeineLoad, 0.0, 1.0);
    float visualCaff = 0.28 + caff * 0.72;
    float sunriseH = clamp(u.solarTimes.x, 4.0, 9.5);
    float sunsetH  = clamp(u.solarTimes.y, 15.0, 22.0);
    float h = clamp(u.dayHour, 6.0, 26.0);
    float dawnW = 1.0 - smoothstep(max(5.8, sunriseH - 0.35), sunriseH + 3.4, h);
    float duskW = smoothstep(sunsetH - 2.2, sunsetH + 0.1, h) * (1.0 - smoothstep(sunsetH + 0.45, sunsetH + 2.4, h));

    float warmTopEdge = 0.39 + dawnW * 0.065 - duskW * 0.045 - visualCaff * 0.035 - debtLift * 0.5 + breath;
    float blueTopEdge = 0.63 + dawnW * 0.055 - duskW * 0.075 - debtLift + (1.0 - visualCaff) * 0.03 - breath;

    float topWash = fbm(float2(uv.x * aspectScale * 3.0, uv.y * 5.0));
    float3 dawnTop = u.paletteIndex > 0.5 && u.paletteIndex < 1.5
        ? mix(topLight, float3(0.755, 0.815, 0.815), 0.52)
        : (u.paletteIndex >= 1.5
            ? mix(topLight, float3(0.825, 0.765, 0.810), 0.50)
            : mix(topLight, float3(0.790, 0.818, 0.848), 0.54));
    float3 duskTop = u.paletteIndex > 0.5 && u.paletteIndex < 1.5
        ? mix(topLight, float3(0.760, 0.835, 0.828), 0.36)
        : (u.paletteIndex >= 1.5
            ? mix(topLight, float3(0.815, 0.690, 0.745), 0.42)
            : mix(topLight, float3(0.865, 0.775, 0.695), 0.38));
    float3 solarTop = mix(mix(topLight, dawnTop, dawnW), duskTop, duskW);
    float3 upper = mix(solarTop, solarTop * float3(0.96, 0.94, 0.89), topWash * 0.60);

    float3 activeWarm = mix(midWarm, midDeep, clamp(fineBrush * 0.70 + visualCaff * 0.28 + duskW * 0.32, 0.0, 1.0));
    float3 dawnMid = mix(upper, midWarm, 0.42);
    float3 noonMid = mix(mix(upper, midWarm, 0.58), activeWarm, smoothstep(0.18, 0.75, visualCaff));
    float3 duskMid = mix(activeWarm, botMid, 0.30);
    float3 midColor = mix(mix(noonMid, dawnMid, dawnW * 0.85), duskMid, duskW * 0.75);

    float tMid = scumbledStep(warmTopEdge, uv.y, 0.095, brush * 0.11);
    float tBlue = scumbledStep(blueTopEdge, uv.y, 0.105, brush * 0.12 - fineBrush * 0.04);

    float3 baseMid = mix(botMid, mix(botMid, dawnTop, 0.28), dawnW * 0.7);
    float3 baseDeep = mix(botBlue, nightObs, duskW * 0.35);
    float3 lower = mix(baseMid, baseDeep, smoothstep(blueTopEdge, 0.95, uv.y) + fineBrush * 0.18);

    float3 rgb = mix(mix(upper, midColor, tMid), lower, tBlue);

    float nb = clamp(u.nightBlend, 0.0, 1.0);
    if (nb > 0.005) {
        float eBand = exp(-pow((uv.y - 0.62 + brush * 0.06) / 0.16, 2.0));
        float3 nField = mix(nightMid, nightGlow, eBand * (0.26 + caff * 0.36)) + fineBrush * 0.024;
        float3 nToday = mix(nightObs, nField, scumbledStep(0.38, uv.y, 0.14, brush * 0.14));
        nToday = mix(nToday, nightObs * 0.88, scumbledStep(0.82, uv.y, 0.12, brush * 0.10));
        rgb = mix(rgb, nToday, nb);
    }

    float linenStrength = mix(1.0, 0.55, nb);
    rgb = clamp(rgb + linen * linenStrength, 0.0, 1.0);

    outTex.write(half4(half3(rgb), 1.0h), gid);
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

for palette in palettes {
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
