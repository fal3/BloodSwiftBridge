import AppKit
import BloodBridge
import CoreGraphics
import Foundation
import SwiftUI

private enum VisualPalette {
    static let bg = Color(red: 13.0 / 255.0, green: 21.0 / 255.0, blue: 43.0 / 255.0)       // #0d152b
    static let bgLight = Color(red: 20.0 / 255.0, green: 31.0 / 255.0, blue: 62.0 / 255.0) // #141f3e
    static let card = Color(red: 18.0 / 255.0, green: 28.0 / 255.0, blue: 56.0 / 255.0)
    static let border = Color(red: 53.0 / 255.0, green: 69.0 / 255.0, blue: 108.0 / 255.0)
    static let white = Color(red: 245.0 / 255.0, green: 248.0 / 255.0, blue: 255.0 / 255.0)
    static let muted = Color(red: 176.0 / 255.0, green: 193.0 / 255.0, blue: 222.0 / 255.0)
    static let crimson = Color(red: 255.0 / 255.0, green: 82.0 / 255.0, blue: 108.0 / 255.0) // Blood accent
    static let swiftBlue = Color(red: 134.0 / 255.0, green: 186.0 / 255.0, blue: 255.0 / 255.0) // Swift comparison
    static let mint = Color(red: 105.0 / 255.0, green: 245.0 / 255.0, blue: 209.0 / 255.0)
    static let amber = Color(red: 255.0 / 255.0, green: 176.0 / 255.0, blue: 84.0 / 255.0)
}

@MainActor
enum VisualExporter {
    struct ExportSummary {
        let heroPath: String
        let benchmarksPath: String
        let fractalPath: String
        let bloodFractalMs: Double
        let swiftFractalMs: Double
        let fractalIterations: UInt64
        let fractalExactMatch: Bool
    }

    static func exportAll(
        to directory: URL,
        results: [BenchmarkResult],
        hostChip: String
    ) throws -> ExportSummary {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // 1. Hero banner (1200x360 @2x -> 2400x720)
        let heroURL = directory.appendingPathComponent("hero.png")
        try renderPNG(HeroBannerGraphic(), to: heroURL, scale: 2.0)

        // 2. Benchmarks chart card (1120x680 @2x -> 2240x1360)
        let benchURL = directory.appendingPathComponent("benchmarks.png")
        try renderPNG(
            BenchmarkCardGraphic(results: results, hostChip: hostChip),
            to: benchURL,
            scale: 2.0
        )

        // 3. Zero-copy Blood Mandelbrot visual card (1120x700 @2x -> 2240x1400)
        let w = 1040
        let h = 460
        let maxIter: UInt32 = 256
        let centerX = -0.743643887037151
        let centerY = 0.131825904205330
        let scaleVal = 0.014

        var bloodBuf = [UInt8](repeating: 0, count: w * h * 4)
        var swiftBuf = [UInt8](repeating: 0, count: w * h * 4)
        var bIters: UInt64 = 0
        var sIters: UInt64 = 0

        // Warmup
        _ = BloodEngine.renderMandelbrot(
            width: w, height: h, maxIter: maxIter,
            centerX: centerX, centerY: centerY, scale: scaleVal,
            into: &bloodBuf
        )
        _ = SwiftReferenceEngine.renderMandelbrot(
            width: w, height: h, maxIter: maxIter,
            centerX: centerX, centerY: centerY, scale: scaleVal,
            into: &swiftBuf
        )

        let clock = ContinuousClock()
        let bElapsed = clock.measure {
            bIters = BloodEngine.renderMandelbrot(
                width: w, height: h, maxIter: maxIter,
                centerX: centerX, centerY: centerY, scale: scaleVal,
                into: &bloodBuf
            )
        }
        let sElapsed = clock.measure {
            sIters = SwiftReferenceEngine.renderMandelbrot(
                width: w, height: h, maxIter: maxIter,
                centerX: centerX, centerY: centerY, scale: scaleVal,
                into: &swiftBuf
            )
        }

        let bloodMs = Double(bElapsed.components.seconds) * 1000.0 + Double(bElapsed.components.attoseconds) / 1e15
        let swiftMs = Double(sElapsed.components.seconds) * 1000.0 + Double(sElapsed.components.attoseconds) / 1e15
        let exactMatch = (bIters == sIters) && (bloodBuf == swiftBuf)

        guard let cgFractal = makeCGImage(from: bloodBuf, width: w, height: h) else {
            throw NSError(domain: "VisualExporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to build CGImage from Blood RGBA buffer"])
        }

