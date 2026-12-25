import AVFoundation
import Foundation
import Observation

/// Plays back a recording, to check a passage by tapping its time stamp.
@MainActor
@Observable
final class AudioPlayerModel {
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var isAvailable = false
    var rate: Float = 1 {
        didSet { player?.rate = rate }
    }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    /// `goingOn`: the same recording in another file (its sound was made lighter), heard from where it was.
    func load(_ url: URL, goingOn: Bool = false) {
        if self.url == url, player != nil { return }
        let (place, wasPlaying) = (currentTime, isPlaying)
        stop()
        self.url = url
        guard FileManager.default.fileExists(atPath: url.path),
              let newPlayer = try? AVAudioPlayer(contentsOf: url)
        else {
            isAvailable = false
            duration = 0
            return
        }
        newPlayer.enableRate = true
        newPlayer.prepareToPlay()
        player = newPlayer
        duration = newPlayer.duration
        currentTime = 0
        isAvailable = true
        if goingOn, place > 0 { seek(to: place, play: wasPlaying) }
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard let player else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        player.rate = rate
        player.play()
        isPlaying = true
        startTicker()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        ticker?.cancel()
        ticker = nil
    }

    func seek(to time: Double, play shouldPlay: Bool = true) {
        guard let player else { return }
        player.currentTime = min(max(0, time), duration)
        currentTime = player.currentTime
        if shouldPlay { play() }
    }

    func skip(_ delta: Double) {
        seek(to: currentTime + delta, play: isPlaying)
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        player?.stop()
        player = nil
        url = nil
        isPlaying = false
        currentTime = 0
        isAvailable = false
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                if !player.isPlaying {
                    self.isPlaying = false
                    return
                }
            }
        }
    }
}
