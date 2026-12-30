import BloodCoreC
import Foundation

public struct BloodTrapError: Error, LocalizedError, Sendable {
    public let code: Int32
    public let message: String

    public var errorDescription: String? {
        "Blood trap (\(code)): \(message)"
    }
}

/// Idiomatic Swift bridge to the Blood `blood_core` native static library (`BloodCore.xcframework`).
public enum BloodEngine {
    public static var bridgeVersion: UInt32 {
        blood_bridge_version()
    }

    public static func lastTrap() -> BloodTrapError? {
        let code = blood_last_trap_code()
        guard code != 0 else { return nil }
        let msg: String
        if let cStr = blood_last_trap_msg() {
            msg = String(cString: cStr)
        } else {
            msg = "Unknown trap"
        }
        return BloodTrapError(code: code, message: msg)
    }

    /// Calls `blood_thread_enter` / `blood_thread_leave` around work executed on a foreign thread.
    public static func withBloodThread<T>(_ body: () throws -> T) rethrows -> T {
        _ = blood_thread_enter()
        defer { blood_thread_leave() }
        return try body()
    }

    @inline(never)
    public static func add(_ a: Int64, _ b: Int64) -> Int64 {
        blood_add(a, b)
    }

    public static func countPrimes(limit: UInt64) -> UInt64 {
        blood_count_primes(limit)
    }

    public static func matmulChecksum(n: UInt64) -> Double {
        blood_matmul_checksum(n)
    }

    public static func mandelbrotCount(width: UInt32, height: UInt32, maxIter: UInt32) -> UInt64 {
        blood_mandelbrot_count(width, height, maxIter)
    }

    /// Renders an RGBA8 Mandelbrot buffer directly into Swift-owned memory over the C ABI (zero copy).
    @discardableResult
    public static func renderMandelbrot(
        width: Int,
        height: Int,
        maxIter: UInt32,
        centerX: Double,
        centerY: Double,
        scale: Double,
        into rgba: inout [UInt8]
    ) -> UInt64 {
        let needed = width * height * 4
        if rgba.count < needed {
            rgba = [UInt8](repeating: 0, count: needed)
        }
        return rgba.withUnsafeMutableBufferPointer { buf in
            blood_mandelbrot_render(
                UInt32(width),
                UInt32(height),
                maxIter,
                centerX,
                centerY,
                scale,
                buf.baseAddress,
                buf.count
            )
        }
    }

    /// Zero-copy FNV-1a 64-bit hash over a Swift byte buffer.
    public static func hashBytes(_ bytes: [UInt8]) -> UInt64 {
        bytes.withUnsafeBufferPointer { buf in
            blood_hash_bytes(buf.baseAddress, buf.count)
        }
    }

    public static func hashData(_ data: Data) -> UInt64 {
        data.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: UInt8.self).baseAddress
            return blood_hash_bytes(ptr, raw.count)
        }
    }
}
