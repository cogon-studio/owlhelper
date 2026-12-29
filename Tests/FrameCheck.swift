// swiftc Sources/FrameChanges.swift Tests/FrameCheck.swift -o .build/FrameCheck && .build/FrameCheck
import CoreVideo
import Foundation

@main
enum FrameCheck {
    static func frame(_ width: Int = 17, height: Int = 13, fill: UInt8 = 0,
                      last: UInt8 = 0, padding: UInt8 = 0) -> CVPixelBuffer {
        var pixelBuffer: CVPixelBuffer?
        let options = [kCVPixelBufferBytesPerRowAlignmentKey: 64] as CFDictionary
        precondition(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, options, &pixelBuffer) == 0)
        let image = pixelBuffer!
        CVPixelBufferLockBaseAddress(image, [])
        defer { CVPixelBufferUnlockBaseAddress(image, []) }
        let stride = CVPixelBufferGetBytesPerRow(image)
        let base = CVPixelBufferGetBaseAddress(image)!
        for y in 0..<height {
            memset(base + y * stride, Int32(fill), width * 4)
            memset(base + y * stride + width * 4, Int32(padding), stride - width * 4)
        }
        base.storeBytes(of: last, toByteOffset: (height - 1) * stride + (width - 1) * 4, as: UInt8.self)
        return image
    }

    static func main() {
        var changes = FrameChanges()
        precondition(changes.accept(frame()))
        for _ in 0..<100 { precondition(!changes.accept(frame(padding: 123))) }
        precondition(changes.accept(frame(last: 1)))
        precondition(!changes.accept(frame(last: 1)))
        precondition(changes.accept(frame()))
        precondition(changes.accept(frame(18)))
        precondition(changes.accept(frame(160, height: 160)))
        precondition(changes.accept(frame(160, height: 160, fill: 127)) && changes.motion)
        precondition(!changes.accept(frame(160, height: 160, fill: 127)) && !changes.motion)
        precondition(changes.accept(frame(160, height: 160, fill: 127, last: 1)) && !changes.motion)
        let first = frame(400, height: 200)
        precondition(changes.accept(first))
        let original = changes.layoutHash
        precondition(original != nil)
        precondition(changes.accept(frame(400, height: 200, last: 1, padding: 42)))
        precondition(!changes.cornerChanged && changes.layoutHash == original)
        let switched = frame(400, height: 200)
        CVPixelBufferLockBaseAddress(switched, [])
        CVPixelBufferGetBaseAddress(switched)!.storeBytes(of: UInt32(0xffffffff), toByteOffset: 51 * 4, as: UInt32.self)
        CVPixelBufferUnlockBaseAddress(switched, [])
        precondition(changes.accept(switched) && changes.cornerChanged && changes.layoutHash != original)
        precondition(!changes.accept(switched) && !changes.cornerChanged)
        precondition(changes.accept(first) && changes.cornerChanged && changes.layoutHash == original)
        let moved = frame(400, height: 200)
        CVPixelBufferLockBaseAddress(moved, [])
        let offset = 80 * CVPixelBufferGetBytesPerRow(moved) + 208 * 4
        CVPixelBufferGetBaseAddress(moved)!.storeBytes(of: UInt32.max, toByteOffset: offset, as: UInt32.self)
        CVPixelBufferUnlockBaseAddress(moved, [])
        precondition(changes.accept(moved) && !changes.cornerChanged && changes.layoutHash != original)
        precondition(changes.accept(frame(400, height: 201)) && changes.layoutHash != original)
        print("PASS: corner changes, stable repeats, return and resize")
        print("PASS: skipped 100 duplicates, ignored padding, detected single-pixel edits, reverts and resizing")
    }
}
