import BloodBridge
import Charts
import CoreGraphics
import Foundation
import SwiftUI

enum DemoTab: String, CaseIterable, Identifiable {
    case benchmarks = "Benchmarks"
    case fractal = "Live Fractal (Zero-Copy)"
    case inspector = "Bridge Inspector"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .benchmarks: return "gauge.with.dots.needle.67percent"
        case .fractal: return "sparkles.rectangle.stack"
        case .inspector: return "cpu"
        }
    }
}

@MainActor
@Observable
final class BenchViewModel {
    var results: [BenchmarkResult] = []
    var isRunning = false
    var activeWorkload: BenchmarkKind?
    var runsPerBenchmark: Int = 5

    func runAll() {
        guard !isRunning else { return }
        isRunning = true
        results = []
        let runs = runsPerBenchmark

        Task.detached(priority: .userInitiated) {
            for kind in BenchmarkKind.allCases {
                await MainActor.run { self.activeWorkload = kind }
                let result = BenchmarkRunner.run(kind: kind, runs: runs)
                await MainActor.run { self.results.append(result) }
            }
            await MainActor.run {
                self.activeWorkload = nil
                self.isRunning = false
            }
        }
    }

    func runSingle(_ kind: BenchmarkKind) {
        guard !isRunning else { return }
        isRunning = true
        activeWorkload = kind
        let runs = runsPerBenchmark

        Task.detached(priority: .userInitiated) {
            let result = BenchmarkRunner.run(kind: kind, runs: runs)
            await MainActor.run {
                if let idx = self.results.firstIndex(where: { $0.kind == kind }) {
                    self.results[idx] = result
                } else {
                    self.results.append(result)
                }
                self.activeWorkload = nil
                self.isRunning = false
            }
        }
    }
}

struct ContentView: View {
    @State private var selectedTab: DemoTab = .benchmarks
    @State private var benchVM = BenchViewModel()

    var body: some View {
        NavigationSplitView {
            List(DemoTab.allCases, selection: $selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Divider()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                        Text("Blood 0.0.26 Linked")
                            .font(.caption.weight(.semibold))
                    }
                    Text("Bridge v\(BloodEngine.bridgeVersion) · XCFramework")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        } detail: {
            switch selectedTab {
            case .benchmarks:
                BenchmarksView(vm: benchVM)
            case .fractal:
                FractalView()
            case .inspector:
                BridgeInspectorView()
            }
        }
    }
}

// MARK: - Benchmarks Tab

struct ChartBarPoint: Identifiable {
    let id: String
    let workload: String
    let engine: String
    let medianMs: Double
}

struct BenchmarksView: View {
    @Bindable var vm: BenchViewModel

