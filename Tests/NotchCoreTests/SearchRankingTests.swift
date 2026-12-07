import Testing
@testable import NotchCore

struct SearchRankingTests {
    let ranking = SearchRanking(documents: [
        .init(id: "nowPlaying", title: "Now Playing", keywords: ["music", "song", "Spotify", "Apple Music"]),
        .init(id: "shelf", title: "Shelf", keywords: ["files", "clipboard", "AirDrop"]),
        .init(id: "aiUsage", title: "AI Usage", keywords: ["tokens", "limits"]),
        .init(id: "timer", title: "Timer", keywords: ["countdown", "alarm", "time"]),
        .init(id: "keepAwake", title: "Keep Awake", keywords: ["sleep", "caffeinate", "battery"]),
        .init(id: "login", title: "Launch at login", context: ["General", "Start PancakeNotch automatically when you log in."]),
        .init(id: "notch", title: "Open and close the notch", keywords: ["shortcut"], context: ["Keyboard"]),
        .init(id: "lowBattery", title: "Stop at low battery", context: ["Keep Awake"]),
        .init(id: "motion", title: "Reduce motion", context: ["General"])
    ], synonyms: [["shortcut", "hotkey", "keybinding"], ["startup", "login", "launch", "boot"]],
       stopWords: ["how", "do", "i", "the", "a", "to", "my"])

    @Test func titleOutranksKeywordsAndContext() {
        let ranking = SearchRanking(documents: [
            .init(id: "context", title: "Settings", context: ["music"]),
            .init(id: "keyword", title: "Now Playing", keywords: ["music"], context: ["music"]),
            .init(id: "title", title: "Apple Music", keywords: ["music"])
        ])
        let hits = ranking.search("music")
        #expect(hits.map(\.id) == ["title", "keyword", "context"])
        #expect(hits.map(\.score) == [1.0, 0.7, 0.4])
    }

    @Test func exactOutranksPrefixAndTypoInTheSameField() {
        let ranking = SearchRanking(documents: [
            .init(id: "typo", title: "Show the countdow"),
            .init(id: "prefix", title: "Timer countdowns"),
            .init(id: "exact", title: "Set countdown")
        ])
        let hits = ranking.search("countdown")
        #expect(hits.map(\.id) == ["exact", "prefix", "typo"])
        #expect(hits.map(\.score) == [1.0, 0.85, 0.6])
    }