        let fractalURL = directory.appendingPathComponent("fractal.png")
        try renderPNG(
            FractalCardGraphic(
                cgImage: cgFractal,
                width: w,
                height: h,
                bloodMs: bloodMs,
                swiftMs: swiftMs,
                totalIterations: bIters,
                exactMatch: exactMatch,
                hostChip: hostChip
            ),
            to: fractalURL,
            scale: 2.0
        )

        return ExportSummary(
            heroPath: heroURL.path,
            benchmarksPath: benchURL.path,
            fractalPath: fractalURL.path,
            bloodFractalMs: bloodMs,
            swiftFractalMs: swiftMs,
            fractalIterations: bIters,
            fractalExactMatch: exactMatch
        )
    }

    private static func renderPNG<V: View>(_ view: V, to url: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let cgImage = renderer.cgImage else {
            throw NSError(domain: "VisualExporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "ImageRenderer returned nil CGImage"])
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "VisualExporter", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        try pngData.write(to: url, options: .atomic)
    }

    private static func makeCGImage(from rgba: [UInt8], width: Int, height: Int) -> CGImage? {
        let data = Data(rgba)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

// MARK: - 1. Hero Banner (1200 x 360)

private struct HeroBannerGraphic: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [VisualPalette.bg, VisualPalette.bgLight, VisualPalette.bg],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle dot grid + glow
            Canvas { ctx, size in
                let step: CGFloat = 28
                var y: CGFloat = 14
                while y < size.height {
                    var x: CGFloat = 14
                    while x < size.width {
                        let rect = CGRect(x: x, y: y, width: 1.5, height: 1.5)
                        ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.06)))
                        x += step
                    }
                    y += step
                }

                // Connecting Bezier paths on right half (flush from slice pills to BloodCore box)
                let startX: CGFloat = 884
                let endX: CGFloat = 974
                let paths: [(CGPoint, CGPoint, Color, CGFloat)] = [
                    (CGPoint(x: startX, y: 112), CGPoint(x: endX, y: 180), VisualPalette.crimson, 0.42),
                    (CGPoint(x: startX, y: 180), CGPoint(x: endX, y: 180), VisualPalette.amber, 0.50),
                    (CGPoint(x: startX, y: 248), CGPoint(x: endX, y: 180), VisualPalette.mint, 0.58),
                ]
                for (p0, p1, col, dotT) in paths {
                    let c1 = CGPoint(x: p0.x + 48, y: p0.y)
                    let c2 = CGPoint(x: p1.x - 48, y: p1.y)
                    var p = Path()
                    p.move(to: p0)
                    p.addCurve(to: p1, control1: c1, control2: c2)
                    ctx.stroke(p, with: .color(col.opacity(0.85)), lineWidth: 2.5)

                    // Luminous node along the cubic Bezier
                    let u = 1 - dotT
                    let bx = u*u*u*p0.x + 3*u*u*dotT*c1.x + 3*u*dotT*dotT*c2.x + dotT*dotT*dotT*p1.x
                    let by = u*u*u*p0.y + 3*u*u*dotT*c1.y + 3*u*dotT*dotT*c2.y + dotT*dotT*dotT*p1.y
                    ctx.fill(Path(ellipseIn: CGRect(x: bx - 4, y: by - 4, width: 8, height: 8)), with: .color(VisualPalette.white))
                }
            }

            HStack(spacing: 0) {
                // Left typography block
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Circle().fill(VisualPalette.crimson).frame(width: 11, height: 11)
                        Circle().fill(VisualPalette.amber).frame(width: 11, height: 11)
                        Circle().fill(VisualPalette.mint).frame(width: 11, height: 11)
                        Text("SWIFT  /  XCFRAMEWORK  /  BLOOD 0.0.26")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(VisualPalette.muted)
                            .padding(.leading, 8)
                    }

                    HStack(spacing: 0) {
                        Text("Blood")
                            .font(.system(size: 64, weight: .heavy, design: .rounded))
                            .foregroundStyle(VisualPalette.white)
                        Text("Swift")
                            .font(.system(size: 64, weight: .heavy, design: .rounded))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [VisualPalette.crimson, VisualPalette.amber],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        Text("Bridge")
                            .font(.system(size: 64, weight: .heavy, design: .rounded))
                            .foregroundStyle(VisualPalette.mint)
                    }

                    Text("Native C-ABI Swift Package. Three Apple slices. Zero copies.")
                        .font(.system(size: 21, weight: .medium, design: .default))
                        .foregroundStyle(VisualPalette.muted)
                }
                .padding(.leading, 56)

                Spacer()

                // Right architecture pills
                HStack(spacing: 90) {
                    VStack(spacing: 18) {
                        slicePill(title: "macos-arm64", sub: "libblood_core.a", accent: VisualPalette.crimson)
                        slicePill(title: "ios-arm64", sub: "libblood_core.a", accent: VisualPalette.amber)
                        slicePill(title: "ios-sim-arm64", sub: "libblood_core.a", accent: VisualPalette.mint)
                    }

                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [VisualPalette.mint, VisualPalette.swiftBlue],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        Text("BloodCore")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(VisualPalette.white)
                        Text(".xcframework")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(VisualPalette.mint)
                        Text("Swift Package")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(VisualPalette.muted)
                    }
                    .frame(width: 170, height: 185)
                    .background(
                        RoundedRectangle(cornerRadius: 18)
                            .fill(VisualPalette.card)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18)
                                    .stroke(
                                        LinearGradient(
                                            colors: [VisualPalette.mint.opacity(0.8), VisualPalette.crimson.opacity(0.6)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 2
                                    )
                            )
                    )
                    .shadow(color: VisualPalette.mint.opacity(0.18), radius: 22)
                }
                .padding(.trailing, 56)
            }
        }
        .frame(width: 1200, height: 360)
    }

    private func slicePill(title: String, sub: String, accent: Color) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3)
                .fill(accent)
                .frame(width: 5, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(VisualPalette.white)
                Text(sub)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(VisualPalette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(width: 180, height: 50)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(VisualPalette.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(accent.opacity(0.6), lineWidth: 1.5)
                )
        )
    }
}

