import CoreVideo
import Darwin

// A display can report a complete frame when compositing our excluded overlay.
// Keep one BGRA surface per display and compare visible bytes, ignoring row padding.
struct FrameChanges {
    private var previous: CVPixelBuffer?
    private(set) var motion = false
    private var cornerHash: Int?
    private(set) var cornerChanged = false
    private(set) var layoutHash: Int?

    mutating func accept(_ frame: CVPixelBuffer) -> Bool {
        motion = false
        cornerChanged = false
        if let previous, identical(frame, previous) { return false }
        updateHashes(frame)
        previous = frame
        return true
    }

    private mutating func updateHashes(_ frame: CVPixelBuffer) {
        layoutHash = nil
        guard CVPixelBufferLockBaseAddress(frame, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else { return }
        let width = CVPixelBufferGetWidth(frame), height = CVPixelBufferGetHeight(frame)
        let pitch = CVPixelBufferGetBytesPerRow(frame)
        // The app name in the top-left menu bar changes even during a shape cooldown.
        var hash = Hasher()
        hash.combine(width)
        hash.combine(height)
        for y in 0..<min(32, height) {
            hash.combine(bytes: UnsafeRawBufferPointer(start: base + y * pitch, count: min(192, width) * 4))
        }
        let corner = hash.finalize()
        cornerChanged = corner != cornerHash
        cornerHash = corner

        // Reject cached layouts when the same app returns with a different window.
        var layout = Hasher()
        layout.combine(corner)
        for y in stride(from: 16, to: height, by: 64) {
            for x in stride(from: 16, to: width, by: 64) {
                layout.combine(base.load(fromByteOffset: y * pitch + x * 4, as: UInt32.self))
            }
        }
        layoutHash = layout.finalize()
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
