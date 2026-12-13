import BackgroundTasks
import Foundation
import UIKit

@MainActor
final class BackgroundExecutionManager {
    static let shared = BackgroundExecutionManager()

    private let taskIdentifier = "dev.grey.greypy.python-run"
    private var hasRegisteredContinuedTask = false
    private var continuedTask: BGTask?
    private var fallbackTask: UIBackgroundTaskIdentifier = .invalid
    private var sessionStartedAt: Date?
    private var progressTimer: Timer?
    private var stopWork: (() -> Void)?
    private var didEndSession = true
    private var didRequestStopAtLimit = false

    private init() {}

    /// Register the continued-processing launch handler during app startup,
    /// before the user can submit a run request.
    func registerAtLaunch() {
        if #available(iOS 26.0, *) {
            _ = registerContinuedTask()
        }
    }

    /// Call directly from the user's Run-button action while the app is foregrounded.
    func begin(fileName: String, onExpiration: @escaping () -> Void) -> String {
        sessionStartedAt = Date()
        stopWork = onExpiration
        didEndSession = false
        didRequestStopAtLimit = false

        // Keep a short UIKit background assertion as a bridge while iOS
        // launches the continued-processing task. It is not a 60-minute grant.
        beginFallbackTask()

        if #available(iOS 26.0, *), registerContinuedTask() {
            let request = BGContinuedProcessingTaskRequest(
                identifier: taskIdentifier,
                title: "GreyPy Python",
                subtitle: "Starting \(fileName)"
            )
            // Do not queue a job that may begin after the user expects it to run.
            request.strategy = .fail

            do {
                try BGTaskScheduler.shared.submit(request)
                return "iOS continued processing requested · waiting for system start"
            } catch {
                // Keep the short UIKit assertion as a best-effort fallback.
            }
        }

        if fallbackTask == .invalid {
            return "Background continuation unavailable · keep GreyPy open"
        }
        return "Temporary background time requested · iOS may suspend the app"
    }

    @available(iOS 26.0, *)
    private func registerContinuedTask() -> Bool {
        guard !hasRegisteredContinuedTask else { return true }

        let registered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let continuedTask = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                self?.receive(continuedTask)
            }
        }

        hasRegisteredContinuedTask = registered
        return registered
    }

    @available(iOS 26.0, *)
    private func receive(_ task: BGContinuedProcessingTask) {
        guard !didEndSession else {
            task.setTaskCompleted(success: false)
            return
        }

        continuedTask = task
        endFallbackTask()
        task.progress.totalUnitCount = 3600
        task.progress.completedUnitCount = 0
        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                self?.expireSession()
            }
        }

        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateProgress()
            }
        }
        updateProgress()
    }

    @available(iOS 26.0, *)
    private func updateProgress() {
        guard
            let startedAt = sessionStartedAt,
            let task = continuedTask as? BGContinuedProcessingTask,
            !didEndSession
        else { return }

        let elapsed = max(0, Int(Date().timeIntervalSince(startedAt)))
        let elapsedSeconds = min(3600, elapsed)
        task.progress.completedUnitCount = Int64(elapsedSeconds)
        task.updateTitle(
            "GreyPy Python",
            subtitle: String(format: "Running · %02d:%02d / 60:00", elapsed / 60, elapsed % 60)
        )

        // This is a finite one-hour session, not an unlimited background process.
        // Request cancellation once at the limit; the Python trace hook performs the stop.
        if elapsed >= 60 * 60, !didRequestStopAtLimit {
            didRequestStopAtLimit = true
            stopWork?()
        }
    }

    func endSession(success: Bool) {
        guard !didEndSession else { return }
        didEndSession = true
        progressTimer?.invalidate()
        progressTimer = nil
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)

        if let task = continuedTask {
            task.expirationHandler = nil
            task.setTaskCompleted(success: success)
            continuedTask = nil
        }

        if fallbackTask != .invalid {
            UIApplication.shared.endBackgroundTask(fallbackTask)
            fallbackTask = .invalid
        }

        stopWork = nil
        sessionStartedAt = nil
        didRequestStopAtLimit = false
    }

    private func beginFallbackTask() {
        guard fallbackTask == .invalid else { return }
        fallbackTask = UIApplication.shared.beginBackgroundTask(withName: "GreyPy Python") { [weak self] in
            Task { @MainActor in
                self?.expireSession()
            }
        }
    }

    private func endFallbackTask() {
        guard fallbackTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(fallbackTask)
        fallbackTask = .invalid
    }

    private func expireSession() {
        guard !didEndSession else { return }
        didEndSession = true
        progressTimer?.invalidate()
        progressTimer = nil
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)

        // Ask the Python trace hook to stop and release the system task promptly.
        stopWork?()

        if let task = continuedTask {
            task.expirationHandler = nil
            task.setTaskCompleted(success: false)
            continuedTask = nil
        }

        if fallbackTask != .invalid {
            UIApplication.shared.endBackgroundTask(fallbackTask)
            fallbackTask = .invalid
        }

        stopWork = nil
        sessionStartedAt = nil
    }
}
