import BloodBridge
import Testing

@Test func bridgeVersionAndAdd() {
    #expect(BloodEngine.bridgeVersion == 100)
    #expect(BloodEngine.add(40, 2) == 42)
    #expect(BloodEngine.lastTrap() == nil)
}

@Test func primeSieveParity() {
    let b = BloodEngine.countPrimes(limit: 100_000)
    let s = SwiftReferenceEngine.countPrimes(limit: 100_000)
    #expect(b == 9592)
    #expect(b == s)
}

@Test func matmulParity() {
    let b = BloodEngine.matmulChecksum(n: 32)
    let s = SwiftReferenceEngine.matmulChecksum(n: 32)
    #expect(abs(b - s) < 1e-6)
}

@Test func mandelbrotParity() {
    let b = BloodEngine.mandelbrotCount(width: 120, height: 90, maxIter: 64)
    let s = SwiftReferenceEngine.mandelbrotCount(width: 120, height: 90, maxIter: 64)
    #expect(b == s)
    #expect(b > 0)
}

@Test func mandelbrotRenderZeroCopyParity() {
    var bBuf: [UInt8] = []
    var sBuf: [UInt8] = []
    let bIters = BloodEngine.renderMandelbrot(
        width: 64, height: 48, maxIter: 64,
        centerX: -0.5, centerY: 0.0, scale: 2.4,
        into: &bBuf
    )
    let sIters = SwiftReferenceEngine.renderMandelbrot(
        width: 64, height: 48, maxIter: 64,
        centerX: -0.5, centerY: 0.0, scale: 2.4,
        into: &sBuf
    )
    #expect(bIters == sIters)
    #expect(bBuf == sBuf)
}

@Test func fnv1aHashParity() {
    let sample = Array("blood-swift-xcframework-bridge".utf8)
    let b = BloodEngine.hashBytes(sample)
    let s = SwiftReferenceEngine.hashBytes(sample)
    #expect(b == s)
}
