import AppKit
import BloodBridge
import Foundation
import SwiftUI

@main
struct BloodBenchLauncher {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--bench") || args.contains("--export-visuals") || args.contains("--export-animations") {
            runCLI(args: args)
            return
        }
        BloodBenchApp.main()
    }

    private static func argValue(after flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func hostChipName() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Apple Silicon" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func runCLI(args: [String]) {
        let runs = argValue(after: "--runs", in: args).flatMap(Int.init) ?? 7
        let chip = hostChipName()

        print("BloodSwiftBridge Release Benchmarks (Blood 0.0.26 staticlib vs Swift -O)")
        print("Host: \(chip) | Runs per workload: \(runs) (+1 warmup) | Bridge v\(BloodEngine.bridgeVersion)")
        print(String(repeating: "-", count: 96))
        let header = String(
            format: "%-28s %10s %10s %12s %8s  %s",
            ("Workload" as NSString).utf8String!,
            ("Blood ms" as NSString).utf8String!,
            ("Swift ms" as NSString).utf8String!,
            ("Speedup" as NSString).utf8String!,
            ("Parity" as NSString).utf8String!,
            ("Checksum" as NSString).utf8String!
        )
        print(header)
        print(String(repeating: "-", count: 96))

        var results: [BenchmarkResult] = []
        for kind in BenchmarkKind.allCases {
            let res = BenchmarkRunner.run(kind: kind, runs: runs)
            results.append(res)
            let speedStr = res.bloodSpeedup >= 1.0
                ? String(format: "%.2fx Blood", res.bloodSpeedup)
                : String(format: "%.2fx Swift", 1.0 / res.bloodSpeedup)
            let parityStr = res.parityMatched ? "MATCH" : "MISMATCH"
            let line = String(
                format: "%-28s %10.2f %10.2f %12s %8s  %s",
                (res.kind.rawValue as NSString).utf8String!,
                res.bloodMedianMs,
                res.swiftMedianMs,
                (speedStr as NSString).utf8String!,
                (parityStr as NSString).utf8String!,
                (res.bloodChecksum as NSString).utf8String!
            )
            print(line)
        }

        if let csvPath = argValue(after: "--csv", in: args) {
            let url = URL(fileURLWithPath: csvPath)
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try BenchmarkRunner.formatCSV(results: results).write(to: url, atomically: true, encoding: .utf8)
                print("Wrote CSV: \(url.path)")
            } catch {
                fputs("Failed to write CSV: \(error)\n", stderr)
                exit(1)
            }
        }

        if let outDir = argValue(after: "--export-visuals", in: args) {
            let outURL = URL(fileURLWithPath: outDir)
            do {
                let summary = try MainActor.assumeIsolated {
                    _ = NSApplication.shared
                    return try VisualExporter.exportAll(to: outURL, results: results, hostChip: chip)
                }
                print("Exported visuals:")
                print("  Hero:       \(summary.heroPath)")
                print("  Benchmarks: \(summary.benchmarksPath)")
                print("  Fractal:    \(summary.fractalPath)")
                print(String(
                    format: "  Fractal timing: Blood %.2f ms vs Swift %.2f ms (exact match: %@)",
                    summary.bloodFractalMs,
                    summary.swiftFractalMs,
                    summary.fractalExactMatch ? "true" : "false"
                ))
            } catch {
                fputs("Failed to export visuals: \(error)\n", stderr)
                exit(1)
            }
        }

        if let animDir = argValue(after: "--export-animations", in: args) {
            let outURL = URL(fileURLWithPath: animDir)
            do {
                let anim = try MainActor.assumeIsolated {
                    _ = NSApplication.shared
                    return try AnimationExporter.exportAll(to: outURL, results: results, hostChip: chip)
                }
                print("Exported animations:")
                print("  Fractal GIF:    \(anim.fractalGIF)")
                print("  Fractal MP4:    \(anim.fractalMP4)")
                print("  Benchmark GIF:  \(anim.benchmarkGIF)")
                print("  Benchmark MP4:  \(anim.benchmarkMP4)")
                print(String(
                    format: "  Live Blood zoom frame times: avg %.2f ms (min %.2f ms, max %.2f ms)",
                    anim.avgBloodFrameMs,
                    anim.minBloodFrameMs,
                    anim.maxBloodFrameMs
                ))
            } catch {
                fputs("Failed to export animations: \(error)\n", stderr)
                exit(1)
            }
        }
    }
}

struct BloodBenchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Blood ↔ Swift Bridge & Benchmarks") {
            ContentView()
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1080, height: 720)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
