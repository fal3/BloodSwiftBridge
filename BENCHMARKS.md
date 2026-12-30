# BloodSwiftBridge Benchmarks

All measurements compare the compiled Blood `v0.0.26` static library (`blood build --emit staticlib`, called from Swift over the C ABI via `BloodCore.xcframework`) against pure Swift implementations of the **same algorithms** compiled with `swift build -c release` (`-O`).

![Blood vs Swift native release benchmarks on Apple M4 Max.](docs/benchmarks.png)

## Summary (9 interleaved trials per workload)

Each workload ran 1 warmup pair followed by 9 timed pairs. Trials alternated execution order (`Blood → Swift`, then `Swift → Blood`) to balance transient OS scheduling or thermal drift. Every trial verified exact output parity.

| Workload | Blood median (ms) | Blood range (ms) | Swift `-O` median (ms) | Swift `-O` range (ms) | Ratio | Verified output |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| Prime Sieve (`2,000,000`) | **1.99** | 1.96–2.37 | 3.74 | 3.59–3.86 | **1.88× Blood** | `148933 primes` |
| Matrix Multiply (`256×256`, `f64`) | **2.32** | 2.25–2.66 | 10.25 | 9.58–11.48 | **4.42× Blood** | `540705.339706` |
| Mandelbrot Grid (`640×480`, 128 iter) | **17.41** | 17.04–18.03 | 17.67 | 17.13–18.21 | **1.02× tie** | `9172318 iters` |
| FNV-1a Slice Hash (`32 MB`) | **34.45** | 34.30–38.97 | 34.66 | 34.44–36.03 | **1.01× tie** | `0x3767931734222325` |
| FFI Call Overhead (`5,000,000` calls) | 28.01 | 26.46–32.89 | **4.02** | 3.84–4.54 | **6.97× Swift** | `17500000` |

Raw trial rows are stored in [`benchmarks/data/results.csv`](benchmarks/data/results.csv).

## What the measurements actually show (and limits)

- **Why Blood won Matrix Multiply (4.42×) and Prime Sieve (1.88×):** Both workloads mutate indexed arrays (`Vec<f64>` / `Vec<u8>` vs Swift `Array<Double>` / `Array<UInt8>`) inside tight nested loops. Blood's zero-RC `buf<T>` representation avoids copy-on-write uniqueness checks on every write and lets LLVM vectorize the inner `i-k-j` FMA loop cleanly. Hand-tuned Swift using `UnsafeMutableBufferPointer` or `Accelerate`/BLAS (`vDSP`/`cblas_dgemm`) would narrow or erase this gap; these numbers compare idiomatic safe array code in both languages.
- **Why Mandelbrot and FNV-1a tied (~1.01×–1.02×):** Mandelbrot is dominated by register-only `f64` arithmetic and FNV-1a by serial data-dependent 64-bit multiplies over a read-only buffer, where both compilers emit nearly identical ARM64 instructions. Notably, passing a 32 MB Swift `[UInt8]` buffer to Blood via `withUnsafeBufferPointer` adds zero copy overhead.
- **Why 5M tiny FFI calls were 6.97× slower in Blood:** Each `@export` call crosses the C ABI into Blood's staticlib entry wrapper (including trap-guard state) at roughly **~5.6 ns/call**, compared to ~0.80 ns for an `@inline(never)` Swift function in the same module. Treat the C ABI as a coarse-grained batch boundary, not a per-scalar hot loop.
- **Zero-copy Mandelbrot animations & frame parity (`docs/fractal-zoom.gif`, `docs/fractal.png`):**
  - The 120-frame `860×380` Seahorse Valley zoom (`1× → 289×`, `max_iter` scaling `96 → 240`) ran straight from `blood_mandelbrot_render` into Swift's `[UInt8]` buffer at **8.13 ms min / 65.61 ms avg / 130.74 ms max**.
  - A `1040×460` Seahorse Valley frame (`256` max iterations, `64,424,639` total escapes) matched **100% byte-for-byte** (`bloodBuf == swiftBuf`) at `150.28 ms` Blood vs `143.46 ms` Swift `-O`.

## Host and toolchain

- **Machine:** Apple M4 Max, 64 GiB RAM
- **OS:** macOS 27.2.1 (Build `26B131`)
- **Swift:** Apple Swift `6.4.4` (`swiftlang-6.4.4.3.6`, `clang-2100.5.3.3`), Xcode `27.3`
- **Blood:** `blood 0.0.26 (#26b18274, store vintage #33f2e756)`
- **Date:** December 30, 2026

## Reproduce

```sh
swift test
swift build -c release
./.build/release/BloodBenchApp --bench --runs 9 --csv benchmarks/data/results.csv --export-visuals docs --export-animations docs
```
