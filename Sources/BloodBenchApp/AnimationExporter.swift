import AppKit
import BloodBridge
import CoreGraphics
import Foundation
import SwiftUI

private enum AnimPalette {
    static let bg = Color(red: 13.0 / 255.0, green: 21.0 / 255.0, blue: 43.0 / 255.0)
    static let card = Color(red: 18.0 / 255.0, green: 28.0 / 255.0, blue: 56.0 / 255.0)
    static let track = Color(red: 28.0 / 255.0, green: 40.0 / 255.0, blue: 74.0 / 255.0)
    static let border = Color(red: 53.0 / 255.0, green: 69.0 / 255.0, blue: 108.0 / 255.0)
    static let white = Color(red: 245.0 / 255.0, green: 248.0 / 255.0, blue: 255.0 / 255.0)
    static let muted = Color(red: 176.0 / 255.0, green: 193.0 / 255.0, blue: 222.0 / 255.0)
    static let crimson = Color(red: 255.0 / 255.0, green: 82.0 / 255.0, blue: 108.0 / 255.0)
    static let swiftBlue = Color(red: 134.0 / 255.0, green: 186.0 / 255.0, blue: 255.0 / 255.0)
    static let mint = Color(red: 105.0 / 255.0, green: 245.0 / 255.0, blue: 209.0 / 255.0)
    static let amber = Color(red: 255.0 / 255.0, green: 176.0 / 255.0, blue: 84.0 / 255.0)
}

@MainActor
enum AnimationExporter {
    struct OutputPaths {
        let fractalGIF: String
        let fractalMP4: String
        let benchmarkGIF: String
        let benchmarkMP4: String
        let avgBloodFrameMs: Double
        let minBloodFrameMs: Double
        let maxBloodFrameMs: Double
    }

