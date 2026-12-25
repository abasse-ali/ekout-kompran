import AVFoundation
import Foundation

/// A silent sound, mixed with the others: an app that plays sound is not suspended by iOS when it
/// leaves the screen. Used only while a job is running out of sight. Never during a recording: the
/// microphone keeps the app running, and must not lose the audio session.
@MainActor
final class SilentSound {
    static let shared = SilentSound()

    /// Set by the recorder (the category of the audio session says "record" long after it stopped).
    var microphoneInUse = false {
        didSet {
            if microphoneInUse { player?.stop() } else { play() }
        }
    }

    private var holders: Set<String> = []
    private var player: AVAudioPlayer?
    private var watch: Task<Void, Never>?

    func hold(_ name: String) {
        holders.insert(name)
        play()
        guard watch == nil else { return }
        // Cut by a call or another app's sound: played again as soon as iOS allows it.
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                self?.play()
            }
        }
    }

    func release(_ name: String) {
        guard holders.remove(name) != nil, holders.isEmpty else { return }
        watch?.cancel()
        watch = nil
        player?.stop()
    }

    private func play() {
        guard !holders.isEmpty, !microphoneInUse, player?.isPlaying != true else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        if player == nil {
            player = try? AVAudioPlayer(data: SilentSound.second)
            player?.numberOfLoops = -1
            player?.volume = 0.01
        }
        player?.play()
        Lab.log("son silencieux : \(player?.isPlaying == true)")
    }

    /// One second of silence (8 kHz, 16-bit mono WAV).
    private static let second: Data = {
        let samples = 8_000
        var data = Data("RIFF".utf8)
        data.append(WavWriter.le32(UInt32(36 + samples * 2)))
        data.append(Data("WAVEfmt ".utf8))
        data.append(WavWriter.le32(16))
        data.append(WavWriter.le16(1))
        data.append(WavWriter.le16(1))
        data.append(WavWriter.le32(8_000))
        data.append(WavWriter.le32(16_000))
        data.append(WavWriter.le16(2))
        data.append(WavWriter.le16(16))
        data.append(Data("data".utf8))
        data.append(WavWriter.le32(UInt32(samples * 2)))
        data.append(Data(count: samples * 2))
        return data
    }()
}
