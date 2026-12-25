import AVFoundation
import Foundation
import UIKit

/// Microphone capture. Every buffer is converted to 16 kHz mono float and handed to `onBuffer`
/// (on the audio tap thread). Survives interruptions (calls, Siri), route changes (headphones)
/// and media-service resets, and keeps recording with the screen locked.
final class AudioRecorder: @unchecked Sendable {
    enum RecorderError: LocalizedError {
        case noInput
        var errorDescription: String? { "Aucun micro disponible." }
    }

    let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    /// Called on the audio thread with 16 kHz mono float buffers.
    var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    /// true when an interruption begins, false when recording resumes.
    var onInterruption: (@Sendable (Bool) -> Void)?

    private var engine = AVAudioEngine()
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var observers: [NSObjectProtocol] = []
    private var running = false
    private var paused = false
    private var currentLevel: Float = 0
    /// When the microphone last gave something, and when that was not total silence (system uptime).
    private var lastBuffer = 0.0
    private var lastSound = 0.0

    var level: Float { lock.withLock { currentLevel } }
    var isPaused: Bool { paused }
    /// Seconds since the microphone gave anything at all.
    var secondsWithoutBuffer: Double { lock.withLock { ProcessInfo.processInfo.systemUptime - lastBuffer } }
    /// Seconds of total silence, all zeros: a microphone held or muted, never a quiet room.
    var secondsOfDeadSilence: Double { lock.withLock { ProcessInfo.processInfo.systemUptime - lastSound } }

    func start() throws {
        try configureSession()
        try startEngine()
        running = true
        paused = false
        heard()
        observe()
    }

    /// The clocks of the watch start now.
    private func heard() {
        lock.withLock {
            lastBuffer = ProcessInfo.processInfo.systemUptime
            lastSound = lastBuffer
        }
    }

    func pause() {
        paused = true
        engine.pause()
    }

    func resume() throws {
        paused = false
        heard()
        try AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning {
            try engine.start()
        }
    }

    /// The microphone gives nothing any more and iOS did not say when it comes back (after some calls
    /// it never does): taken back. Refused, and harmless, while a call is still going on.
    func revive() {
        guard running, !paused else { return }
        do {
            try configureSession()
        } catch {
            return
        }
        // The engine is made again: one that stopped giving sound may still say it is running.
        restartEngine(rebuild: true)
        if engine.isRunning { onInterruption?(false) }
    }

    func stop() {
        running = false
        paused = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        lock.withLock { currentLevel = 0 }
    }

    // MARK: Engine

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default, options: [])
        try session.setActive(true)
    }

    private func startEngine() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noInput }
        let newConverter = AVAudioConverter(from: format, to: outputFormat)
        newConverter?.downmix = true
        lock.withLock { converter = newConverter }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            self?.handle(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        guard let converter = lock.withLock({ converter }),
              let output = converter.convertOnce(buffer, to: outputFormat)
        else { return }
        if let channel = output.floatChannelData?[0] {
            let count = Int(output.frameLength)
            var sum: Float = 0
            for i in 0..<count { sum += channel[i] * channel[i] }
            let rms = (sum / Float(Swift.max(count, 1))).squareRoot()
            let db = 20 * log10(Swift.max(rms, 0.000_000_1))
            let normalized = Swift.max(0, Swift.min(1, (db + 55) / 50))
            let now = ProcessInfo.processInfo.systemUptime
            lock.withLock {
                currentLevel = normalized
                lastBuffer = now
                if sum > 0 { lastSound = now }
            }
        }
        onBuffer?(output)
    }

    private func restartEngine(rebuild: Bool) {
        guard running, !paused else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if rebuild {
            engine = AVAudioEngine()
            try? configureSession()
        }
        do {
            try startEngine()
        } catch {
            onInterruption?(true)
        }
    }

    // MARK: Notifications

    private func observe() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }
            switch type {
            case .began:
                self.onInterruption?(true)
            case .ended:
                self.resumeAfterInterruption()
            @unknown default:
                break
            }
        })
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.restartEngine(rebuild: false)
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.restartEngine(rebuild: true)
        })
        // Something else in the app changed the audio session (e.g. a player): take the microphone back.
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.running, !self.paused else { return }
            if AVAudioSession.sharedInstance().category != .record {
                try? self.configureSession()
                self.restartEngine(rebuild: false)
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.running, !self.paused, !self.engine.isRunning else { return }
            self.resumeAfterInterruption()
        })
    }

    private func resumeAfterInterruption() {
        guard running else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !paused {
            if !engine.isRunning {
                do {
                    try engine.start()
                } catch {
                    restartEngine(rebuild: false)
                }
            }
        }
        onInterruption?(!engine.isRunning && !paused)
    }
}
