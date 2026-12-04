import ActivityKit
import Foundation

struct GreyPyRunAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var status: String
        var fileName: String
        var elapsedLabel: String
        var startedAt: Date
        var endsAt: Date
    }

    var sessionName: String
}
