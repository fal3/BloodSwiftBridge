![BloodSwiftBridge — Native C-ABI Swift Package with macOS, iOS, and iOS Simulator XCFramework slices built from Blood 0.0.26.](docs/hero.png)

**BloodSwiftBridge** packages a [Blood](https://github.com/anomalyco/blood) (`v0.0.26`) library into a multi-platform `.xcframework` (`macos-arm64`, `ios-arm64`, `ios-arm64-simulator`) and exposes it as a Swift Package with a native macOS SwiftUI benchmark and zero-copy renderer app.

[Run the demo](#try-it-on-your-mac) · [See the measurements](BENCHMARKS.md) · [Rebuild the XCFramework](#rebuild-from-blood-source) · [MIT license](LICENSE)

## Blood vs Swift (`-O`) on Apple Silicon

[![Median timings across 9 interleaved trials on Apple M4 Max: Matrix Multiply 2.33 ms Blood vs 9.51 ms Swift (4.08x Blood), Prime Sieve 2.08 ms vs 3.66 ms (1.76x Blood), Mandelbrot and 32 MB FNV-1a slice hash tied at 1.00x, 5M tiny FFI calls 26.16 ms vs 3.85 ms (6.79x Swift).](docs/benchmarks.png)](BENCHMARKS.md)

Both engines run identical algorithms compiled in Release mode (`blood build --emit staticlib` vs `swift build -c release`) with bit-for-bit verified output parity on every workload.

- **Batch array/FP workloads win in Blood:** Dense `256×256` matrix multiplication ran **4.08× faster** (`2.33 ms` vs `9.51 ms`) and a 2M Sieve of Eratosthenes ran **1.76× faster** (`2.08 ms` vs `3.66 ms`).
- **Compute-bound scalar/slice loops tie:** Mandelbrot escape counting (`17.15 ms` vs `17.21 ms`) and zero-copy 32 MB FNV-1a slice hashing (`34.40 ms` vs `34.53 ms`) matched within ~0.4%.
- **Per-call FFI crossings cost ~5.2 ns each:** Calling `blood_add` 5,000,000 times took `26.16 ms` vs `3.85 ms` for `@inline(never)` Swift. Cross the boundary with slices or coarse-grained work units rather than inside an inner loop.

[Inspect all 45 raw trial rows](benchmarks/data/results.csv) · [Read the full methodology and limits](BENCHMARKS.md)

## Zero-copy Blood → SwiftUI pixel buffer

![Seahorse Valley Mandelbrot frame rendered by blood_mandelbrot_render directly into a Swift-owned RGBA8 array over the C ABI with 100% bit-for-bit pixel parity.](docs/fractal.png)

Swift allocates `[UInt8]` and passes `(ptr, len)` to `@export("blood_mandelbrot_render")` via `withUnsafeMutableBufferPointer`. Blood writes RGBA8 pixels directly into Swift's buffer without copying across the boundary, and SwiftUI displays the resulting `CGImage`.

## Try it on your Mac

The prebuilt `Frameworks/BloodCore.xcframework` is checked into the repository, so you do **not** need Blood installed to build, test, or run the Swift Package and SwiftUI app.

```sh
git clone https://github.com/fal3/BloodSwiftBridge.git
cd BloodSwiftBridge

# Verify bit-for-bit parity between Blood and Swift (6 tests)
swift test

# Build Release and run the interactive SwiftUI benchmark + fractal app
swift run -c release BloodBenchApp
```

Or run the CLI benchmarks and regenerate the CSV and PNG charts on your own machine:

```sh
swift build -c release
./.build/release/BloodBenchApp --bench --runs 9 --csv benchmarks/data/results.csv --export-visuals docs
```

## Use `BloodBridge` in a Swift Package

Add the package dependency in your `Package.swift` (macOS 15+ / iOS 17+):

```swift
dependencies: [
    .package(url: "https://github.com/fal3/BloodSwiftBridge.git", branch: "main"),
]
```

Then import `BloodBridge`:

```swift
import BloodBridge

let primes = BloodEngine.countPrimes(limit: 2_000_000)      // 148933
let hash = BloodEngine.hashBytes(Array("hello".utf8))     // zero-copy C-ABI slice
var rgba = [UInt8](repeating: 0, count: 640 * 480 * 4)
BloodEngine.renderMandelbrot(
    width: 640, height: 480, maxIter: 128,
    centerX: -0.55, centerY: 0.0, scale: 2.5,
    into: &rgba
)
```

## How the bridge works

1. [`blood_core/lib.blood`](blood_core/lib.blood) exports C-ABI functions with `@export("blood_*")` and declares `ffi: Ffi { symbols: ["blood_*"] }` in [`blood_core/package.blood`](blood_core/package.blood).
2. `blood build blood_core --emit staticlib --emit-header ...` compiles each Apple target (`macos-arm64`, `ios-arm64`, `ios-sim-arm64`) into `libblood_core.a` plus an auto-generated `blood_core.h`.
3. [`scripts/build-xcframework.sh`](scripts/build-xcframework.sh) pairs the static libraries with a `module.modulemap` and runs `xcodebuild -create-xcframework` to emit `Frameworks/BloodCore.xcframework`.
4. [`Package.swift`](Package.swift) exposes `Frameworks/BloodCore.xcframework` as a `.binaryTarget` (`BloodCoreBinary`) and wraps it in a `Sendable` Swift API ([`BloodEngine.swift`](Sources/BloodBridge/BloodEngine.swift)) with `blood_thread_enter`/`blood_thread_leave` lifecycle helpers and `blood_last_trap_code()` inspection.

## Rebuild from Blood source

Requires [Blood](https://blood-lang.org) `v0.0.26` (`curl -fsSL https://blood-lang.org/install.sh | sh`) and Xcode on Apple Silicon:

```sh
# Run Blood unit tests, typecheck, and linter
(cd blood_core && blood test && blood check && blood lint)

# Rebuild macOS + iOS + iOS Simulator XCFramework
./scripts/build-xcframework.sh --with-ios

# Re-run Swift parity tests
swift test
```

> **Note:** Blood is early pre-alpha (`0.0.x`) with no backward-compatibility guarantee before 1.0. This repository is a working bridge template and benchmark harness, not a production cryptography or networking library.
