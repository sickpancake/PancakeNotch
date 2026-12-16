import CoreGraphics
import Foundation
import SwiftUI

/// Which pair of edges turns pages during a Home widget drag: vertical in the open notch
/// (top = previous, bottom = next), horizontal in the app window's tabbed editor.
public enum HomeDragEdgeAxis: Sendable, Equatable {
    case vertical, horizontal
}

/// Direction of an edge-triggered page turn while dragging a Home widget.
public enum HomeDragEdge: Sendable, Equatable {
    case previous, next
    public var step: Int { self == .previous ? -1 : 1 }
}

/// Where a widget dragged in the Home editor would land. Pure maths, so it's cheap to run on every
/// pointer move and the editor only does more when the answer changes.
public enum HomeDragLanding {
    /// Width (or height, on the vertical axis) of the edge band that triggers a page turn mid-drag.
    public static let edgeBandWidth: CGFloat = 24
    /// How far outside the grid's edge the band still counts (covers the panel's outer padding).
    public static let edgeOuterMargin: CGFloat = HomeWidgetMetrics.sidePadding

    /// The cell the dragged widget's top-left corner would land on, or `nil` while the pointer is more than half
    /// a cell away from the grid.
    /// - Parameters:
    ///   - pointer: The pointer, in the same space as `grid`.
    ///   - grab: Where the pointer holds the widget, from its top-left corner.
    ///   - grid: The grid's frame.
    ///   - page: The page being shown.
    public static func slot(pointer: CGPoint, grab: CGPoint, grid: CGRect, page: Int) -> HomeSlot? {
        let cell = HomeWidgetMetrics.cellSize(in: grid.size)
        guard grid.insetBy(dx: -cell.width / 2, dy: -cell.height / 2).contains(pointer) else { return nil }
        // The widget's first cell is the one under its top-left corner, nudged half a cell so it snaps.
        let centre = CGPoint(x: pointer.x - grab.x - grid.minX + cell.width / 2,
                             y: pointer.y - grab.y - grid.minY + cell.height / 2)
        return HomeSlot(
            page: page,
            column: Int((centre.x / (cell.width + HomeWidgetMetrics.gap)).rounded(.down)),
            row: Int((centre.y / (cell.height + HomeWidgetMetrics.gap)).rounded(.down))
        )
    }

    /// Which page-turn edge band `pointer` is inside during an active drag, or `nil` when not in an
    /// active band, on a single-page Home, or at a boundary page (no wrap).
    public static func edge(
        pointer: CGPoint,
        grid: CGRect,
        axis: HomeDragEdgeAxis,
        canGoPrevious: Bool,
        canGoNext: Bool
    ) -> HomeDragEdge? {
        guard canGoPrevious || canGoNext, grid.width > 0, grid.height > 0 else { return nil }
        switch axis {
        case .vertical:
            guard pointer.x >= grid.minX, pointer.x <= grid.maxX else { return nil }
            let band = min(edgeBandWidth, grid.height / 3)
            if canGoPrevious, pointer.y >= grid.minY - edgeOuterMargin, pointer.y <= grid.minY + band {
                return .previous
            }
            if canGoNext, pointer.y >= grid.maxY - band, pointer.y <= grid.maxY + edgeOuterMargin {
                return .next
            }
            return nil
        case .horizontal:
            guard pointer.y >= grid.minY, pointer.y <= grid.maxY else { return nil }
            let band = min(edgeBandWidth, grid.width / 3)
            if canGoPrevious, pointer.x >= grid.minX - edgeOuterMargin, pointer.x <= grid.minX + band {
                return .previous
            }
            if canGoNext, pointer.x >= grid.maxX - band, pointer.x <= grid.maxX + edgeOuterMargin {
                return .next
            }
            return nil
        }
    }
}

/// Pure dwell state machine for edge-triggered page turns while dragging a Home widget.
/// Debounces rapid edge switches, preserves progress across pointer jitter inside the same band,
/// and applies a slightly longer repeat delay when continuing through multiple pages.
public struct HomeDragEdgeDwell: Sendable, Equatable {
    public static let initialDelay: TimeInterval = 0.4
    public static let repeatDelay: TimeInterval = 0.6

    public private(set) var activeEdge: HomeDragEdge?
    public private(set) var fireAt: TimeInterval?

    public init() {}

    /// Updates the hovered edge. Returns a dwell duration when the caller should schedule a turn,
    /// or `nil` when idle or continuing an already-scheduled dwell in the same edge.
    public mutating func update(edge: HomeDragEdge?, at now: TimeInterval) -> TimeInterval? {
        guard let edge else {
            reset()
            return nil
        }
        if edge == activeEdge, fireAt != nil { return nil }
        activeEdge = edge
        fireAt = now + Self.initialDelay
        return Self.initialDelay
    }

    /// Fires the pending turn once its dwell has elapsed. Returns the turn direction and an optional
    /// repeat delay if another page still exists in that direction.
    public mutating func fire(at now: TimeInterval, canContinue: Bool) -> (edge: HomeDragEdge, nextDelay: TimeInterval?)? {
        guard let edge = activeEdge, let fireAt, now >= fireAt else { return nil }
        if canContinue {
            self.fireAt = now + Self.repeatDelay
            return (edge, Self.repeatDelay)
        }
        reset()
        return (edge, nil)
    }

    public mutating func reset() {
        activeEdge = nil
        fireAt = nil
    }
}

/// Subtle monochrome edge highlight shown while a dragged widget dwells in a page-turn edge band.
public struct HomeDragEdgeHighlight: View {
    let edge: HomeDragEdge?
    let axis: HomeDragEdgeAxis

    public init(edge: HomeDragEdge?, axis: HomeDragEdgeAxis) {
        self.edge = edge
        self.axis = axis
    }

    public var body: some View {
        ZStack {
            if let edge {
                band(for: edge)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeOut(duration: 0.15), value: edge)
    }

    @ViewBuilder private func band(for edge: HomeDragEdge) -> some View {
        let thickness = HomeDragLanding.edgeBandWidth
        switch (axis, edge) {
        case (.vertical, .previous):
            strip(symbol: "chevron.up", from: .top, to: .bottom)
                .frame(maxWidth: .infinity)
                .frame(height: thickness)
                .frame(maxHeight: .infinity, alignment: .top)
        case (.vertical, .next):
            strip(symbol: "chevron.down", from: .bottom, to: .top)
                .frame(maxWidth: .infinity)
                .frame(height: thickness)
                .frame(maxHeight: .infinity, alignment: .bottom)
        case (.horizontal, .previous):
            strip(symbol: "chevron.left", from: .leading, to: .trailing)
                .frame(width: thickness)
                .frame(maxHeight: .infinity)
                .frame(maxWidth: .infinity, alignment: .leading)
        case (.horizontal, .next):
            strip(symbol: "chevron.right", from: .trailing, to: .leading)
                .frame(width: thickness)
                .frame(maxHeight: .infinity)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func strip(symbol: String, from start: UnitPoint, to end: UnitPoint) -> some View {
        ZStack {
            LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: start, endPoint: end)
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
        }
        .clipShape(.rect(cornerRadius: HomeWidgetMetrics.cornerRadius, style: .continuous))
    }
}
