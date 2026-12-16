import AppKit
import NotchCore
import NowPlayingCore

/// A Now Playing that plays silent pretend songs, for the lesson and the Modules page: every button
/// works, and the user's real music is never touched (ADR-0031).
@MainActor
public final class PracticeNowPlaying {
    public let module: NowPlayingModule
    private var isClosed = false

    public init() {
        let center = NowPlayingCenter.practice()
        module = NowPlayingModule(center: center)
        center.start()
    }

    /// Stops the pretend player. Called when the page goes away; safe to call twice.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        module.onEvent = nil
        module.center.stop()
    }
}

/// Now Playing states for the off-screen snapshot (`PANCAKENOTCH_SNAPSHOT`), on the practice player.
@MainActor
public enum NowPlayingSnapshot {
    /// A module showing a pretend song, set up synchronously so the snapshot draws it straight away.
    public static func module(playing: Bool = true, elapsed: TimeInterval = 74) -> NowPlayingModule {
        let module = NowPlayingModule(center: NowPlayingCenter.practiceSnapshot(playing: playing, elapsed: elapsed))
        module.isSnapshot = true
        return module
    }

    public static func models(layout: NotchLayout) -> [NotchViewModel] {
        var rows: [NotchViewModel] = []
        func row(_ state: NotchState, _ module: NowPlayingModule, setUp: (NotchViewModel) -> Void = { _ in }) {
            let model = NotchViewModel(layout: layout, state: state)
            model.modules = [module]
            setUp(model)
            rows.append(model)
        }
        row(.compact, module(playing: true))
        row(.compact, module(playing: false))
        row(.expanded, module(playing: true))
        row(.expanded, module(playing: false, elapsed: 151))
        // A very long video (hours of three digits): both times must show in full.
        let long = NowPlayingModule(center: NowPlayingCenter.practiceSnapshot(playing: true, elapsed: 360_000 + 11 * 60 + 42,
                                                                              duration: 720_000))
        long.isSnapshot = true
        row(.expanded, long)
        // Nothing playing: a practice center that has been stopped.
        let empty = NowPlayingModule(center: NowPlayingCenter.practiceSnapshot(playing: false, elapsed: 0, empty: true))
        empty.isSnapshot = true
        row(.expanded, empty)
        // An ad: back, forward and the progress bar dimmed, "Ad" on the artwork (then without artwork).
        for artwork in [true, false] {
            let ad = NowPlayingModule(center: NowPlayingCenter.practiceSnapshot(playing: true, elapsed: 9, ad: true, artwork: artwork))
            ad.isSnapshot = true
            row(.expanded, ad)
        }
        // Nothing playing in the real notch: "Resume Music" and "Open Music ▾".
        let nothing = NowPlayingModule(center: NowPlayingCenter.snapshotNothingPlaying(
            lastPlayer: "com.apple.Music", seen: ["com.google.Chrome", "com.spotify.client"]))
        nothing.isSnapshot = true
        row(.expanded, nothing)
        // A peek strip under the compact notch.
        row(.compact, module(playing: true)) { model in
            model.layout.isPeeking = true
            model.peekForSnapshot(model.modules[0])
        }
        // A long title that overflows: marquee fade normally, static tail truncation under Reduce Motion.
        let longTitle = "Everything Has Changed (feat. Ed Sheeran) (Taylor's Version)"
        let longTrack = NowPlayingModule(center: NowPlayingCenter.practiceSnapshot(playing: true, elapsed: 74, title: longTitle))
        longTrack.isSnapshot = true
        row(.expanded, longTrack)
        let reducedDefaults = UserDefaults(suiteName: "io.github.sickpancake.PancakeNotch.snapshots.reduceMotion") ?? UserDefaults()
        let reducedMotion = MotionSettings(defaults: reducedDefaults, readMacSetting: { true }, macChanges: nil)
        let reducedModel = NotchViewModel(layout: layout, state: .expanded, motion: reducedMotion)
        reducedModel.modules = [longTrack]
        rows.append(reducedModel)
        return rows
    }
}
