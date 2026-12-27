import AgentsCore
import AppKit
import NotchCore
import Observation
import SwiftUI

/// AI Usage in the notch (ADR-0037): the plan limits and token totals of the Claude Code and Codex
/// accounts on this Mac, with a ring and a number in the compact ear when one is nearly out.
@MainActor
@Observable
public final class AIUsageModule: NotchModule {
    public let center: UsageCenter

    @ObservationIgnored public private(set) weak var notch: NotchViewModel?

    /// The account menu is showing: it keeps the notch open.
    private(set) var isMenuOpen = false
    private(set) var focusedAccount: AccountSelection = .all
    var menuChoices: [AccountSelection] {
        [.all] + AgentTool.allCases.flatMap { tool in
            center.accounts.filter { $0.tool == tool }.map { .account($0.id) }
        }
    }
    /// What the peek strip is about (the latest account to run low).
    var peekNear: NearLimit?
    var peekReset: LimitResetNotice?
    @ObservationIgnored private var exampleTask: Task<Void, Never>?
    @ObservationIgnored private var resetRetryObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private var attachment = 0
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var retryInputMonitor: Any?
    @ObservationIgnored private var retryLocalInputMonitor: Any?
    /// Emails show in full after a click on one, until the notch closes.
    private(set) var revealsEmails = false
    /// Whether this copy peeks. The center tells one module, so Home's live copy doesn't.
    @ObservationIgnored private let peeks: Bool
    /// Rendering off-screen: plain lists instead of scroll views.
    @ObservationIgnored public var isSnapshot = false
    /// Rendering off-screen: the model bar's segment whose tip shows, as if hovered.
    @ObservationIgnored var snapshotModelTip: Int?
    /// `viewShown()` was called and `viewHidden()` hasn't been yet (the center counts them).
    @ObservationIgnored private var isShowingHistory = false
    @ObservationIgnored private var clickAwayMonitor: Any?
    @ObservationIgnored private var appSwitchObserver: (any NSObjectProtocol)?

    public init(center: UsageCenter, peeks: Bool = true) {
        self.center = center
        self.peeks = peeks
    }

    // MARK: NotchModule

    public var moduleID: String { "aiUsage" }
    public var title: String { String(localized: "AI Usage", comment: "Module name") }
    public var symbol: String { "gauge.with.dots.needle.50percent" }

    public var menuStatus: String? {
        if center.accounts.isEmpty {
            if center.hubs?.connections.isEmpty == false { return String(localized: "Usage hub accounts") }
            return String(localized: "No accounts found", comment: "Module Menu status")
        }
        let account = center.selectedAccount
        return AIUsageText.menuStatus(account: account, limits: account.flatMap { center.limits[$0.id] })
    }

    /// An ear while the followed account is under 10% left, or always (Settings).
    public var isActive: Bool { center.earReading != nil }

    public var accessibilityStatus: String? { center.earReading.map { AIUsageText.spoken($0, now: .now) } }

