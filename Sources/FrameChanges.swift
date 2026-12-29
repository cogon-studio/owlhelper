import CoreVideo
import Darwin

// A display can report a complete frame when compositing our excluded overlay.
// Keep one BGRA surface per display and compare visible bytes, ignoring row padding.
struct FrameChanges {
    private var previous: CVPixelBuffer?
    private(set) var motion = false

    mutating func accept(_ frame: CVPixelBuffer) -> Bool {
        motion = false
        if let previous, identical(frame, previous) { return false }
        previous = frame
        return true
    }

    private mutating func identical(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Bool {
        let width = CVPixelBufferGetWidth(a)
        let height = CVPixelBufferGetHeight(a)
        guard width == CVPixelBufferGetWidth(b), height == CVPixelBufferGetHeight(b),
              CVPixelBufferLockBaseAddress(a, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(a, .readOnly) }
        guard CVPixelBufferLockBaseAddress(b, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let lhs = CVPixelBufferGetBaseAddress(a), let rhs = CVPixelBufferGetBaseAddress(b) else { return false }
        let aStride = CVPixelBufferGetBytesPerRow(a)
        let bStride = CVPixelBufferGetBytesPerRow(b)
        // A few changed samples are enough to wake live video. Never infer
        // equality from samples: a blinking caret still needs a redraw.
        var hits = 0
        for y in stride(from: 16, to: height, by: 48) {
            for x in stride(from: 16, to: width, by: 48) {
                let l = lhs.load(fromByteOffset: y * aStride + x * 4, as: UInt32.self)
                let r = rhs.load(fromByteOffset: y * bStride + x * 4, as: UInt32.self)
                if l != r {
                    hits += 1
                    if hits >= 6 {
                        motion = true
                        return false
                    }
                }
            }
        }
        if hits > 0 { return false }
        for row in 0..<height {
            if memcmp(lhs + row * aStride, rhs + row * bStride, width * 4) != 0 { return false }
        }
        return true
    }
}