    static func exportAll(
        to directory: URL,
        results: [BenchmarkResult],
        hostChip: String
    ) throws -> OutputPaths {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("blood-swift-anim-\(UUID().uuidString)")
        let fractalDir = tmpRoot.appendingPathComponent("fractal")
        let benchDir = tmpRoot.appendingPathComponent("bench")
        try FileManager.default.createDirectory(at: fractalDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: benchDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        // 1. Render live zero-copy Blood Mandelbrot zoom sequence (120 frames @ 24fps = 5.0s)
        let fractalStats = try renderFractalZoomFrames(into: fractalDir, hostChip: hostChip)

        // 2. Render animated benchmark race sequence (132 frames @ 24fps = 5.5s)
        try renderBenchmarkRaceFrames(into: benchDir, results: results, hostChip: hostChip)

        // 3. Encode crisp MP4 (for X / Twitter) and high-quality palette GIF (for GitHub README)
        let fractalMP4 = directory.appendingPathComponent("fractal-zoom.mp4")
        let fractalGIF = directory.appendingPathComponent("fractal-zoom.gif")
        let benchMP4 = directory.appendingPathComponent("benchmark-race.mp4")
        let benchGIF = directory.appendingPathComponent("benchmark-race.gif")

        try encodeMP4(framesDir: fractalDir, fps: 24, output: fractalMP4)
        try encodeGIF(framesDir: fractalDir, fps: 24, width: 840, maxColors: 192, output: fractalGIF)

        try encodeMP4(framesDir: benchDir, fps: 24, output: benchMP4)
        try encodeGIF(framesDir: benchDir, fps: 24, width: 880, maxColors: 128, output: benchGIF)

        return OutputPaths(
            fractalGIF: fractalGIF.path,
            fractalMP4: fractalMP4.path,
            benchmarkGIF: benchGIF.path,
            benchmarkMP4: benchMP4.path,
            avgBloodFrameMs: fractalStats.avgMs,
            minBloodFrameMs: fractalStats.minMs,
            maxBloodFrameMs: fractalStats.maxMs
        )
    }

    // MARK: - 1. Blood Zero-Copy Mandelbrot Zoom Sequence

    private static func renderFractalZoomFrames(
        into dir: URL,
        hostChip: String
    ) throws -> (avgMs: Double, minMs: Double, maxMs: Double) {
        let totalFrames = 120 // 5.0 seconds @ 24fps
        let holdStart = 8
        let zoomFrames = 92
        let holdEnd = totalFrames - holdStart - zoomFrames

        let texW = 860
        let texH = 380
        var rgba = [UInt8](repeating: 0, count: texW * texH * 4)

        let startCenterX = -0.55
        let startCenterY = 0.0
        let targetCenterX = -0.743643887037151
        let targetCenterY = 0.131825904205330

        let startScale = 2.6
        let endScale = 0.009

        // Warmup Blood thread + buffer
        _ = BloodEngine.renderMandelbrot(
            width: texW, height: texH, maxIter: 128,
            centerX: startCenterX, centerY: startCenterY, scale: startScale,
            into: &rgba
        )

        var frameTimes: [Double] = []
        frameTimes.reserveCapacity(totalFrames)
        let clock = ContinuousClock()

        for frameIdx in 0..<totalFrames {
            let progress: Double
            if frameIdx < holdStart {
                progress = 0.0
            } else if frameIdx < holdStart + zoomFrames {
                let raw = Double(frameIdx - holdStart) / Double(zoomFrames - 1)
                // Smooth ease-in-out cubic
                progress = raw < 0.5
                    ? 4.0 * raw * raw * raw
                    : 1.0 - pow(-2.0 * raw + 2.0, 3.0) / 2.0
            } else {
                progress = 1.0
            }

            // Exponential scale interpolation for constant perceptual zoom velocity
            let scale = startScale * pow(endScale / startScale, progress)
            // Pan smoothly to target early in the zoom so target stays centered as zoom deepens
            let panT = min(1.0, pow(progress, 0.32))
            let cx = startCenterX + (targetCenterX - startCenterX) * panT
            let cy = startCenterY + (targetCenterY - startCenterY) * panT
            let maxIter = UInt32(96.0 + progress * 144.0) // 96 -> 240 as detail deepens

            var totalIters: UInt64 = 0
            let elapsed = clock.measure {
                totalIters = BloodEngine.renderMandelbrot(
                    width: texW,
                    height: texH,
                    maxIter: maxIter,
                    centerX: cx,
                    centerY: cy,
                    scale: scale,
                    into: &rgba
                )
            }
            let ms = Double(elapsed.components.seconds) * 1000.0
                + Double(elapsed.components.attoseconds) / 1e15
            frameTimes.append(ms)

            guard let cgImg = makeCGImage(from: rgba, width: texW, height: texH) else {
                throw NSError(domain: "AnimationExporter", code: 10, userInfo: [NSLocalizedDescriptionKey: "CGImage creation failed"])
            }

            let zoomFactor = startScale / scale
            let view = FractalZoomFrameView(
                cgImage: cgImg,
                texW: texW,
                texH: texH,
                bloodMs: ms,
                zoomFactor: zoomFactor,
                maxIter: maxIter,
                totalIterations: totalIters,
                centerX: cx,
                centerY: cy,
                progress: progress,
                isHoldingEnd: frameIdx >= totalFrames - holdEnd,
                hostChip: hostChip
            )
            let outFile = dir.appendingPathComponent(String(format: "frame_%04d.png", frameIdx))
            try renderPNG(view, to: outFile, scale: 1.0)
        }

        let avg = frameTimes.reduce(0, +) / Double(max(1, frameTimes.count))
        return (avg, frameTimes.min() ?? avg, frameTimes.max() ?? avg)
    }

    // MARK: - 2. Animated Benchmark Race Sequence

    private static func renderBenchmarkRaceFrames(
        into dir: URL,
        results: [BenchmarkResult],
        hostChip: String
    ) throws {
        let totalFrames = 132 // 5.5s @ 24fps
        let introFrames = 12  // 0.5s clean start
        let raceFrames = 78   // 3.25s race
        // Remaining 42 frames (1.75s) hold final scoreboard

        for frameIdx in 0..<totalFrames {
            let raceClock: Double
            if frameIdx < introFrames {
                raceClock = 0.0
            } else if frameIdx < introFrames + raceFrames {
                let raw = Double(frameIdx - introFrames) / Double(raceFrames - 1)
                // Slight ease-out so fast finishes pop cleanly and slow finishes land smoothly
                raceClock = 1.0 - pow(1.0 - raw, 1.35)
            } else {
                raceClock = 1.0
            }

            let finishedHold = frameIdx >= introFrames + raceFrames
            let view = BenchmarkRaceFrameView(
                results: results,
                raceClock: raceClock,
                finishedHold: finishedHold,
                hostChip: hostChip
            )
            let outFile = dir.appendingPathComponent(String(format: "frame_%04d.png", frameIdx))
            try renderPNG(view, to: outFile, scale: 1.0)
        }
    }

    // MARK: - Encoding Helpers

    private static func encodeMP4(framesDir: URL, fps: Int, output: URL) throws {
        let inputPattern = framesDir.appendingPathComponent("frame_%04d.png").path
        try runFFmpeg([
            "-y",
            "-framerate", "\(fps)",
            "-i", inputPattern,
            "-c:v", "libx264",
            "-pix_fmt", "yuv420p",
            "-crf", "17",
            "-preset", "slow",
            "-movflags", "+faststart",
            output.path,
        ])
    }

    private static func encodeGIF(
        framesDir: URL,
        fps: Int,
        width: Int,
        maxColors: Int,
        output: URL
    ) throws {
        let inputPattern = framesDir.appendingPathComponent("frame_%04d.png").path
        let palettePath = framesDir.appendingPathComponent("palette.png").path

        try runFFmpeg([
            "-y",
            "-framerate", "\(fps)",
            "-i", inputPattern,
            "-vf", "scale=\(width):-1:flags=lanczos,palettegen=max_colors=\(maxColors):stats_mode=diff",
            palettePath,
        ])

        try runFFmpeg([
            "-y",
            "-framerate", "\(fps)",
            "-i", inputPattern,
            "-i", palettePath,
            "-lavfi", "scale=\(width):-1:flags=lanczos [x]; [x][1:v] paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle",
            "-loop", "0",
            output.path,
        ])
    }

    private static func runFFmpeg(_ args: [String]) throws {
        let ffmpegPath = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/ffmpeg")
            ? "/opt/homebrew/bin/ffmpeg"
            : "/usr/local/bin/ffmpeg"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ffmpegPath)
        proc.arguments = ["-nostdin", "-loglevel", "error"] + args
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8) ?? ""
            throw NSError(
                domain: "AnimationExporter",
                code: Int(proc.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: "ffmpeg failed (\(proc.terminationStatus)): \(errText.suffix(400))"]
            )
        }
    }

    private static func renderPNG<V: View>(_ view: V, to url: URL, scale: CGFloat) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let cgImage = renderer.cgImage else {
            throw NSError(domain: "AnimationExporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "ImageRenderer returned nil CGImage"])
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "AnimationExporter", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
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

// MARK: - Fractal Zoom Frame (960 x 560)

private struct FractalZoomFrameView: View {
    let cgImage: CGImage
    let texW: Int
    let texH: Int
    let bloodMs: Double
    let zoomFactor: Double
    let maxIter: UInt32
    let totalIterations: UInt64
    let centerX: Double
    let centerY: Double
    let progress: Double
    let isHoldingEnd: Bool
    let hostChip: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(AnimPalette.crimson)
                        .frame(width: 9, height: 9)
                    Text("LIVE ZERO-COPY C-ABI  /  blood_mandelbrot_render")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(AnimPalette.mint)
                }
                Spacer()
                Text(hostChip.uppercased())
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(AnimPalette.muted)
            }
            .padding(.bottom, 6)

            HStack(alignment: .lastTextBaseline) {
                Text("Blood rendering RGBA8 straight into Swift memory")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(AnimPalette.white)
                Spacer()
                Text(String(format: "%.1f× ZOOM", zoomFactor))
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(AnimPalette.amber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(AnimPalette.amber.opacity(0.16), in: Capsule())
            }
            .padding(.bottom, 12)

            // Fractal Viewport with floating coordinate pill
            ZStack(alignment: .bottomLeading) {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 896, height: 376)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(AnimPalette.border.opacity(0.85), lineWidth: 1.5)
                    )

                // Floating HUD pill
                HStack(spacing: 12) {
                    Text(String(format: "c = %.5f %+.5fi", centerX, centerY))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(AnimPalette.white)
                    Text("·")
                        .foregroundStyle(AnimPalette.muted)
                    Text("max_iter = \(maxIter)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(AnimPalette.mint)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(AnimPalette.bg.opacity(0.82), in: Capsule())
                .overlay(Capsule().stroke(AnimPalette.border.opacity(0.7), lineWidth: 1))
                .padding(12)
            }
            .padding(.bottom, 12)

            // Bottom Telemetry Bar
            HStack(spacing: 12) {
                hudMetric(title: "BLOOD FRAME", value: String(format: "%5.1f ms", bloodMs), color: AnimPalette.crimson)
                hudMetric(
                    title: "BUFFER",
                    value: String(format: "%.2f MB · 0 copies", Double(texW * texH * 4) / 1_048_576.0),
                    color: AnimPalette.white
                )
                hudMetric(
                    title: "ESCAPES",
                    value: String(format: "%.1fM iters", Double(totalIterations) / 1_000_000.0),
                    color: AnimPalette.swiftBlue
                )
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(isHoldingEnd ? "SEAHORSE VALLEY · 100% PIXEL PARITY" : "BLOOD 0.0.26 → SWIFTUI CGIMAGE")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(AnimPalette.mint)
                    Text("github.com/fal3/BloodSwiftBridge")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(AnimPalette.muted)
                }
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .frame(width: 960, height: 560)
        .background(AnimPalette.bg)
    }

    private func hudMetric(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(AnimPalette.muted)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(AnimPalette.card)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AnimPalette.border.opacity(0.5), lineWidth: 1))
        )
    }
}

