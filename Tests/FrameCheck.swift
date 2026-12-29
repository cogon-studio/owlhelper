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
        print("PASS: skipped 100 duplicates, ignored padding, detected single-pixel edits, reverts and resizing")
    }
}