// MARK: - 2. Benchmarks Chart Card (1120 x 690)

private struct BenchmarkCardGraphic: View {
    let results: [BenchmarkResult]
    let hostChip: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar
            HStack {
                Text("BLOOD 0.0.26 (STATICLIB)  /  SWIFT 6.4 (-O)")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(VisualPalette.mint)
                Spacer()
                Text(hostChip.uppercased())
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(VisualPalette.muted)
            }
            .padding(.bottom, 10)

            HStack(alignment: .lastTextBaseline) {
                Text("Blood vs Swift native release benchmarks")
                    .font(.system(size: 32, weight: .bold, design: .default))
                    .foregroundStyle(VisualPalette.white)
                Spacer()
                HStack(spacing: 18) {
                    legendDot(color: VisualPalette.crimson, label: "Blood (C-ABI)")
                    legendDot(color: VisualPalette.swiftBlue, label: "Swift (-O)")
                }
            }
            .padding(.bottom, 26)

            // Rows
            VStack(spacing: 22) {
                ForEach(results) { r in
                    benchmarkRow(r)
                }
            }

            Spacer(minLength: 20)

            // Footer
            HStack {
                Text("Median of \(results.first?.runs ?? 7) trials per workload  ·  Bit-for-bit verified parity  ·  Lower bar is faster (normalized per row)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(VisualPalette.muted)
                Spacer()
                Text("github.com/fal3/BloodSwiftBridge")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(VisualPalette.muted.opacity(0.85))
            }
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 36)
        .frame(width: 1120, height: 690)
        .background(VisualPalette.bg)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(width: 14, height: 14)
            Text(label)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(VisualPalette.white)
        }
    }

    private func benchmarkRow(_ r: BenchmarkResult) -> some View {
        let maxVal = max(r.bloodMedianMs, r.swiftMedianMs, 0.001)
        let barMaxW: CGFloat = 430
        let bloodW = max(12, barMaxW * CGFloat(r.bloodMedianMs / maxVal))
        let swiftW = max(12, barMaxW * CGFloat(r.swiftMedianMs / maxVal))

        let bloodFaster = r.bloodSpeedup >= 1.05
        let swiftFaster = r.bloodSpeedup <= 0.95
        let badgeText: String
        let badgeColor: Color
        if bloodFaster {
            badgeText = String(format: "%.2f× Blood", r.bloodSpeedup)
            badgeColor = VisualPalette.crimson
        } else if swiftFaster {
            badgeText = String(format: "%.2f× Swift", 1.0 / r.bloodSpeedup)
            badgeColor = VisualPalette.swiftBlue
        } else {
            badgeText = "Tie (~1.0×)"
            badgeColor = VisualPalette.mint
        }

        return HStack(spacing: 20) {
            // Left label
            VStack(alignment: .leading, spacing: 3) {
                Text(r.kind.shortTitle)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(VisualPalette.white)
                Text(r.kind.shortDetail)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(VisualPalette.muted)
                    .lineLimit(1)
            }
            .frame(width: 280, alignment: .leading)

            // Center paired horizontal bars
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(VisualPalette.crimson)
                        .frame(width: bloodW, height: 22)
                    Text(String(format: "%.2f ms", r.bloodMedianMs))
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(VisualPalette.crimson)
                }
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(VisualPalette.swiftBlue)
                        .frame(width: swiftW, height: 22)
                    Text(String(format: "%.2f ms", r.swiftMedianMs))
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(VisualPalette.swiftBlue)
                }
            }
            .frame(width: 555, alignment: .leading)

            Spacer(minLength: 0)

            // Speedup pill
            Text(badgeText)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(badgeColor)
                .frame(width: 136, height: 34)
                .background(
                    Capsule()
                        .fill(badgeColor.opacity(0.16))
                        .overlay(Capsule().stroke(badgeColor.opacity(0.45), lineWidth: 1.2))
                )
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 18)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(VisualPalette.card.opacity(0.75))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(VisualPalette.border.opacity(0.45), lineWidth: 1)
                )
        )
    }
}

