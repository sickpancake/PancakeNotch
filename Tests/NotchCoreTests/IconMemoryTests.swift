import AppKit
import NotchCore
import SwiftUI
import Testing

// Run alone in a fresh process so other tests can't warm up the graphics renderer.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["PANCAKENOTCH_ICON_PROBE"] == "1"))
func iconMemory() async throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: -8000, y: -8000, width: 80, height: 80),
                          styleMask: .borderless, backing: .buffered, defer: false)
    let model = Playback()
    window.contentView = NSHostingView(rootView: ProbeButton(model: model))
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(500))
    let baseline = try footprint()
    for click in 1...8 {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 40, y: 40),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: click, clickCount: 1, pressure: 1))
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(type == .leftMouseDown ? 50 : 400))
        }
        try #require(model.clicks == click)
        _ = try footprint()
    }
    #expect(try footprint() < baseline + 32 * 1024 * 1024)
}

private func footprint() throws -> UInt64 {
    var info = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    try #require(result == 0)
    print("Footprint bytes \(info.ri_phys_footprint), peak \(info.ri_lifetime_max_phys_footprint)")
    return info.ri_lifetime_max_phys_footprint
}

@MainActor @Observable private final class Playback {
    var clicks = 0
}

private struct ProbeButton: View {
    let model: Playback

    var body: some View {
        NotchRoundButton(symbol: model.clicks.isMultiple(of: 2) ? "play.fill" : "pause.fill", label: "Playback") {
            withAnimation { model.clicks += 1 }
        }
        .frame(width: 80, height: 80)
    }
}
