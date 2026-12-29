// swiftc Sources/Mask.swift Tests/MaskCheck.swift -o .build/MaskCheck && .build/MaskCheck
import Metal

@main
enum MaskCheck {
    static func main() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            print("Metal device required for this GPU test")
            exit(1)
        }
        let source = try String(contentsOfFile: "Sources/Mask.msl", encoding: .utf8)
        let queue = device.makeCommandQueue()!

        for density in [1, 2] {
            let mask = try Mask(device: device, source: source)
            let width = 421 * density, height = 209 * density
            var pixels = [UInt32](repeating: 0xff202020, count: width * height)
            func fill(_ x: Range<Int>, _ y: Range<Int>, _ bgra: UInt32) {
                for row in y.lowerBound * density ..< y.upperBound * density {
                    for col in x.lowerBound * density ..< x.upperBound * density {
                        pixels[row * width + col] = bgra
                    }
                }
            }
            fill(0..<130, 0..<height/density, 0xffffffff)
            fill(130..<240, 0..<height/density, 0xfff8f5ef)
            fill(30..<37, 20..<120, 0xff121212)
            fill(50..<70, 40..<80, 0xff00ffff)
            fill(80..<100, 40..<80, 0xffbdbdbd)
            // A tapering white gap between dark shapes extends out of the page.
            fill(120..<240, 0..<105, 0xff1d2540)
            for y in 0..<90 {
                fill((205-y)..<220, y..<(y+1), 0xffffffff)
            }
            fill(115..<220, 90..<105, 0xffffffff)
            // Dense colored title strokes leave thin strips of white between them.
            for x in stride(from: 10, to: 114, by: 8) {
                fill(x..<x+4, 125..<176, 0xff6725c9)
            }
            fill(300..<332, 40..<72, 0xffffffff)
            fill(397..<421, 0..<24, 0xffffffff)
            fill(249..<252, 90..<110, 0xffffffff)
            // Same bounds, but the second shape is one square point below the cutoff.
            fill(350..<400, 36..<60, 0xffffffff)
            fill(350..<400, 76..<100, 0xffffffff)
            fill(399..<400, 99..<100, 0xff202020)
            for x in stride(from: 300, to: 400, by: 9) {
                fill(x..<x+3, 140..<158, 0xffffffff)
            }

            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                width: width, height: height, mipmapped: false)
            desc.storageMode = .shared
            desc.usage = [.shaderRead, .shaderWrite]
            let input = device.makeTexture(descriptor: desc)!
            let output = device.makeTexture(descriptor: desc)!
            let region = MTLRegionMake2D(0, 0, width, height)
            input.replace(region: region, mipmapLevel: 0, withBytes: pixels, bytesPerRow: width * 4)
            func render(invert: Bool, reshape: Bool = true, layoutHash: Int? = nil) throws {
                let buffer = queue.makeCommandBuffer()!
                let encoder = buffer.makeComputeCommandEncoder()!
                mask.encode(encoder, input: input, output: output, scale: Float(density),
                                invert: invert, reshape: reshape, layoutHash: layoutHash)
                encoder.endEncoding()
                buffer.commit()
                buffer.waitUntilCompleted()
                if let error = buffer.error { throw error }
                output.getBytes(&pixels, bytesPerRow: width * 4, from: region, mipmapLevel: 0)
            }
            try render(invert: false)
            func alpha(_ x: Int, _ y: Int) -> UInt32 { pixels[(y * width + x) * density] >> 24 }
            guard alpha(118, 160) == 255 && alpha(180, 160) > 230 else {
                print("FAIL: mask caps the maximum slider strength at alpha \(alpha(118, 160))")
                exit(1)
            }
            let gaps = (0..<90).filter { alpha(205-$0, $0) != 255 }.count
            let dots = (125..<176).filter { alpha(55, $0) != 255 }.count
            guard gaps == 0, dots == 0 else {
                print("FAIL \(density)x: \(gaps) misses along the gap, \(dots) beside the title")
                exit(1)
            }
            precondition(alpha(34, 65) == 0 && alpha(60, 60) == 0 && alpha(90, 60) == 0)
            for row in 0..<height {
                for col in 240 * density ..< width {
                    let dim = (350..<400).contains(col / density) && (36..<60).contains(row / density)
                    precondition(pixels[row * width + col] >> 24 == (dim ? 255 : 0))
                }
            }
            print("PASS \(density)x: area cutoff, gap, title, white and cream panels, text, icons and colors")

            precondition(!mask.switchApp(to: 1, layoutHash: 10))
            try render(invert: true, layoutHash: 10)
            func color(_ x: Int, _ y: Int) -> UInt32 { pixels[(y * width + x) * density] }
            precondition(color(118, 160) == 0xff000000)  // white page
            precondition(color(34, 65) == 0xffededed)    // dark stroke
            precondition(color(60, 60) == 0xffff0000)    // cyan icon
            precondition(color(51, 160) == 0xff98da36)   // title
            precondition(color(160, 15) == 0)            // dark area open to the edge
            precondition(color(310, 50) == 0 && color(302, 150) == 0)
            // A new frame should update colors immediately using the previous shape.
            fill(0..<421, 0..<209, 0xff112233)
            input.replace(region: region, mipmapLevel: 0, withBytes: pixels, bytesPerRow: width * 4)
            try render(invert: true, reshape: false)
            precondition(color(60, 60) == 0xffeeddcc && color(310, 50) == 0)
            precondition(!mask.switchApp(to: 2, layoutHash: 20))
            try render(invert: true, layoutHash: 20)
            precondition(pixels.allSatisfy { $0 == 0 })
            precondition(!mask.switchApp(to: 1, layoutHash: 11))
            try render(invert: true, layoutHash: 11)
            precondition(mask.switchApp(to: 1, layoutHash: 10))
            try render(invert: true, reshape: false)
            precondition(color(60, 60) == 0xffeeddcc && color(310, 50) == 0)
            precondition(!mask.switchApp(to: 2, layoutHash: 21))
            try render(invert: true)
            precondition(pixels.allSatisfy { $0 == 0 })
            for pid in 3...6 {
                precondition(!mask.switchApp(to: pid_t(pid), layoutHash: pid))
                try render(invert: true, layoutHash: pid)
            }
            precondition(!mask.switchApp(to: 1, layoutHash: 10))
            print("PASS: return uses cached geometry with current pixels, changed layout misses")
            print("PASS \(density)x: live color refresh and shape removal")
            print("PASS \(density)x: inverted panel, enclosed text and icons, exterior unaffected")
        }
    }
}