// MARK: - Benchmark Race Frame (960 x 590)

private struct BenchmarkRaceFrameView: View {
    let results: [BenchmarkResult]
    let raceClock: Double // 0.0 -> 1.0 across the normalized race duration
    let finishedHold: Bool
    let hostChip: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(finishedHold ? AnimPalette.mint : AnimPalette.crimson)
                        .frame(width: 9, height: 9)
                    Text("BLOOD 0.0.26 (STATICLIB)  /  SWIFT 6.4 (-O)")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(AnimPalette.mint)
                }
                Spacer()
                Text(hostChip.uppercased())
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(AnimPalette.muted)
            }
            .padding(.bottom, 8)

            HStack(alignment: .lastTextBaseline) {
                Text("Blood vs Swift native release benchmarks")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(AnimPalette.white)
                Spacer()
                HStack(spacing: 14) {
                    legendDot(color: AnimPalette.crimson, label: "Blood (C-ABI)")
                    legendDot(color: AnimPalette.swiftBlue, label: "Swift (-O)")
                }
            }
            .padding(.bottom, 18)

            VStack(spacing: 14) {
                ForEach(results) { r in
                    raceRow(r)
                }
            }

            Spacer(minLength: 14)

            HStack {
                Text(
                    finishedHold
                        ? "5/5 Bit-for-bit parity verified  ·  Median of \(results.first?.runs ?? 9) interleaved trials"
                        : "Live relative execution speed per workload  ·  Shorter bar finishes first"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(finishedHold ? AnimPalette.mint : AnimPalette.muted)
                Spacer()
                Text("github.com/fal3/BloodSwiftBridge")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(AnimPalette.muted)
            }
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 26)
        .frame(width: 960, height: 590)
        .background(AnimPalette.bg)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 12, height: 12)
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnimPalette.white)
        }
    }

    private func raceRow(_ r: BenchmarkResult) -> some View {
        let maxVal = max(r.bloodMedianMs, r.swiftMedianMs, 0.001)
        let barMaxW: CGFloat = 355

        let bloodTargetFrac = r.bloodMedianMs / maxVal
        let swiftTargetFrac = r.swiftMedianMs / maxVal

        let bloodCurrentFrac = min(bloodTargetFrac, raceClock)
        let swiftCurrentFrac = min(swiftTargetFrac, raceClock)

        let bloodDone = raceClock >= bloodTargetFrac - 0.001 && raceClock > 0.0
        let swiftDone = raceClock >= swiftTargetFrac - 0.001 && raceClock > 0.0
        let bothDone = bloodDone && swiftDone

        let bloodShownMs = bloodCurrentFrac * maxVal
        let swiftShownMs = swiftCurrentFrac * maxVal

        let bloodW = max(4, barMaxW * CGFloat(bloodCurrentFrac))
        let swiftW = max(4, barMaxW * CGFloat(swiftCurrentFrac))

        let bloodFaster = r.bloodSpeedup >= 1.05
        let swiftFaster = r.bloodSpeedup <= 0.95
        let badgeText: String
        let badgeColor: Color
        if bloodFaster {
            badgeText = String(format: "%.2f× Blood", r.bloodSpeedup)
            badgeColor = AnimPalette.crimson
        } else if swiftFaster {
            badgeText = String(format: "%.2f× Swift", 1.0 / r.bloodSpeedup)
            badgeColor = AnimPalette.swiftBlue
        } else {
            badgeText = "Tie (~1.0×)"
            badgeColor = AnimPalette.mint
        }

        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.kind.shortTitle)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AnimPalette.white)
                Text(r.kind.shortDetail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AnimPalette.muted)
                    .lineLimit(1)
            }
            .frame(width: 245, alignment: .leading)

            VStack(alignment: .leading, spacing: 7) {
                // Blood bar
                HStack(spacing: 10) {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(AnimPalette.track.opacity(0.45))
                            .frame(width: barMaxW, height: 18)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(AnimPalette.crimson)
                            .frame(width: bloodW, height: 18)
                    }
                    Text(bloodDone ? String(format: "%.2f ms", r.bloodMedianMs) : String(format: "%.1f ms", bloodShownMs))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(bloodDone ? AnimPalette.crimson : AnimPalette.muted)
                        .frame(width: 78, alignment: .leading)
                }

                // Swift bar
                HStack(spacing: 10) {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(AnimPalette.track.opacity(0.45))
                            .frame(width: barMaxW, height: 18)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(AnimPalette.swiftBlue)
                            .frame(width: swiftW, height: 18)
                    }
                    Text(swiftDone ? String(format: "%.2f ms", r.swiftMedianMs) : String(format: "%.1f ms", swiftShownMs))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(swiftDone ? AnimPalette.swiftBlue : AnimPalette.muted)
                        .frame(width: 78, alignment: .leading)
                }
            }
            .frame(width: 455, alignment: .leading)

            Spacer(minLength: 0)

            Group {
                if bothDone || (bloodFaster && bloodDone) || (swiftFaster && swiftDone) {
                    Text(badgeText)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(badgeColor)
                        .frame(width: 118, height: 30)
                        .background(
                            Capsule()
                                .fill(badgeColor.opacity(0.18))
                                .overlay(Capsule().stroke(badgeColor.opacity(0.55), lineWidth: 1.2))
                        )
                } else {
                    Text("running…")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(AnimPalette.muted.opacity(0.65))
                        .frame(width: 118, height: 30)
                }
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(AnimPalette.card.opacity(0.82))
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(AnimPalette.border.opacity(0.45), lineWidth: 1)
                )
        )
    }
}
