# OwlHelper

A macOS menu bar app that softens large white areas in Dark Mode. Read a bright PDF, watch a lecture or browse a light-only website without dimming your entire display.

[Try the preview](https://cogon.studio/owlhelper/) · [Download the signed DMG](https://github.com/thanhhoa214/homebrew-owlhelper/releases/download/v1.0.1/OwlHelper-1.0.1.dmg) · [Releases and checksums](https://github.com/thanhhoa214/homebrew-owlhelper/releases)

## Why it exists

A lecture slide filled most of the display with white even though macOS was in Dark Mode. Filtering individual white pixels left bright specks around the text and a white patch under the presenter’s arm. OwlHelper looks for connected bright regions so it can treat the slide as one shape.

## Install

Requires macOS 14 or later on Apple silicon or Intel. Open the notarized DMG and drag OwlHelper into Applications, or install through [Homebrew](https://github.com/thanhhoa214/homebrew-owlhelper).

```sh
brew install --cask thanhhoa214/owlhelper/owlhelper
```

1. Open OwlHelper and switch macOS to Dark Mode.
2. In System Settings → Privacy & Security, allow OwlHelper under Screen & System Audio Recording (Screen Recording on older systems). Quit and reopen if prompted.
3. Click the owl in the menu bar. Choose **Dim** to soften bright backgrounds or **Invert** to reverse everything inside them, including text, photos and video. Each mode remembers its own strength.

**Auto refresh** adjusts shape detection separately on each display. It runs at up to 30 Hz where you scroll and returns to 1 Hz afterward. Turn Auto off to choose a manual shape rate. Invert can update moving content between shape checks. Hover over **Performance** for recorded benchmarks.

**App switching (on main)** briefly wakes capture when macOS activates an app. A change in the top-left 192 × 32 pixels also triggers an immediate shape check. Each display keeps up to three recent app masks in memory, capped at 24 MiB per display. A matching layout can reuse its mask with fresh pixels, then OwlHelper checks the shape again. Pausing clears the cache.

## Privacy and limitations

ScreenCaptureKit supplies frames for local processing. OwlHelper never saves or uploads screen content. It listens for scroll events to adjust refresh speed. Switch it off in the menu to stop capture.

Detection uses pixel brightness and geometry. It can miss small bright areas or include an image surrounded by white. Use Dim for color-sensitive material. Protected video may be unavailable to screen capture.

## Build from source

Use a Mac with Xcode and the macOS 14 SDK or later. Open `OwlHelper.xcodeproj`, select the OwlHelper scheme and run it on My Mac. The checked-in project uses local ad hoc signing. You can also build from the repository root.

```sh
xcodebuild -project OwlHelper.xcodeproj -scheme OwlHelper \
  -configuration Debug -destination 'platform=macOS' -derivedDataPath .build build
open .build/Build/Products/Debug/OwlHelper.app
```

Quit any installed copy first. macOS may ask for Screen Recording access again after a local rebuild. For a consistent development signature, select your own team and Apple Development identity in Xcode.

## How it works

- [Screen capture and controls](Sources/main.swift) manage a separate stream for each display and exclude OwlHelper’s own windows.
- [Frame comparisons](Sources/FrameChanges.swift) skip duplicate frames and detect motion. Even a single changed pixel triggers an update.
- [Metal kernels](Sources/Mask.msl) group bright pixels, filter small areas and identify enclosed content for Invert.
- [The overlay](Sources/Overlay.swift) draws the result in a transparent, click-through window.

## Checks

Run these from a graphical macOS session with Metal support.

```sh
mkdir -p .build
swiftc Sources/FrameChanges.swift Tests/FrameCheck.swift -o .build/FrameCheck && .build/FrameCheck
swiftc Sources/Mask.swift Tests/MaskCheck.swift -o .build/MaskCheck && .build/MaskCheck
swiftc Sources/SettingsView.swift Tests/PerformanceCheck.swift -o .build/PerformanceCheck && .build/PerformanceCheck
```

With OwlHelper enabled in Dark Mode, run `swift Tests/LiveCheck.swift` to check the overlay on every connected display. The test briefly shows a white panel on each screen.

## License

[MIT](LICENSE) · Built by [cogon.studio](https://cogon.studio/).
