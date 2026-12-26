import AppKit
import CoreGraphics
import Testing
@testable import NotchCore

@MainActor
struct NotchPreviewTests {
    @Test func detachedPreviewDoesNotTick() {
        let host = NotchPreviewHost(behavior: NotchBehavior(), screenWidth: 560, arrangement: nil, acceptsDragSource: { _ in true })
        #expect(!host.model.isOnScreen)
    }

    @Test func containerReportsVisibilityWhenDetached() {
        let container = NotchContainerView(content: NSView(), contentSize: CGSize(width: 100, height: 100))
        var visible: Bool?
        container.onVisibilityChange = { visible = $0 }
        container.viewDidMoveToWindow()
        #expect(visible == false)
    }
    @Test func restingSizeFitsTheOpenPanel() {
        let size = NotchPreview.restingSize(screenWidth: 560)
        let layout = NotchPreviewHost.layout(screenWidth: 560)
        #expect(size == layout.windowFrame(for: .expanded).size)
        // The pretend screen is wide enough for the whole open panel and its shadow.
        #expect(size.width <= 560)
    }

    @Test(arguments: [560.0, 640.0])
    func previewCentersTitlesBetweenNavigationAndActions(screenWidth: CGFloat) {
        let layout = NotchPreviewHost.layout(screenWidth: screenWidth)
        let model = NotchViewModel(layout: layout, state: .expanded, arrangement: ModuleArrangement())
        model.modules = ModuleArrangement.knownModules.map(RankedModule.init)
        let body = layout.bodySize(for: .expanded)
        #expect(layout.bodySize(for: .closed) == NotchGeometry.simulatedSize)
        #expect(model.barTabIDs == ModuleArrangement.defaultFavorites)
        #expect(NotchModuleBar.moduleLayout(layout, tab: nil).bandCenterWidth == 0)
        for id in ModuleArrangement.knownModules {
            let tab = NotchModuleBar.VisitingTab(title: ModuleCatalog.info(id).title, layout: layout)
            #expect(tab.leading + tab.width / 2 == body.width / 2)
            #expect(NotchModuleBar.width(for: model) <= tab.leading)
            let panel = NotchModuleBar.moduleLayout(layout, tab: tab)
            #expect(tab.leading + tab.width + NotchModuleBar.visitingTrailingGap <= (body.width + panel.bandCenterWidth) / 2)
            #expect(tab.reserved == 0)
        }
    }

    @Test func desktopTitleLayoutDoesNotMoveTheHardwareTab() {
        let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
        let tab = NotchModuleBar.VisitingTab(title: "Agents", layout: layout)
        let cameraEnd = (layout.bodySize(for: .expanded).width + layout.geometry.notchRect.width) / 2
        #expect(tab.leading == cameraEnd + NotchModuleBar.visitingGap)
        #expect(tab.reserved == NotchModuleBar.visitingTabRoom(title: "Agents"))
        #expect(NotchModuleBar.moduleLayout(layout, tab: tab) == layout)
    }

    @Test func tallPanelNeedsMoreRoomThanResting() {
        var layout = NotchPreviewHost.layout(screenWidth: 560)
        layout.isTall = true
        #expect(layout.windowFrame(for: .expanded).height > NotchPreview.restingSize(screenWidth: 560).height)
    }

    @Test func dropPointsLandInTheBody() {
        let layout = NotchPreviewHost.layout(screenWidth: 560)
        let origin = layout.bodyOrigin(for: .expanded)
        let point = NotchDropRouter.bodyPoint(CGPoint(x: origin.x + 10, y: 20), layout: layout)
        #expect(point == CGPoint(x: 10, y: 20))
    }
}
