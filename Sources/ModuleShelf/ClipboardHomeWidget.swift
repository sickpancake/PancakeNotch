import AppKit
import NotchCore
import SwiftUI

extension ShelfModule {
    /// Clipboard history is offered only while it runs, or while pinned copies are still there.
    public func offersHomeWidget(_ kind: HomeWidgetKind) -> Bool {
        kind != .clipboard || clipboard?.hasHistoryOrPins == true
    }

    /// The Clipboard widget's background click opens the Shelf on its Clipboard row.
    public func openedFromHome(_ kind: HomeWidgetKind) {
        guard kind == .clipboard else { return }
        showClipboard(true)
    }
}

/// Clipboard on Home (#156): a count at Small, pinned-first rows at Medium and Large. A row copies
/// through the same path as the Shelf's Clipboard tiles; only the card's padding opens the Shelf.
struct ClipboardHomeWidget: View {
    let module: ShelfModule
    let size: HomeWidgetSize
    let context: HomeWidgetContext

    var body: some View {
        let entries = module.clipboard.map { Self.ordered($0.entries) } ?? []
        let pinned = entries.count(where: \.isPinned)
        switch size {
        case .small:
            if module.hasClipboard {
                HomeSmallFace(caption: pinned == 0 ? nil : Self.pinnedText(pinned)) {
                    Image(systemName: HomeWidgetKind.clipboard.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                } value: {
                    Text(entries.count.formatted())
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        .motionContentTransition(.numericText(value: Double(entries.count)))
                        .animation(.easeInOut(duration: 0.25), value: entries.count)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(accessibilityCount(entries.count, pinned: pinned)))
            } else {
                HomeWidgetTile(kind: .clipboard, line: String(localized: "History off", comment: "Home clipboard widget: history is off"))
            }
        case .medium, .large:
            VStack(alignment: .leading, spacing: size == .medium ? 2 : 6) {
                HomeWidgetHeader(symbol: HomeWidgetKind.clipboard.symbol, title: HomeWidgetKind.clipboard.title) {
                    Text(Self.countText(entries.count))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                        .motionContentTransition(.numericText(value: Double(entries.count)))
                }
                if !module.hasClipboard {
                    HomeWidgetEmptyLine(String(localized: "Turn on Remember what I copy in Shelf settings.", comment: "Home clipboard widget: history is off"))
                } else if entries.isEmpty {
                    HomeWidgetEmptyLine(String(localized: "Nothing copied yet", comment: "Home clipboard widget: no recent copies"))
                } else {
                    rows(entries)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func rows(_ entries: [ShelfClipboardEntry]) -> some View {
        let compact = size == .medium
        let rowHeight: CGFloat = compact ? 11 : 18
        let spacing: CGFloat = compact ? 1 : 2
        let room = max(0, context.contentSize.height - (compact ? 16 : 20))
        let count = max(1, Int((room + spacing) / (rowHeight + spacing)))
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(entries.prefix(count)) { entry in
                ClipboardHomeRow(
                    module: module,
                    entry: entry,
                    imageURL: module.clipboard?.fileURL(for: entry),
                    rowHeight: rowHeight,
                    compact: compact,
                    showsActions: size == .large,
                    isCopied: module.copiedID == entry.id,
                    isSnapshot: context.isSnapshot || module.isSnapshot
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: entries.map(\.id))
        Spacer(minLength: 0)
    }

    /// Pinned copies first, each group keeping the history's newest-first order.
    static func ordered(_ entries: [ShelfClipboardEntry]) -> [ShelfClipboardEntry] {
        entries.filter(\.isPinned) + entries.filter { !$0.isPinned }
    }

    static func countText(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 clip", comment: "Home clipboard widget count")
            : String(localized: "\(count) clips", comment: "Home clipboard widget count")
    }

    static func pinnedText(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 pinned", comment: "Home clipboard widget pinned count")
            : String(localized: "\(count) pinned", comment: "Home clipboard widget pinned count")
    }

    private func accessibilityCount(_ count: Int, pinned: Int) -> String {
        let clips = Self.countText(count)
        guard pinned > 0 else { return String(localized: "Clipboard, \(clips)", comment: "Home clipboard widget VoiceOver label") }
        return String(localized: "Clipboard, \(clips), \(Self.pinnedText(pinned))", comment: "Home clipboard widget VoiceOver label with pinned copies")
    }
}

/// One copy in the widget. The row itself copies; Pin and Keep on Shelf appear only on Large under the pointer.
private struct ClipboardHomeRow: View {
    let module: ShelfModule
    let entry: ShelfClipboardEntry
    let imageURL: URL?
    let rowHeight: CGFloat
    let compact: Bool
    let showsActions: Bool
    let isCopied: Bool
    let isSnapshot: Bool
    @State private var isHovering = false
    @State private var image: NSImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            leading
            Text(entry.item.displayName)
                .font(.system(size: compact ? 9 : 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: compact ? 2 : 4)
            if showsActions, isHovering, !isCopied, !isSnapshot {
                actions.transition(.opacity)
            }
        }
        .padding(.horizontal, Self.inset)
        .frame(height: rowHeight)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: Self.shape)
        .contentShape(Self.shape)
        .padding(.horizontal, -Self.inset)
        .onHover { isHovering = $0 }
        .onTapGesture { module.clipboardTileClicked(entry) }
        .overlay {
            if isCopied {
                Text("Copied")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7)
                    .frame(height: 17)
                    .background(.white, in: Capsule())
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovering)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isCopied)
        .help(entry.item.displayName)
        .task(id: imageURL) {
            guard !compact, let imageURL else { image = nil; return }
            image = ShelfClipboardTile.thumbnail(imageURL)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityHint(Text("Copies it again", comment: "VoiceOver hint for a recent copy on Home"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { module.clipboardTileClicked(entry) }
        .accessibilityActions {
            Button(entry.isPinned ? String(localized: "Unpin") : String(localized: "Pin")) { module.clipboard?.togglePin(entry.id) }
            Button(String(localized: "Keep on Shelf")) { module.keepClipboardEntry(entry) }
        }
    }

    private static let inset: CGFloat = 5
    private static let shape = RoundedRectangle(cornerRadius: HomeWidgetMetrics.cornerRadius - inset, style: .continuous)

    /// The kind or image, with the pin badged on top so pinning never moves the text sideways.
    @ViewBuilder
    private var leading: some View {
        Group {
            if compact {
                Image(systemName: kindSymbol)
                    .font(.system(size: 7, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 16, height: 10)
                    .accessibilityHidden(true)
            } else {
                preview
                    .frame(width: rowHeight - 2, height: rowHeight - 2)
            }
        }
        .overlay(alignment: .topTrailing) {
            if entry.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: compact ? 5 : 6.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.8), radius: 1)
                    .offset(x: compact ? 1 : 2, y: 0)
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                    .accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.7), value: entry.isPinned)
    }

    @ViewBuilder
    private var preview: some View {
        switch entry.item.kind {
        case .file:
            if let image = image ?? (isSnapshot ? imageURL.flatMap(ShelfClipboardTile.thumbnail) : nil) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: rowHeight - 2, height: rowHeight - 2)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                symbolCard("photo")
            }
        case .text:
            symbolCard("text.alignleft")
        case .link:
            symbolCard("link")
        }
    }

    private func symbolCard(_ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(.white.opacity(0.1))
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: max(8, rowHeight * 0.45), weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
            }
    }

    private var kindSymbol: String {
        switch entry.item.kind {
        case .file: "photo"
        case .text: "text.alignleft"
        case .link: "link"
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            actionButton(entry.isPinned ? "pin.slash" : "pin", entry.isPinned ? String(localized: "Unpin") : String(localized: "Pin")) {
                module.clipboard?.togglePin(entry.id)
            }
            actionButton("tray.and.arrow.down", String(localized: "Keep on Shelf")) {
                module.keepClipboardEntry(entry)
            }
        }
    }

    private func actionButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .semibold))
                .frame(width: 16, height: 16)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(Text(title))
    }

    private var accessibilityLabel: String {
        let pinned = entry.isPinned ? String(localized: "Pinned, ", comment: "Prefix for a pinned recent copy") : ""
        switch entry.item.kind {
        case .file: return pinned + String(localized: "Copied image")
        case .text: return pinned + String(localized: "Copied text, \(entry.item.displayName)")
        case .link: return pinned + String(localized: "Copied link, \(entry.item.displayName)")
        }
    }
}