    @Test(arguments: ["t", "ti", "tim", "time", "timer"])
    func timerStaysFindableAsYouType(_ query: String) {
        let hits = ranking.search(query)
        #expect(hits.contains { $0.id == "timer" })
        if query == "timer" { #expect(hits.first?.id == "timer") }
    }

    @Test func shortWholeWordsRankExactMatchesFirst() {
        #expect(ranking.search("ai").map(\.id) == ["aiUsage", "shelf"])
        #expect(ranking.search("mu").map(\.id) == ["nowPlaying"])
        #expect(ranking.search("air").map(\.id) == ["shelf"])
    }

    @Test func toleratesTyposWithTheSameFirstLetter() {
        #expect(ranking.search("batery").map(\.id) == ["lowBattery", "keepAwake"])
        #expect(ranking.search("shelff").map(\.id) == ["shelf"])
        #expect(ranking.search("spotfy").map(\.id) == ["nowPlaying"])
        #expect(ranking.search("tmier").map(\.id) == ["timer"])
        #expect(ranking.search("xhelf").isEmpty)
        #expect(ranking.search("tmr").isEmpty)
    }

    @Test func typosCanMatchAnUnfinishedWord() {
        #expect(ranking.search("spotf").map(\.id) == ["nowPlaying"])

        let ranking = SearchRanking(documents: [
            .init(id: "whole", title: "Spell axxbcdefgh"),
            .init(id: "longer", title: "Spell axxbcdefghij"),
            .init(id: "shorter", title: "Spell abcdef")
        ])
        #expect(ranking.search("abcdefgh").map(\.id) == ["whole", "shorter"])
        #expect(ranking.search("abcdefg").map(\.id) == ["shorter"])
    }

    @Test func synonymsMatchWholeWordsAndLongPrefixes() {
        #expect(ranking.search("hotkey").map(\.id) == ["notch"])
        #expect(ranking.search("hotk").map(\.id) == ["notch"])
        #expect(ranking.search("hot").isEmpty)
        #expect(ranking.search("hotkye").isEmpty)
        #expect(ranking.search("startup").map(\.id) == ["login"])

        let ranking = SearchRanking(documents: [
            .init(id: "prefix", title: "Manage shortcuts"),
            .init(id: "synonym", title: "Set shortcut"),
            .init(id: "direct", title: "Set hotkey")
        ], synonyms: [["SHÓRTCUT", "ＨＯＴＫＥＹ"]])
        #expect(ranking.search("hotkey").map(\.id) == ["direct", "synonym", "prefix"])
        #expect(ranking.search("hotkey").map(\.score) == [1.0, 0.8, 0.68])
    }

    @Test func synonymEndingsStayShort() {
        let ranking = SearchRanking(documents: [
            .init(id: "trackpad", title: "Tap the trackpad"),
            .init(id: "tracks", title: "Skip tracks")
        ], synonyms: [["music", "track"]])
        #expect(ranking.search("music").map(\.id) == ["tracks"])
    }

    @Test func aliasesCountLikeTheTitle() {
        let ranking = SearchRanking(documents: [
            .init(id: "help", title: "Music doesn't show"),
            .init(id: "module", title: "Now Playing", aliases: ["music", "music player"], keywords: ["song"])
        ])
        #expect(ranking.search("music").map(\.id) == ["module", "help"])
        #expect(ranking.search("music pl").first?.id == "module")
        #expect(ranking.search("now").first?.id == "module")
    }

    @Test func thePhraseAsTypedBeatsItWithoutLittleWords() {
        let ranking = SearchRanking(documents: [
            .init(id: "module", title: "Shelf"),
            .init(id: "help", title: "The Shelf"),
            .init(id: "longer", title: "Show it beside the notch"),
            .init(id: "exact", title: "Beside the notch")
        ], stopWords: ["the"])
        #expect(ranking.search("the shelf").map(\.id) == ["help", "module"])
        #expect(ranking.search("shelf").map(\.id) == ["module", "help"])
        #expect(ranking.search("beside the notch").first?.id == "exact")
    }

    @Test func ignoresStopWordsWhenThereAreOtherWords() {
        #expect(ranking.search("the shortcut") == ranking.search("shortcut"))
        #expect(ranking.search("how do i change the shortcut").isEmpty)
        #expect(ranking.search("the").map(\.id) == ["notch"])
    }

    @Test func everyTypedWordMustMatch() {
        #expect(ranking.search("music battery").isEmpty)
        #expect(ranking.search("now pl").first?.id == "nowPlaying")
        #expect(ranking.search("apple mu").map(\.id) == ["nowPlaying"])
    }

    @Test func normalizesTextAndRewardsTheTitlePhrase() {
        #expect(ranking.search("ＮÓＷ PLAYING").map(\.id) == ["nowPlaying"])
        let ranking = SearchRanking(documents: [
            .init(id: "scattered", title: "Now show what is playing"),
            .init(id: "prefix", title: "Now Playing settings"),
            .init(id: "exact", title: "Now Playing")
        ])
        let hits = ranking.search("now playing")
        #expect(hits.map(\.id) == ["exact", "prefix", "scattered"])
        #expect(hits.map(\.score) == [3.0, 2.5, 2.0])
    }

    @Test(arguments: ["", "  \n\t", "…--!?"])
    func emptyQueriesFindNothing(_ query: String) {
        #expect(ranking.search(query).isEmpty)
    }

    @Test func tiesKeepDocumentOrder() {
        let ranking = SearchRanking(documents: [
            .init(id: "z", title: "Sound", context: ["controls"]),
            .init(id: "a", title: "Controls", context: ["sound"])
        ])
        #expect(ranking.search("sound controls").map(\.id) == ["z", "a"])
    }

    @Test func editDistanceAllowsAdjacentTranspositions() {
        #expect(SearchRanking.editDistance("", "abc") == 3)
        #expect(SearchRanking.editDistance("abc", "") == 3)
        #expect(SearchRanking.editDistance("teh", "the") == 1)
        #expect(SearchRanking.editDistance("kitten", "sitting") == 3)
        #expect(SearchRanking.editDistance("same", "same") == 0)
        #expect(SearchRanking.editDistance("CA", "ABC") == 3)
    }
}
