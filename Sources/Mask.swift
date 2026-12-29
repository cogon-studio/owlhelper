import Metal

final class Mask {
    private let shapeStages: [MTLComputePipelineState]
    private let interiorStages: [MTLComputePipelineState]
    private let draw: MTLComputePipelineState
    private var cells: MTLBuffer?
    private(set) var app: pid_t?
    private var layoutHash: Int?
    private var recent: [(app: pid_t, hash: Int, cells: MTLBuffer)] = []

    // Each display owns its cache. A Cell stores shape data, never screen pixels.
    func switchApp(to pid: pid_t, layoutHash incoming: Int?) -> Bool {
        // An animation can arrive before the destination window. Keep a nonmatching
        // entry until the transition settles or we leave this app again.
        let match = recent.firstIndex { $0.app == pid && $0.hash == incoming }
        let saved = match.map { recent.remove(at: $0) }
        if let app, app != pid {
            recent.removeAll { $0.app == app }
            if let layoutHash, let cells {
                recent.append((app, layoutHash, cells))
                while recent.count > 3 || recent.reduce(0, { $0 + $1.cells.length }) > 24 * 1024 * 1024 {
                    recent.removeFirst()
                }
            }
        }
        guard pid != app || saved != nil else { return false }
        app = pid
        cells = saved?.cells
        layoutHash = saved?.hash
        return saved != nil
    }

    init(device: MTLDevice, source: String) throws {
        let library = try device.makeLibrary(source: source, options: nil)
        func pipeline(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return try device.makeComputePipelineState(function: function)
        }
        let connect = try pipeline("connect")
        shapeStages = try [pipeline("classify"), connect, pipeline("measure")]
        interiorStages = try [pipeline("complement"), connect, pipeline("markExterior")]
        draw = try pipeline("drawMask")
    }

    func encode(_ encoder: MTLComputeCommandEncoder, input: MTLTexture, output: MTLTexture,
                scale: Float, invert: Bool = false, reshape: Bool = true, layoutHash: Int? = nil) {
        // One Cell per 4x4 pixels, with four 32-bit fields in Mask.msl.
        let grid = MTLSize(width: (input.width + 3) / 4, height: (input.height + 3) / 4, depth: 1)
        let bytes = grid.width * grid.height * 4 * MemoryLayout<UInt32>.stride
        let allocate = (cells?.length ?? 0) < bytes
        if allocate {
            cells = input.device.makeBuffer(length: bytes, options: .storageModePrivate)
        }
        guard let cells else { return }
        var minimumArea = UInt32(1_200 * scale * scale)
        var inversion: UInt32 = invert ? 1 : 0
        encoder.setBuffer(cells, offset: 0, index: 0)
        encoder.setBytes(&minimumArea, length: MemoryLayout<UInt32>.size, index: 1)
        encoder.setBytes(&inversion, length: MemoryLayout<UInt32>.size, index: 2)
        encoder.setTexture(input, index: 0)
        encoder.setTexture(output, index: 1)
        func dispatch(_ stage: MTLComputePipelineState) {
            encoder.setComputePipelineState(stage)
            encoder.dispatchThreads(grid, threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        }
        if reshape || allocate {
            self.layoutHash = layoutHash
            for stage in shapeStages + (invert ? interiorStages : []) {
                dispatch(stage)
                encoder.memoryBarrier(scope: .buffers)
            }
        }
        dispatch(draw)
    }
}
