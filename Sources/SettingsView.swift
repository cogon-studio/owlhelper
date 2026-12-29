import AppKit

final class SettingsView: NSView, NSPopoverDelegate {
    override var isFlipped: Bool { true }

    let status = NSTextField(labelWithString: "")
    let toggle = NSSwitch()
    let mode = NSSegmentedControl(labels: ["Dim", "Invert"], trackingMode: .selectOne, target: nil, action: nil)
    let strength = NSSlider(value: 40, minValue: 0, maxValue: 100, target: nil, action: nil)
    let percent = NSTextField(labelWithString: "")
    let autoRefresh = NSSwitch()
    let rate = NSSlider(value: 1, minValue: 1, maxValue: 30, target: nil, action: nil)
    let frequency = NSTextField(labelWithString: "")
    let hint = NSTextField(labelWithString: "1 Hz idle  ·  30 Hz scrolling")

    private let benchmark = NSBox()

    init(icon: NSImage) {
        super.init(frame: NSRect(x: 0, y: 0, width: 312, height: 308))
        let logo = NSImageView(image: icon)
        logo.imageScaling = .scaleProportionallyUpOrDown
        logo.contentTintColor = .labelColor
        place(logo, 18, 18, 34, 32)
        let title = NSTextField(labelWithString: "OwlHelper")
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        place(title, 62, 13, 180, 21)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        place(status, 62, 35, 180, 17)
        toggle.setAccessibilityLabel("Enable OwlHelper")
        place(toggle, 248, 20, 48, 28)
        separator(66)

        mode.segmentDistribution = .fillEqually
        mode.setAccessibilityLabel("Effect")
        place(mode, 16, 80, 280, 30)
        place(NSTextField(labelWithString: "Strength"), 18, 123, 158, 18)
        place(percent, 214, 123, 80, 18)
        strength.setAccessibilityLabel("Strength")
        place(strength, 16, 146, 280, 22)
        separator(181)

        place(NSTextField(labelWithString: "Auto refresh"), 18, 198, 142, 18)
        autoRefresh.setAccessibilityLabel("Auto refresh")
        place(autoRefresh, 248, 193, 48, 28)
        place(frequency, 160, 198, 78, 18)
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        place(hint, 18, 224, 276, 18)
        rate.setAccessibilityLabel("Shape refresh rate in hertz")
        place(rate, 16, 222, 280, 22)
        for field in [percent, frequency] {
            field.alignment = .right
            field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            field.textColor = .secondaryLabelColor
        }
        separator(258)

        let info = NSImageView(image: NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)!)
        info.contentTintColor = .secondaryLabelColor
        let performance = NSTextField(labelWithString: "Performance")
        performance.font = .systemFont(ofSize: 12, weight: .medium)
        performance.textColor = .secondaryLabelColor
        place(info, 18, 275, 16, 16)
        place(performance, 40, 275, 102, 18)
        let quit = NSButton(title: "Quit", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quit.keyEquivalent = "q"
        quit.controlSize = .small
        quit.bezelStyle = .rounded
        place(quit, 238, 269, 60, 28)
        configureBenchmark(for: performance)
    }

    required init?(coder: NSCoder) { nil }

    private func configureBenchmark(for label: NSTextField) {
        // Keep the hover target active while another app has keyboard focus.
        addTrackingArea(NSTrackingArea(rect: NSRect(x: 12, y: 266, width: 130, height: 34),
                                       options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        benchmark.boxType = .custom
        benchmark.borderColor = .separatorColor
        benchmark.cornerRadius = 10
        benchmark.fillColor = .windowBackgroundColor
        benchmark.contentViewMargins = .zero
        benchmark.isHidden = true
        place(benchmark, 10, 72, 292, 190)

        let rows = [
            ["Invert", "Idle", "Scrolling"],
            ["CPU", "1.0%", "6.6%"],
            ["GPU time", "5.6 ms/s", "136 ms/s"],
            ["CPU power", "1.1 mW", "4.4 mW"]
        ]
        let context = """
        M3 Pro · 2 displays · 3 runs per test
        Simulated scrolling on one display.
        CPU is relative to one core. GPU time is
        Metal execution time per second.
        Battery drain unavailable on AC power.
        """
        label.setAccessibilityHelp(rows.map { $0.joined(separator: ", ") }.joined(separator: "\n") + "\n" + context)
        for (row, values) in rows.enumerated() {
            for (column, value) in values.enumerated() {
                let field = NSTextField(labelWithString: value)
                field.font = .monospacedDigitSystemFont(ofSize: 12, weight: row == 0 ? .semibold : .regular)
                field.alignment = column == 0 ? .left : .right
                field.frame = NSRect(x: 12 + 88 * column, y: 160 - 22 * row, width: 88, height: 18)
                benchmark.addSubview(field)
            }
        }
        let note = NSTextField(wrappingLabelWithString: context)
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.frame = NSRect(x: 12, y: 8, width: 264, height: 76)
        benchmark.addSubview(note)
    }

    override func mouseEntered(with event: NSEvent) { benchmark.isHidden = false }
    override func mouseExited(with event: NSEvent) { benchmark.isHidden = true }

    func popoverDidClose(_ notification: Notification) { benchmark.isHidden = true }

    private func place(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        view.frame = NSRect(x: x, y: y, width: width, height: height)
        addSubview(view)
    }

    private func separator(_ y: CGFloat) {
        let line = NSBox()
        line.boxType = .separator
        place(line, 18, y, 276, 1)
    }
}
