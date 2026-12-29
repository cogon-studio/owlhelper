import AppKit
import ScreenCaptureKit

@MainActor
final class OwlHelper: NSObject, NSApplicationDelegate, SCStreamOutput, SCStreamDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let settings: SettingsView
    private var shapeRate: Int { Int(settings.rate.doubleValue.rounded()) }
    private var rateUpdate: Task<Void, Never>?
    private var automatic = true
    private var scrollMonitor: Any?
    private weak var scrolling: Overlay?
    private var scrollEnd: DispatchWorkItem?
    private var activeApp = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    private var switchEnd: DispatchWorkItem?
    private var invert = UserDefaults.standard.bool(forKey: "invertColors")
    private var strengthKey: String { invert ? "inversionPercent" : "dimmingPercent" }
    private var appearance: NSKeyValueObservation?
    private var startup: Task<Void, Never>?
    private var outputs: [(overlay: Overlay, stream: SCStream?, config: SCStreamConfiguration)] = []
    private var enabled = true

    override init() {
        let icon = NSImage(contentsOf: Bundle.main.url(forResource: "Owl", withExtension: "svg")!)!
        icon.isTemplate = true
        icon.size = NSSize(width: 21, height: 19.25)
        settings = SettingsView(icon: icon)
        super.init()
        item.button?.image = icon
        item.button?.setAccessibilityLabel("OwlHelper")
        item.button?.toolTip = "OwlHelper"
        item.button?.target = self
        item.button?.action = #selector(showSettings)
        popover.behavior = .transient
        popover.delegate = settings
        let controller = NSViewController()
        controller.view = settings
        popover.contentViewController = controller
        popover.contentSize = settings.frame.size
    }

    @objc private func showSettings() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        UserDefaults.standard.register(defaults: ["dimmingPercent": 40, "inversionPercent": 100,
                                                 "shapeRate": 1, "autoRefresh": true])
        automatic = UserDefaults.standard.bool(forKey: "autoRefresh")
        for control in [settings.toggle, settings.autoRefresh, settings.mode, settings.strength, settings.rate] {
            control.target = self
        }
        settings.toggle.action = #selector(toggleEnabled)
        settings.autoRefresh.action = #selector(toggleAuto)
        settings.mode.action = #selector(toggleInvert)
        settings.strength.action = #selector(changeStrength)
        settings.rate.action = #selector(changeRate)
        settings.strength.isContinuous = true
        settings.rate.isContinuous = true
        loadStrength()
        updateRateControl()
        appearance = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        refresh()
    }

    @objc private func appActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              activeApp != app.processIdentifier else { return }
        activeApp = app.processIdentifier
        guard !outputs.isEmpty else { return }
        // Wake idle streams long enough to see the new menu bar and window transition.
        for output in outputs { output.overlay.cancelPendingShape() }
        switchEnd?.cancel()
        let end = DispatchWorkItem { [weak self] in
            self?.switchEnd = nil
            self?.applyRate()
        }
        switchEnd = end
        applyRate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: end)
    }

    private func loadStrength() {
        settings.mode.selectedSegment = invert ? 1 : 0
        settings.strength.integerValue = UserDefaults.standard.integer(forKey: strengthKey)
        settings.percent.stringValue = "\(settings.strength.integerValue)%"
    }

    @objc private func toggleInvert() {
        guard invert != (settings.mode.selectedSegment == 1) else { return }
        invert = settings.mode.selectedSegment == 1
        UserDefaults.standard.set(invert, forKey: "invertColors")
        loadStrength()
        refresh()
    }

    @objc private func changeStrength() {
        let value = Int(settings.strength.doubleValue.rounded())
        settings.percent.stringValue = "\(value)%"
        UserDefaults.standard.set(value, forKey: strengthKey)
        // Change the existing mask immediately, even when capture is idle.
        for output in outputs { output.overlay.window.alphaValue = CGFloat(value) / 100 }
    }

    @objc private func changeRate() {
        settings.frequency.stringValue = "\(shapeRate) Hz"
        UserDefaults.standard.set(shapeRate, forKey: "shapeRate")
        applyRate(debounce: true)
    }

    @objc private func toggleAuto() {
        automatic = settings.autoRefresh.state == .on
        UserDefaults.standard.set(automatic, forKey: "autoRefresh")
        updateScrollMonitor()
        applyRate()
    }

    private func updateRateControl() {
        settings.autoRefresh.state = automatic ? .on : .off
        settings.rate.isHidden = automatic
        settings.hint.isHidden = !automatic
        settings.rate.integerValue = automatic ? (scrolling == nil ? 1 : 30) : UserDefaults.standard.integer(forKey: "shapeRate")
        settings.frequency.stringValue = "\(shapeRate) Hz"
    }

    private func updateScrollMonitor() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        scrollEnd?.cancel()
        scrollEnd = nil
        scrolling = nil
        updateRateControl()
        // Scrolling wakes live inversion even when the shape rate is set manually.
        guard automatic || invert, !outputs.isEmpty else { return }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
            self?.didScroll(at: NSEvent.mouseLocation)
        }
    }

    private func didScroll(at point: NSPoint) {
        guard let output = outputs.first(where: { $0.overlay.window.frame.contains(point) }) else { return }
        if scrolling !== output.overlay {
            scrolling = output.overlay
            applyRate()
        }
        scrollEnd?.cancel()
        let end = DispatchWorkItem { [weak self] in
            self?.scrolling = nil
            self?.applyRate()
        }
        scrollEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: end)
    }

    private func applyRate(debounce: Bool = false) {
        if automatic { updateRateControl() }
        rateUpdate?.cancel()
        rateUpdate = Task {
            if debounce { try? await Task.sleep(for: .milliseconds(120)) }
            await startup?.value
            guard !Task.isCancelled else { return }
            for output in outputs {
                let hz = automatic && output.overlay !== scrolling ? 1 : shapeRate
                output.overlay.shapeRate = hz
                let live = invert && (output.overlay.liveContent || output.overlay === scrolling)
                let captureHz = switchEnd != nil || live ? 30 : (invert ? 1 : hz)
                if let stream = output.stream, output.config.minimumFrameInterval.timescale != Int32(captureHz) {
                    output.config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(captureHz))
                    do {
                        try await stream.updateConfiguration(output.config)
                    } catch {
                        if !Task.isCancelled { fail(error.localizedDescription) }
                        return
                    }
                    if Task.isCancelled { return }
                }
            }
        }
    }

    @objc private func toggleEnabled() {
        enabled = settings.toggle.state == .on
        refresh()
    }

    private func stop() {
        switchEnd?.cancel()
        switchEnd = nil
        rateUpdate?.cancel()
        startup?.cancel()
        for output in outputs {
            output.overlay.window.orderOut(nil)
            output.stream?.stopCapture(completionHandler: nil)
        }
        outputs.removeAll()
        updateScrollMonitor()
    }

    private func refresh() {
        stop()
        settings.toggle.state = enabled ? .on : .off
        settings.status.toolTip = nil
        guard enabled else { settings.status.stringValue = "Paused"; return }
        guard NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua else {
            settings.status.stringValue = "Waiting for Dark Mode"
            return
        }
        settings.status.stringValue = "Starting…"
        startup = Task {
            do {
                let screens = NSScreen.screens
                guard !Task.isCancelled, !screens.isEmpty else { return }
                // Make all overlay windows discoverable for capture exclusion.
                outputs = try screens.map { (try Overlay(screen: $0, invert: invert), nil, SCStreamConfiguration()) }
                for output in outputs { output.overlay.window.orderFrontRegardless() }
                // WindowServer can publish our window after the first content snapshot.
                var content = try await SCShareableContent.current
                for _ in 0..<10 {
                    if content.applications.contains(where: { $0.processID == getpid() }) { break }
                    try await Task.sleep(for: .milliseconds(150))
                    content = try await SCShareableContent.current
                }
                guard !Task.isCancelled else { return }
                guard let app = content.applications.first(where: { $0.processID == getpid() }) else {
                    fail("OwlHelper unavailable")
                    return
                }
                var remaining = screens.count
                for (index, screen) in screens.enumerated() {
                    let key = NSDeviceDescriptionKey("NSScreenNumber")
                    guard let id = screen.deviceDescription[key] as? CGDirectDisplayID,
                          let display = content.displays.first(where: { $0.displayID == id }) else {
                        fail("Display unavailable: \(screen.localizedName)")
                        return
                    }
                    outputs[index].overlay.window.alphaValue = settings.strength.doubleValue.rounded() / 100
                    outputs[index].overlay.shapeRate = shapeRate
                    outputs[index].overlay.onFirstFrame = { [status = settings.status, invert] in
                        remaining -= 1
                        if remaining == 0 { status.stringValue = invert ? "Inverting bright areas" : "Dimming bright areas" }
                        NSLog("OwlHelper presented first frame on display %u", id)
                    }
                    let filter = SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
                    let config = outputs[index].config
                    config.width = Int(screen.frame.width * screen.backingScaleFactor)
                    config.height = Int(screen.frame.height * screen.backingScaleFactor)
                    config.pixelFormat = kCVPixelFormatType_32BGRA
                    config.minimumFrameInterval = CMTime(value: 1, timescale: invert ? 1 : Int32(shapeRate))
                    config.showsCursor = false
                    let capture = SCStream(filter: filter, configuration: config, delegate: self)
                    try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
                    outputs[index].stream = capture
                    try await capture.startCapture()
                    guard !Task.isCancelled else {
                        try? await capture.stopCapture()
                        return
                    }
                }
                updateScrollMonitor()
            } catch {
                if !Task.isCancelled { fail(error.localizedDescription) }
            }
        }
    }

    private func fail(_ message: String) {
        NSLog("OwlHelper capture failed: %@", message)
        stop()
        enabled = false
        settings.status.stringValue = CGPreflightScreenCaptureAccess() ? message : "Allow Screen Recording, then relaunch"
        settings.toggle.state = .off
        settings.status.toolTip = settings.status.stringValue
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.outputs.contains(where: { $0.stream === stream }) else { return }
            if self.outputs.count != NSScreen.screens.count {
                self.refresh()
            } else {
                self.fail(error.localizedDescription)
            }
        }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                            of type: SCStreamOutputType) {
        MainActor.assumeIsolated {
            guard let output = outputs.first(where: { $0.stream === stream }),
                  let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                  let raw = info.first?[.status] as? Int,
                  raw == SCFrameStatus.complete.rawValue,
                  let image = sample.imageBuffer else { return }
            let wasLive = output.overlay.liveContent
            output.overlay.draw(image, app: activeApp, switching: switchEnd != nil)
            if invert && wasLive != output.overlay.liveContent { applyRate() }
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = OwlHelper()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
