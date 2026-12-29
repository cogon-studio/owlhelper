import AppKit
import CoreVideo
import Metal
import QuartzCore

@MainActor
final class Overlay {
    let window: NSWindow
    private let layer = CAMetalLayer()
    private let queue: MTLCommandQueue
    private let mask: Mask
    private let cache: CVMetalTextureCache
    private let invert: Bool
    private var changes = FrameChanges()
    private var lastMotion = -Double.infinity
    private(set) var liveContent = false
    private var pendingReshape: DispatchWorkItem?
    private var latest: CVPixelBuffer?
    var shapeRate = 1 {
        didSet {
            guard oldValue != shapeRate else { return }
            pendingReshape?.cancel()
            finishInterval()
        }
    }
    var onFirstFrame: (() -> Void)?

    init(screen: NSScreen, invert: Bool) throws {
        self.invert = invert
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { throw Failure.noGPU }
        self.queue = queue
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let cache else { throw Failure.noGPU }
        self.cache = cache
        guard let url = Bundle.main.url(forResource: "Mask", withExtension: "msl") else {
            throw Failure.noShader
        }
        mask = try Mask(device: device, source: String(contentsOf: url, encoding: .utf8))

        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = false
        layer.isOpaque = false
        layer.contentsScale = screen.backingScaleFactor
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.layer = layer
        view.wantsLayer = true
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                          backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        window.contentView = view
    }

    func cancelPendingShape() {
        pendingReshape?.cancel()
        pendingReshape = nil
        latest = nil
    }

    func draw(_ image: CVPixelBuffer, app: pid_t, switching: Bool) {
        let changed = changes.accept(image)
        let now = CACurrentMediaTime()
        if changes.motion { lastMotion = now }
        liveContent = now - lastMotion < 0.35
        guard changed else { return }
        if mask.app != app || changes.cornerChanged || switching {
            cancelPendingShape()
            let restored = mask.switchApp(to: app, layoutHash: changes.layoutHash)
            render(image, reshape: !restored)
            if restored {
                // Validate once after the transition, even if the stream goes idle.
                latest = image
                scheduleReshape(after: 0.1)
            }
            return
        }
        drawChangedFrame(image)
    }

    private func drawChangedFrame(_ image: CVPixelBuffer) {
        guard invert && shapeRate < 30 else {
            render(image, reshape: true)
            return
        }
        if pendingReshape != nil {
            latest = image
            render(image, reshape: false)
            return
        }
        render(image, reshape: true)
        scheduleReshape(after: 1 / Double(shapeRate))
    }

    private func scheduleReshape(after delay: Double) {
        let work = DispatchWorkItem { [weak self] in self?.finishInterval() }
        pendingReshape = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func finishInterval() {
        pendingReshape = nil
        // Refresh the last frame even if scrolling stopped between updates.
        if let latest {
            self.latest = nil
            drawChangedFrame(latest)
        }
    }

    private func render(_ image: CVPixelBuffer, reshape: Bool) {
        let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image)
        var backing: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, image, nil, .bgra8Unorm,
                                                 width, height, 0, &backing)
        let size = CGSize(width: width, height: height)
        let resized = layer.drawableSize != size
        if resized { layer.drawableSize = size }
        guard let backing, let texture = CVMetalTextureGetTexture(backing),
              let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeComputeCommandEncoder() else {
            changes = FrameChanges()
            return
        }
        mask.encode(encoder, input: texture, output: drawable.texture,
                    scale: Float(size.width / window.frame.width), invert: invert, reshape: reshape || resized,
                    layoutHash: changes.layoutHash)
        encoder.endEncoding()
        if onFirstFrame != nil {
            drawable.addPresentedHandler { [weak self] _ in
                Task { @MainActor in
                    self?.onFirstFrame?()
                    self?.onFirstFrame = nil
                }
            }
        }
        buffer.present(drawable)
        // Keep the capture surface alive until the GPU has finished reading it.
        nonisolated(unsafe) let retainedTexture = backing
        buffer.addCompletedHandler { _ in withExtendedLifetime(retainedTexture) {} }
        buffer.commit()
    }

    private enum Failure: LocalizedError {
        case noGPU, noShader
        var errorDescription: String? {
            self == .noGPU ? "Metal is unavailable." : "Could not load Mask.msl."
        }
    }
}
