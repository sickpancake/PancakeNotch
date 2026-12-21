import AgentsCore
import NotchCore
import SwiftUI

public extension StatusColors {
    /// Working blue, needs you orange, done green, stopped gray, error red.
    static func color(for status: AgentStatus) -> Color {
        switch status {
        case .working: blue
        case .needsYou: orange
        case .done: green
        case .stopped: gray
        case .failed: red
        }
    }
}