    public func attach(to notch: NotchViewModel?) {
        attachment += 1
        self.notch = notch
        guard notch != nil else {
            closeMenu()
            hideHistory()
            if peeks { center.onNearLimit = nil; center.onResetsPending = nil }
            exampleTask?.cancel()
            stopResetRetry()
            for observer in resetRetryObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
            resetRetryObservers = []
            return
        }
        if peeks {
            center.onNearLimit = { [weak self] near in self?.ranLow(near) }
            center.onResetsPending = { [weak self] in self?.showPendingReset() }
            if resetRetryObservers.isEmpty {
                for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
                    let observer = NSWorkspace.shared.notificationCenter.addObserver(
                        forName: name, object: nil, queue: .main
                    ) { [weak self] _ in
                        MainActor.assumeIsolated { self?.resetRetryInteractionOccurred() }
                    }
                    resetRetryObservers.append(observer)
                }
            }
            observeResetDelivery(generation: attachment)
            showPendingReset()
        }
        observeCenter()
        notch?.activityChanged()
    }

    public func expandedView(layout: NotchLayout) -> AnyView {
        AnyView(AIUsageView(module: self, layout: AgentsLayout(layout)))
    }

    public var earConfiguration: CompactEarConfiguration? { CompactEarConfiguration() }

    public func compactEars(layout: NotchLayout) -> CompactEars? {
        CompactEars(main: AnyView(AIUsageEar(module: self)))
    }

    public func peekView(layout: NotchLayout) -> AnyView? {
        if let peekReset {
            return AnyView(AIUsageResetPeek(notice: peekReset, snapshot: isSnapshot)
                .id(peekReset.items.map { "\($0.reset.key):\($0.reset.endedAt.timeIntervalSince1970)" }.joined(separator: ",")))
        }
        return peekNear.map { AnyView(AIUsagePeek(near: $0)) }
    }

    public var peekSummary: String? {
        if let peekReset {
            let text = AIUsageText.resetPeek(peekReset)
            return text.subject + " · " + text.detail
        }
        guard let peekNear else { return nil }
        let text = AIUsageText.peek(peekNear, now: .now)
        return text.subject + " · " + text.detail
    }

    /// The token history is read only while this view is on screen.
    public func notchDidOpen() {
        guard !isShowingHistory else { return }
        isShowingHistory = true
        center.viewShown()
    }

    public func notchDidClose() {
        closeMenu()
        hideHistory()
        revealsEmails = false
    }

    public func userSwitchedAway() {
        closeMenu()
        hideHistory()
        revealsEmails = false
    }

    func toggleEmails() {
        revealsEmails.toggle()
    }

    private func hideHistory() {
        guard isShowingHistory else { return }
        isShowingHistory = false
        center.viewHidden()
    }

    // MARK: Following the limits

    /// Re-checks the ear whenever the limits change. Observation only: nothing is polled.
    private func observeCenter() {
        withObservationTracking {
            _ = center.earReading
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.notch != nil else { return }
                self.notch?.activityChanged()
                self.observeCenter()
            }
        }
    }

    /// An account dropped under 10% left: a peek, unless the notch is open and shows it.
    private func ranLow(_ near: NearLimit) {
        guard let notch, notch.state != .expanded else { return }
        // A reset already showing keeps its four seconds. Near-limit warnings can try next time.
        guard peekReset == nil || notch.peekModuleID != moduleID else { return }
        peekReset = nil
        peekNear = near
        notch.peek(self, for: .seconds(4))
    }

    private func observeResetDelivery(generation: Int) {
        withObservationTracking {
            _ = notch?.state
            _ = notch?.peekModuleID
            _ = notch?.automaticPeeksAvailable
            _ = notch?.isPinned
            _ = center.settings.peeksOnReset
            _ = center.settings.usageEnabled
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.notch != nil, self.attachment == generation else { return }
                if !self.center.settings.peeksOnReset || !self.center.settings.usageEnabled {
                    self.stopResetRetry()
                    if self.peekReset != nil { self.notch?.cancelPeek(for: self) }
                } else { self.showPendingReset() }
                self.observeResetDelivery(generation: generation)
            }
        }
    }

    func showPendingReset() {
        guard peeks, let notch else { return }
        guard let notice = center.nextResetNotice() else {
            if center.pendingResets.isEmpty { stopResetRetry() }
            return
        }
        guard notch.state != .expanded, notch.peekModuleID == nil else { return }
        peekReset = notice
        if notch.peek(self, for: .seconds(4), revealOverFullScreen: true, waitingForOtherPeeks: true) {
            center.resetNoticeStarted(notice)
            stopResetRetry()
        } else {
            peekReset = nil
            // Approved behavior: Mission Control can defer a reset until the next interaction.
            // Cover the pointer both outside and inside PancakeNotch. Monitors exist only while
            // delivery is blocked; no task reschedules itself to poll for overlay dismissal.
            let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp, .scrollWheel]
            if retryInputMonitor == nil {
                retryInputMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in
                    MainActor.assumeIsolated { self?.resetRetryInteractionOccurred() }
                }
            }
            if retryLocalInputMonitor == nil {
                retryLocalInputMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                    MainActor.assumeIsolated { self?.resetRetryInteractionOccurred() }
                    return event
                }
            }
        }
    }

    /// One attempt after an actual pointer, application or Space event. The short delay lets that
    /// event's overlay animation settle; if it is still blocked, another real event is required.
    func resetRetryInteractionOccurred() {
        guard peeks, notch != nil, retryTask == nil, !center.pendingResets.isEmpty else { return }
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            guard let self else { return }
            self.retryTask = nil
            self.showPendingReset()
        }
    }

    private func stopResetRetry() {
        retryTask?.cancel()
        retryTask = nil
        if let retryInputMonitor { NSEvent.removeMonitor(retryInputMonitor) }
        if let retryLocalInputMonitor { NSEvent.removeMonitor(retryLocalInputMonitor) }
        retryInputMonitor = nil
        retryLocalInputMonitor = nil
    }

    /// Only the Modules card's practice copy receives this request from its own button.
    public func showResetExample() {
        guard center.isPractice, let notch, let notice = center.exampleResetNotice() else { return }
        exampleTask?.cancel()
        notch.close()
        exampleTask = Task { [weak self, weak notch] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard let self, let notch, self.notch === notch else { return }
            self.peekReset = notice
            notch.peek(self, for: .seconds(4))
        }
    }

    // MARK: The account menu

    /// The menu keeps the notch open while it's showing.
    public var holdsOpen: Bool { isMenuOpen }

    func toggleMenu() {
        if isMenuOpen { closeMenu() } else { openMenu() }
    }

    func openMenu() {
        guard !isMenuOpen else { return }
        isMenuOpen = true
        focusedAccount = center.selection
        center.accountsMenuOpened()
        notch?.requestKeyFocus?()
        watchClicksAway()
    }

    func closeMenu() {
        guard isMenuOpen else { return }
        isMenuOpen = false
        stopWatchingClicksAway()
        notch?.holdReleased()
    }

    func choose(_ selection: AccountSelection) {
        center.choose(selection)
        closeMenu()
    }

    /// Esc closes the menu. While it's open it takes every key, like a system menu (⌘ shortcuts still go through).
    public func handleKey(_ event: NSEvent) -> Bool {
        guard isMenuOpen else { return false }
        guard !event.modifierFlags.contains(.command) else { return false }
        switch event.keyCode {
        case 53: closeMenu()
        case 125: moveMenuFocus(by: 1)
        case 126: moveMenuFocus(by: -1)
        case 48: moveMenuFocus(by: event.modifierFlags.contains(.shift) ? -1 : 1)
        case 115: focusedAccount = menuChoices.first ?? .all
        case 119: focusedAccount = menuChoices.last ?? .all
        case 36, 76, 49: choose(focusedAccount)
        default: break
        }
        return true
    }

    func focus(_ choice: AccountSelection) { focusedAccount = choice }

    func moveMenuFocus(by amount: Int) {
        let choices = menuChoices
        let index = choices.firstIndex(of: focusedAccount) ?? 0
        focusedAccount = choices[(index + amount + choices.count) % choices.count]
    }

    /// Another window took the keyboard (including PancakeNotch's own window, which the click and app
    /// watchers don't see): the menu closes and stops holding the notch open.
    public func keyFocusLost() {
        closeMenu()
    }

    /// A click elsewhere in the app window closes the menu in a practice notch, the way a click in
    /// another app closes it in the real one.
    public func clickedOutsidePreview() {
        closeMenu()
    }

    /// A click in another app, or switching to another app, closes the menu. Clicks on the notch itself
    /// are the scrim's.
    private func watchClicksAway() {
        guard clickAwayMonitor == nil else { return }
        clickAwayMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeMenu() }
        }
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            MainActor.assumeIsolated { self?.closeMenu() }
        }
    }

    private func stopWatchingClicksAway() {
        if let clickAwayMonitor { NSEvent.removeMonitor(clickAwayMonitor) }
        clickAwayMonitor = nil
        if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
        appSwitchObserver = nil
    }
}
