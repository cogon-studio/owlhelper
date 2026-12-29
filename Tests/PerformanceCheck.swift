// swiftc Sources/SettingsView.swift Tests/PerformanceCheck.swift -o .build/PerformanceCheck
import AppKit

@main
@MainActor
enum PerformanceCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let item = NSStatusBar.system.statusItem(withLength: 24)
        let button = item.button!
        button.title = "P"
        let settings = SettingsView(icon: NSImage(size: .init(width: 20, height: 20)))
        let popover = NSPopover()
        let controller = NSViewController()
        controller.view = settings
        popover.contentViewController = controller
        popover.contentSize = settings.frame.size
        popover.behavior = .transient
        popover.delegate = settings
        popover.animates = false
        func wait(_ seconds: Double) {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline, let event = app.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
                app.sendEvent(event)
            }
        }
        func show() {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            wait(0.2)
        }
        // Drive the registered tracking area without moving the user's pointer.
        func hover(_ x: CGFloat) {
            let area = settings.trackingAreas.first { $0.owner === settings }!
            precondition(area.options.contains([.mouseEnteredAndExited, .activeAlways]))
            let point = NSPoint(x: x, y: 284)
            let inside = area.rect.contains(point)
            let event = NSEvent.enterExitEvent(with: inside ? .mouseEntered : .mouseExited,
                                               location: settings.convert(point, to: nil),
                                               modifierFlags: [], timestamp: 0,
                                               windowNumber: settings.window!.windowNumber, context: nil,
                                               eventNumber: 0, trackingNumber: 0, userData: nil)!
            if inside { settings.mouseEntered(with: event) } else { settings.mouseExited(with: event) }
        }
        func visible() -> Bool {
            guard let box = settings.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.boxType == .custom }),
                  !box.isHidden else { return false }
            let fields = box.contentView!.subviews.compactMap { $0 as? NSTextField }
            return ["Idle", "Scrolling", "1.0%", "6.6%"].allSatisfy { value in
                fields.contains { $0.stringValue == value && !$0.isHiddenOrHasHiddenAncestor }
            }
        }
        wait(0.2)
        show()
        hover(180)
        precondition(!visible())
        for x in [25, 37, 85] {
            hover(CGFloat(x))
            precondition(visible())
        }
        hover(261)
        precondition(!visible())
        hover(70)
        precondition(visible())
        popover.close()
        wait(0.1)
        show()
        precondition(!visible())
        popover.close()
        print("PASS: icon, gap, Performance label, exit to Quit, close and reopen")
    }
}
