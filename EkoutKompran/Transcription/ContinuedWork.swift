import BackgroundTasks
import Foundation
import UIKit

/// Lets a long job (precise transcription, AI writing) go on when the screen locks or another app
/// opens: iOS 26 continued processing, with its progress shown by the system. Until iOS grants it,
/// or when it refuses, a silent sound keeps the app running.
@MainActor
final class ContinuedWork {
    private let name: String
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

    init(name: String) {
        self.name = name
    }

    /// `onExpire`: iOS (or the user, from the system's progress) ends the job.
    func begin(title: String, onExpire: @escaping () -> Void = {}) {
        if active { return }
        active = true
        self.title = title
        self.onExpire = onExpire
        fraction = 0
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.leave()
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.stayAwake()
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.finishBackgroundWork(success: true)
            }
        })
        switch UIApplication.shared.applicationState {
        case .active: break
        case .background:
            leave()
            stayAwake()
        default: leave()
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

    /// The app is about to leave the screen: the request must be made while it is still there.
    private func leave() {
        guard active, identifier == nil else { return }
        if fallback == .invalid {
            fallback = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.endFallback()
                }
            }
        }
        // iOS only accepts an identifier that starts with the app's own (which changes when the app
        // is signed again), under a "….*" declared in Info.plist.
        let id = "\(Bundle.main.bundleIdentifier ?? "com.ekoutkompran.app").\(name).\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                if let self { self.adopt(task) } else { task.setTaskCompleted(success: false) }
            }
        }
        Lab.log("register \(id) : \(registered)")
        guard registered else { return }
        identifier = id
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            Lab.log("submit : accepté")
        } catch {
            Lab.log("submit : \(error)")
            identifier = nil
        }
    }

    /// Out of sight without the system's agreement yet.
    private func stayAwake() {
        Lab.log("hors de l'écran, tâche accordée : \(task != nil)")
        guard active, task == nil else { return }
        SilentSound.shared.hold(name)
    }

    private func adopt(_ task: BGTask) {
        guard active, let continued = task as? BGContinuedProcessingTask else {
            task.setTaskCompleted(success: false)
            return
        }
        self.task = continued
        Lab.log("tâche accordée par iOS")
        continued.expirationHandler = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.onExpire?()
                    self.finishBackgroundWork(success: false)
                }
            }
        }
        push()
        endFallback()
        SilentSound.shared.release(name)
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
        SilentSound.shared.release(name)
        endFallback()
    }

    private func endFallback() {
        guard fallback != .invalid else { return }
        UIApplication.shared.endBackgroundTask(fallback)
        fallback = .invalid
    }
}