    private var chartPoints: [ChartBarPoint] {
        vm.results.flatMap { r in
            [
                ChartBarPoint(id: "\(r.id)-blood", workload: r.kind.rawValue, engine: "Blood (C-ABI)", medianMs: r.bloodMedianMs),
                ChartBarPoint(id: "\(r.id)-swift", workload: r.kind.rawValue, engine: "Swift (-O)", medianMs: r.swiftMedianMs),
            ]
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar

                if !vm.results.isEmpty {
                    chartCard
                }

                resultsTableCard
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if vm.results.isEmpty && !vm.isRunning {
                vm.runAll()
            }
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Blood vs Swift Native Benchmarks")
                    .font(.title2.bold())
                Text("Identical algorithms compiled in Release mode (`blood build --emit staticlib` vs `swift build -c release`).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Runs", selection: $vm.runsPerBenchmark) {
                Text("3 runs").tag(3)
                Text("5 runs").tag(5)
                Text("9 runs").tag(9)
            }
            .pickerStyle(.segmented)
            .frame(width: 210)
            .disabled(vm.isRunning)

            Button {
                vm.runAll()
            } label: {
                if vm.isRunning {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(vm.activeWorkload?.rawValue ?? "Running…")
                    }
                } else {
                    Label("Run All", systemImage: "play.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(vm.isRunning)
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Median Execution Time (ms — lower is faster)")
                .font(.headline)

            Chart(chartPoints) { point in
                BarMark(
                    x: .value("Workload", point.workload),
                    y: .value("Median (ms)", point.medianMs)
                )
                .foregroundStyle(by: .value("Engine", point.engine))
                .position(by: .value("Engine", point.engine))
                .cornerRadius(5)
            }
            .chartForegroundStyleScale([
                "Blood (C-ABI)": Color.red.gradient,
                "Swift (-O)": Color.orange.gradient,
            ])
            .chartYAxisLabel("Milliseconds")
            .frame(height: 240)
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var resultsTableCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Workloads & Parity Verification")
                .font(.headline)

            ForEach(BenchmarkKind.allCases) { kind in
                let result = vm.results.first(where: { $0.kind == kind })
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.rawValue)
                            .font(.body.weight(.semibold))
                        Text(kind.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    if let r = result {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(String(format: "Blood: %.2f ms", r.bloodMedianMs))
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.red)
                            Text(String(format: "Swift: %.2f ms", r.swiftMedianMs))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.orange)
                        }
                        .frame(width: 135, alignment: .trailing)

                        speedBadge(for: r)
                            .frame(width: 120)

                        VStack(alignment: .trailing, spacing: 2) {
                            Label(
                                r.parityMatched ? "Exact Match" : "Mismatch",
                                systemImage: r.parityMatched ? "checkmark.seal.fill" : "xmark.octagon.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(r.parityMatched ? .green : .red)
                            Text(r.bloodChecksum)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(width: 155, alignment: .trailing)
                    } else if vm.activeWorkload == kind {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Not run")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }

                    Button {
                        vm.runSingle(kind)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(vm.isRunning)
                }
                .padding(.vertical, 8)
                if kind != BenchmarkKind.allCases.last {
                    Divider()
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func speedBadge(for r: BenchmarkResult) -> some View {
        let bloodFaster = r.bloodSpeedup >= 1.0
        let ratio = bloodFaster ? r.bloodSpeedup : (1.0 / r.bloodSpeedup)
        let label = bloodFaster
            ? String(format: "%.2f× Blood", ratio)
            : String(format: "%.2f× Swift", ratio)
        Text(label)
            .font(.caption.bold().monospacedDigit())
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                (bloodFaster ? Color.red : Color.orange).opacity(0.18),
                in: Capsule()
            )
            .foregroundStyle(bloodFaster ? .red : .orange)
    }
}

// MARK: - Live Fractal Tab (Zero-Copy Buffer Rendering)

struct FractalPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let centerX: Double
    let centerY: Double
    let scale: Double

    static let all: [FractalPreset] = [
        FractalPreset(id: "full", name: "Full Set", centerX: -0.55, centerY: 0.0, scale: 2.5),
        FractalPreset(id: "seahorse", name: "Seahorse Valley", centerX: -0.743643887037151, centerY: 0.131825904205330, scale: 0.015),
        FractalPreset(id: "elephant", name: "Elephant Valley", centerX: 0.285, centerY: 0.01, scale: 0.18),
        FractalPreset(id: "minibrot", name: "Mini-Brot", centerX: -1.768778833, centerY: -0.001738996, scale: 0.008),
    ]
}

struct FractalView: View {
    @State private var useBlood = true
    @State private var preset = FractalPreset.all[0]
    @State private var centerX: Double = FractalPreset.all[0].centerX
    @State private var centerY: Double = FractalPreset.all[0].centerY
    @State private var scaleVal: Double = FractalPreset.all[0].scale
    @State private var maxIter: Double = 192
    @State private var isAutoZooming = false
    @State private var zoomTask: Task<Void, Never>?
    @State private var image: CGImage?
    @State private var bloodMs: Double = 0
    @State private var swiftMs: Double = 0
    @State private var lastIterations: UInt64 = 0
    @State private var pixelBuffer: [UInt8] = []

    private let width = 760
    private let height = 480

    private var zoomDisplay: String {
        let factor = 2.5 / max(scaleVal, 1e-12)
        return factor >= 100 ? String(format: "%.0f×", factor) : String(format: "%.1f×", factor)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Zero-Copy Blood → SwiftUI Pixel Buffer")
                        .font(.title2.bold())
                    Text("Click anywhere on the fractal to zoom 2×, or hit Auto-Zoom to watch Blood render live frames.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Engine", selection: $useBlood) {
                    Text("Blood (C-ABI)").tag(true)
                    Text("Swift (-O)").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            HStack(spacing: 10) {
                ForEach(FractalPreset.all) { p in
                    Button(p.name) {
                        stopAutoZoom()
                        preset = p
                        centerX = p.centerX
                        centerY = p.centerY
                        scaleVal = p.scale
                        renderBothAndDisplay()
                    }
                    .buttonStyle(.bordered)
                    .tint(preset == p ? .red : .secondary)
                }

                Button {
                    toggleAutoZoom()
                } label: {
                    Label(isAutoZooming ? "Stop Zoom" : "Auto-Zoom", systemImage: isAutoZooming ? "stop.fill" : "play.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(isAutoZooming ? .orange : .red)

                Spacer()
                HStack(spacing: 8) {
                    Text("Max Iter: \(Int(maxIter))")
                        .font(.caption.monospacedDigit())
                        .frame(width: 90, alignment: .trailing)
                    Slider(value: $maxIter, in: 64...512, step: 32)
                        .frame(width: 140)
                        .onChange(of: maxIter) { _, _ in renderBothAndDisplay() }
                }
            }

            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black.opacity(0.85))
                    if let cgImage = image {
                        Image(decorative: cgImage, scale: 1.0)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .padding(6)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                stopAutoZoom()
                                let aspect = Double(width) / Double(height)
                                let normX = (location.x / max(geo.size.width, 1)) - 0.5
                                let normY = (location.y / max(geo.size.height, 1)) - 0.5
                                centerX += normX * scaleVal * aspect
                                centerY += normY * scaleVal
                                scaleVal *= 0.45
                                renderBothAndDisplay()
                            }
                    } else {
                        ProgressView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 16) {
                metricPill(title: "Blood Frame", value: String(format: "%.2f ms", bloodMs), color: .red)
                metricPill(title: "Swift Frame", value: String(format: "%.2f ms", swiftMs), color: .orange)
                metricPill(title: "Zoom", value: zoomDisplay, color: .mint)
                metricPill(title: "Resolution", value: "\(width)×\(height) RGBA8", color: .blue)
                metricPill(title: "Escapes", value: "\(lastIterations)", color: .secondary)
                Spacer()
                Button("Reset") {
                    stopAutoZoom()
                    centerX = preset.centerX
                    centerY = preset.centerY
                    scaleVal = preset.scale
                    renderBothAndDisplay()
                }
                .buttonStyle(.bordered)
                Button("Compare") {
                    renderBothAndDisplay()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(24)
        .onAppear { renderBothAndDisplay() }
        .onDisappear { stopAutoZoom() }
        .onChange(of: useBlood) { _, _ in renderBothAndDisplay() }
    }

    private func toggleAutoZoom() {
        if isAutoZooming {
            stopAutoZoom()
            return
        }
        isAutoZooming = true
        centerX = -0.55
        centerY = 0.0
        scaleVal = 2.6
        let targetX = -0.743643887037151
        let targetY = 0.131825904205330

        zoomTask = Task { @MainActor in
            while !Task.isCancelled && isAutoZooming {
                centerX += (targetX - centerX) * 0.18
                centerY += (targetY - centerY) * 0.18
                scaleVal *= 0.92
                if scaleVal < 0.004 {
                    centerX = -0.55
                    centerY = 0.0
                    scaleVal = 2.6
                }
                renderActiveOnly()
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func stopAutoZoom() {
        isAutoZooming = false
        zoomTask?.cancel()
        zoomTask = nil
    }

    private func metricPill(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.bold().monospacedDigit()).foregroundStyle(color)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private func renderActiveOnly() {
        let clock = ContinuousClock()
        let iters = UInt32(maxIter)
        var buf = pixelBuffer
        var total: UInt64 = 0
        let elapsed = clock.measure {
            if useBlood {
                total = BloodEngine.renderMandelbrot(
                    width: width, height: height, maxIter: iters,
                    centerX: centerX, centerY: centerY, scale: scaleVal,
                    into: &buf
                )
            } else {
                total = SwiftReferenceEngine.renderMandelbrot(
                    width: width, height: height, maxIter: iters,
                    centerX: centerX, centerY: centerY, scale: scaleVal,
                    into: &buf
                )
            }
        }
        let ms = Double(elapsed.components.seconds) * 1000.0 + Double(elapsed.components.attoseconds) / 1e15
        if useBlood { bloodMs = ms } else { swiftMs = ms }
        pixelBuffer = buf
        lastIterations = total
        image = makeCGImage(from: pixelBuffer, width: width, height: height)
    }

    private func renderBothAndDisplay() {
        let clock = ContinuousClock()
        let iters = UInt32(maxIter)

        var bBuf = pixelBuffer
        var sBuf = [UInt8](repeating: 0, count: width * height * 4)
        var bTotal: UInt64 = 0
        var sTotal: UInt64 = 0

        let bElapsed = clock.measure {
            bTotal = BloodEngine.renderMandelbrot(
                width: width, height: height, maxIter: iters,
                centerX: centerX, centerY: centerY, scale: scaleVal,
                into: &bBuf
            )
        }
        let sElapsed = clock.measure {
            sTotal = SwiftReferenceEngine.renderMandelbrot(
                width: width, height: height, maxIter: iters,
                centerX: centerX, centerY: centerY, scale: scaleVal,
                into: &sBuf
            )
        }

        bloodMs = Double(bElapsed.components.seconds) * 1000.0 + Double(bElapsed.components.attoseconds) / 1e15
        swiftMs = Double(sElapsed.components.seconds) * 1000.0 + Double(sElapsed.components.attoseconds) / 1e15
        pixelBuffer = useBlood ? bBuf : sBuf
        lastIterations = useBlood ? bTotal : sTotal
        image = makeCGImage(from: pixelBuffer, width: width, height: height)
    }

    private func makeCGImage(from rgba: [UInt8], width: Int, height: Int) -> CGImage? {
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

// MARK: - Bridge Inspector Tab

struct BridgeInspectorView: View {
    @State private var inputText = "Hello from Swift -> Blood C ABI!"
    @State private var primeLimitText = "100000"

    private var bloodHashHex: String {
        let h = BloodEngine.hashBytes(Array(inputText.utf8))
        return String(format: "0x%016llx", h)
    }

    private var swiftHashHex: String {
        let h = SwiftReferenceEngine.hashBytes(Array(inputText.utf8))
        return String(format: "0x%016llx", h)
    }

    private var primeCount: UInt64 {
        let limit = min(UInt64(primeLimitText) ?? 0, 5_000_000)
        return BloodEngine.countPrimes(limit: limit)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("XCFramework & C-ABI Bridge Inspector")
                    .font(.title2.bold())

                VStack(alignment: .leading, spacing: 8) {
                    Text("Packaged Binary Artifact")
                        .font(.headline)
                    LabeledContent("Swift Package Target", value: "BloodCoreBinary (.binaryTarget)")
                    LabeledContent("XCFramework Slices", value: "macos-arm64 · ios-arm64 · ios-arm64-simulator")
                    LabeledContent("Blood Bridge Version", value: "v\(BloodEngine.bridgeVersion)")
                    LabeledContent("Last Blood Trap", value: BloodEngine.lastTrap()?.localizedDescription ?? "None (0 — Healthy)")
                }
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 10) {
                    Text("Live Zero-Copy Slice Hash (`blood_hash_bytes`)")
                        .font(.headline)
                    TextField("Type anything to hash across the C ABI...", text: $inputText)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Text("Blood FNV-1a:").foregroundStyle(.secondary)
                        Text(bloodHashHex).font(.body.monospaced()).foregroundStyle(.red)
                    }
                    HStack {
                        Text("Swift FNV-1a:").foregroundStyle(.secondary)
                        Text(swiftHashHex).font(.body.monospaced()).foregroundStyle(.orange)
                    }
                }
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 10) {
                    Text("Live Prime Counter (`blood_count_primes`)")
                        .font(.headline)
                    HStack {
                        TextField("Limit (max 5,000,000)", text: $primeLimitText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 200)
                        Text("→ \(primeCount) primes found by Blood")
                            .font(.body.weight(.semibold))
                    }
                }
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(24)
        }
    }
}