// MARK: - 3. Zero-Copy Mandelbrot Card (1120 x 700)

private struct FractalCardGraphic: View {
    let cgImage: CGImage
    let width: Int
    let height: Int
    let bloodMs: Double
    let swiftMs: Double
    let totalIterations: UInt64
    let exactMatch: Bool
    let hostChip: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("ZERO-COPY C-ABI SLICE  /  blood_mandelbrot_render")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(VisualPalette.mint)
                Spacer()
                Text(hostChip.uppercased())
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(VisualPalette.muted)
            }
            .padding(.bottom, 8)

            Text("Blood writing RGBA8 pixels straight into Swift memory")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(VisualPalette.white)
                .padding(.bottom, 18)

            Image(decorative: cgImage, scale: 1.0)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 1032, height: 450)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(VisualPalette.border.opacity(0.8), lineWidth: 1.5)
                )
                .padding(.bottom, 18)

            HStack(spacing: 16) {
                statBox(title: "BLOOD FRAME", value: String(format: "%.2f ms", bloodMs), color: VisualPalette.crimson)
                statBox(title: "SWIFT (-O) FRAME", value: String(format: "%.2f ms", swiftMs), color: VisualPalette.swiftBlue)
                statBox(title: "SHARED BUFFER", value: "\(width)×\(height) RGBA8", color: VisualPalette.white)
                statBox(title: "PIXEL PARITY", value: exactMatch ? "100% Exact" : "Diff", color: VisualPalette.mint)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("SEAHORSE VALLEY · 256 ITERS")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(VisualPalette.muted)
                    Text("\(totalIterations) total escapes")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(VisualPalette.muted.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 34)
        .frame(width: 1120, height: 700)
        .background(VisualPalette.bg)
    }

    private func statBox(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(VisualPalette.muted)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(VisualPalette.card)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(VisualPalette.border.opacity(0.5), lineWidth: 1))
        )
    }
}
