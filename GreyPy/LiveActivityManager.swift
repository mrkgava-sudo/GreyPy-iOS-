import ActivityKit
import Foundation
import Combine

@MainActor
final class LiveActivityManager: ObservableObject {
    @Published private(set) var isAvailable = ActivityAuthorizationInfo().areActivitiesEnabled
    private var activity: Activity<GreyPyRunAttributes>?

    func start(fileName: String) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard Activity<GreyPyRunAttributes>.activities.isEmpty else {
            activity = Activity<GreyPyRunAttributes>.activities.first
            await update(status: "Running", fileName: fileName, elapsed: "00:00")
            return
        }

        let attributes = GreyPyRunAttributes(sessionName: "Python session")
        let state = GreyPyRunAttributes.ContentState(
            status: "Running",
            fileName: fileName,
            elapsedLabel: "00:00",
            startedAt: Date()
        )

        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
        } catch {
            activity = nil
        }
    }

    func update(status: String, fileName: String, elapsed: String) async {
        guard let activity = activity ?? Activity<GreyPyRunAttributes>.activities.first else { return }
        let state = GreyPyRunAttributes.ContentState(
            status: status,
            fileName: fileName,
            elapsedLabel: elapsed,
            startedAt: Date()
        )
        await activity.update(ActivityContent(state: state, staleDate: nil))
    }

    func finish(fileName: String, elapsed: String, success: Bool) async {
        guard let activity = activity ?? Activity<GreyPyRunAttributes>.activities.first else { return }
        let state = GreyPyRunAttributes.ContentState(
            status: success ? "Finished" : "Stopped",
            fileName: fileName,
            elapsedLabel: elapsed,
            startedAt: Date()
        )
        await activity.end(
            ActivityContent(state: state, staleDate: nil),
            dismissalPolicy: .after(Date().addingTimeInterval(5))
        )
        self.activity = nil
    }
}
