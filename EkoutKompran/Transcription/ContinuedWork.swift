import BackgroundTasks
import Foundation
import UIKit

/// Lets the precise transcription keep going when the screen locks or another app opens
/// (iOS 26 continued processing, with a progress indicator from the system).
@MainActor
final class ContinuedWork {
    private var active = false
    private var title = ""
    private var subtitle = "En cours…"
    private var fraction = 0.0
    private var onExpire: (() -> Void)?
    private var task: BGContinuedProcessingTask?
    private var identifier: String?
    private var fallback: UIBackgroundTaskIdentifier = .invalid
    private var observers: [NSObjectProtocol] = []
    private var lastPush = Date.distantPast

    func begin(title: String, onExpire: @escaping () -> Void) {
        if active { return }
        active = true
        self.title = title
        self.onExpire = onExpire
        fraction = 0
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.enterBackground() }
        })
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.finishBackgroundWork(success: true) }
        })
        if UIApplication.shared.applicationState != .active {
            enterBackground()
        }
    }

    func update(subtitle: String, fraction: Double) {
        self.subtitle = subtitle
        self.fraction = fraction
        guard Date().timeIntervalSince(lastPush) > 0.5 else { return }
        push()
    }

    func end(success: Bool) {
        guard active else { return }
        active = false
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        finishBackgroundWork(success: success)
        onExpire = nil
    }

    private func enterBackground() {
        guard active, identifier == nil else { return }
        if fallback == .invalid {
            fallback = UIApplication.shared.beginBackgroundTask(withName: "precise-transcription") { [weak self] in
                Task { @MainActor in self?.endFallback() }
            }
        }
        let id = "ekoutkompran.precise." + UUID().uuidString
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            Task { @MainActor in self?.adopt(task) }
        }
        guard registered else { return }
        identifier = id
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            identifier = nil
        }
    }

    private func adopt(_ task: BGTask) {
        guard active, let continued = task as? BGContinuedProcessingTask else {
            task.setTaskCompleted(success: false)
            return
        }
        self.task = continued
        continued.expirationHandler = { [weak self] in
            Task { @MainActor in
                self?.onExpire?()
                self?.finishBackgroundWork(success: false)
            }
        }
        push()
        endFallback()
    }

    private func push() {
        lastPush = Date()
        guard let task else { return }
        task.updateTitle(title, subtitle: subtitle)
        task.progress.totalUnitCount = 1000
        task.progress.completedUnitCount = Int64(fraction * 1000)
    }

    private func finishBackgroundWork(success: Bool) {
        if let task {
            task.setTaskCompleted(success: success)
            self.task = nil
        }
        if let identifier {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            self.identifier = nil
        }
        endFallback()
    }

    private func endFallback() {
        guard fallback != .invalid else { return }
        UIApplication.shared.endBackgroundTask(fallback)
        fallback = .invalid
    }
}
