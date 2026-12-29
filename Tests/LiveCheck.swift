// Run with OwlHelper open in Dark Mode. Check each display in global window coordinates.
import AppKit

let app = NSApplication.shared
let screens = NSScreen.screens
let panels = screens.map { screen in
    let frame = screen.frame
    let panel = NSWindow(contentRect: CGRect(x: frame.midX - 128, y: frame.midY - 80,
                                             width: 256, height: 160),
                         styleMask: .borderless, backing: .buffered, defer: false)
    panel.backgroundColor = .white
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
    panel.ignoresMouseEvents = true
    panel.orderFrontRegardless()
    return panel
}
RunLoop.main.run(until: Date().addingTimeInterval(1.3))
let ids = NSRunningApplication.runningApplications(withBundleIdentifier: "com.rinnguyen.OwlHelper")
    .map(\.processIdentifier)
var passed = !screens.isEmpty
for (screen, panel) in zip(screens, panels) {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenAboveWindow, CGWindowID(panel.windowNumber))
        as? [[String: Any]] ?? []
    let frame = screen.frame
    let covered = windows.contains { info in
        guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, ids.contains(pid),
              let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
        return bounds["Width"] == frame.width && bounds["Height"] == frame.height
            && bounds["X"] == frame.minX && bounds["Y"] == screens[0].frame.maxY - frame.maxY
    }
    panel.orderOut(nil)
    print(covered ? "PASS" : "FAIL", screen.localizedName, "overlay above test panel")
    passed = passed && covered
}
exit(passed ? 0 : 1)
