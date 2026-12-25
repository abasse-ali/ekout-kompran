import AVFoundation
import Foundation

/// Writes 16 kHz mono 16-bit PCM straight to a WAV file.
/// The header is refreshed every few seconds, and `repair(at:)` fixes it after a crash,
/// so the audio recorded so far is never lost.
final class WavWriter: @unchecked Sendable {
    static let sampleRate: Double = 16_000
    static let bytesPerSecond: Double = sampleRate * 2

    private let handle: FileHandle
    private let lock = NSLock()
    private var samples: Int64 = 0
    private var lastHeaderSamples: Int64 = 0
    private var closed = false
    private var refused = false

    init(url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: WavWriter.header(dataBytes: 0)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    var samplesWritten: Int64 { lock.withLock { samples } }
    var seconds: Double { Double(samplesWritten) / WavWriter.sampleRate }
    /// The last sound could not be written (storage full); false again as soon as writing works.
    var isRefused: Bool { lock.withLock { refused } }

    /// Appends 16 kHz mono float samples. Returns the sample position of the first one.
    @discardableResult
    func append(_ buffer: AVAudioPCMBuffer) -> Int64 {
        let count = Int(buffer.frameLength)
        guard count > 0, let channel = buffer.floatChannelData?[0] else { return samplesWritten }
        var data = Data(count: count * 2)
        data.withUnsafeMutableBytes { raw in
            let out = raw.bindMemory(to: Int16.self)
            for i in 0..<count {
                let value = channel[i]
                let clamped: Float = value.isNaN ? 0 : Swift.max(-1, Swift.min(1, value))
                out[i] = Int16(clamped * 32767).littleEndian
            }
        }
        return write(data, samples: count)
    }

    /// Appends samples that are already 16 kHz mono 16-bit little-endian PCM (imports).
    @discardableResult
    func appendPCM16(_ data: Data) -> Int64 {
        let count = data.count / 2
        guard count > 0 else { return samplesWritten }
        return write(data.prefix(count * 2), samples: count)
    }

    private func write(_ data: Data, samples count: Int) -> Int64 {
        lock.withLock {
            let position = samples
            guard !closed else { return position }
            do {
                try handle.write(contentsOf: data)
                refused = false
            } catch {
                // A part may have been written: cut there, or every later sample would be shifted.
                refused = true
                let end = UInt64(44 + samples * 2)
                try? handle.truncate(atOffset: end)
                try? handle.seek(toOffset: end)
                return position
            }
            samples += Int64(count)
            if samples - lastHeaderSamples >= Int64(WavWriter.sampleRate * 5) {
                patchHeaderLocked()
                lastHeaderSamples = samples
            }
            return position
        }
    }

    func close() {
        lock.withLock {
            guard !closed else { return }
            patchHeaderLocked()
            try? handle.synchronize()
            try? handle.close()
            closed = true
        }
    }

    private func patchHeaderLocked() {
        let dataBytes = samples * 2
        do {
            let end = try handle.offset()
            try handle.seek(toOffset: 4)
            try handle.write(contentsOf: WavWriter.le32(UInt32(clamping: dataBytes + 36)))
            try handle.seek(toOffset: 40)
            try handle.write(contentsOf: WavWriter.le32(UInt32(clamping: dataBytes)))
            try handle.seek(toOffset: end)
        } catch {}
    }

    // MARK: Helpers

    static func header(dataBytes: UInt32) -> Data {
        var d = Data()
        d.append(contentsOf: Array("RIFF".utf8))
        d.append(le32(UInt32(clamping: Int64(dataBytes) + 36)))
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8))
        d.append(le32(16))          // fmt chunk size
        d.append(le16(1))           // PCM
        d.append(le16(1))           // mono
        d.append(le32(16_000))      // sample rate
        d.append(le32(32_000))      // byte rate
        d.append(le16(2))           // block align
        d.append(le16(16))          // bits per sample
        d.append(contentsOf: Array("data".utf8))
        d.append(le32(dataBytes))
        return d
    }

    static func le32(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    static func le16(_ value: UInt16) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    /// Fixes the header of a WAV file whose writing was cut short. Returns its duration in seconds.
    @discardableResult
    static func repair(at url: URL) -> Double {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else { return 0 }
        let total = size.int64Value
        guard total >= 44 else { return 0 }
        let dataBytes = (total - 44) & ~Int64(1)
        if let handle = try? FileHandle(forWritingTo: url) {
            try? handle.seek(toOffset: 4)
            try? handle.write(contentsOf: le32(UInt32(clamping: dataBytes + 36)))
            try? handle.seek(toOffset: 40)
            try? handle.write(contentsOf: le32(UInt32(clamping: dataBytes)))
            try? handle.close()
        }
        return Double(dataBytes / 2) / sampleRate
    }
}

/// Feeds one buffer through a converter that keeps its state between calls (audio arriving buffer by buffer).
private final class FedFlag: @unchecked Sendable {
    var done = false
}

extension AVAudioConverter {
    func convertOnce(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        let fed = FedFlag()
        var error: NSError?
        let status = convert(to: output, error: &error) { _, inputStatus in
            if fed.done {
                inputStatus.pointee = .noDataNow
                return nil
            }
            fed.done = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, output.frameLength > 0 else { return nil }
        return output
    }
}
