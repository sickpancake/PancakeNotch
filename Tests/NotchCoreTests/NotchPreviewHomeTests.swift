import Testing
@testable import NotchCore

@MainActor
struct NotchPreviewHomeTests {
    @Test func injectedHomeKeepsPowerBatteryWidgetOnlyWhilePowerIsThere() {
        let batteryOnly = HomeLayout(placements: [
            HomePlacement(kind: .battery, size: .small, slot: HomeSlot(page: 0, column: 0, row: 0)),
        ])
        let host = NotchPreviewHost(
            behavior: NotchBehavior(),
            screenWidth: 560,
            arrangement: nil,
            homeLayout: batteryOnly,
            acceptsDragSource: { _ in true }
        )

        host.model.modules = [CatalogModule("power")]
        #expect(host.model.home.layout == batteryOnly)
        #expect(host.model.homeLayout.contains(.battery))

        host.model.modules = []
        #expect(!host.model.homeLayout.contains(.battery))
    }
}
