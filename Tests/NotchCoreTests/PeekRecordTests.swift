import Foundation
import Testing
@testable import NotchCore

struct PeekRecordTests {
    @Test func timeAgoUsesWholeUnits() {
        let now = Date(timeIntervalSince1970: 1_794_390_060)
        func ago(_ seconds: TimeInterval) -> String {
            PeekRecord(moduleID: "timer", text: "Done", endedAt: now.addingTimeInterval(-seconds)).timeAgo(now: now)
        }
        #expect(ago(30) == "30s ago")
        #expect(ago(12 * 60) == "12m ago")
        #expect(ago(72 * 60) == "1h 12m ago")
        #expect(ago(2 * 86_400) == "2d ago")
    }
}
