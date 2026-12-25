import Foundation
public enum AsrModelVersion: Sendable { case ultra, redux }
public struct ASRConfig: Sendable { public static let `default` = ASRConfig() }
public struct TokenTiming: Sendable {}
public struct WordTiming: Sendable { public let word: String; public let startTime: Double; public let endTime: Double }
public func buildWordTimings(from: [TokenTiming]) -> [WordTiming] { [] }
public struct ASRResult: Sendable { public let text: String; public let duration: Double; public let tokenTimings: [TokenTiming]? }
public struct TdtDecoderState: Sendable { public static func make(decoderLayers: Int) -> TdtDecoderState { TdtDecoderState() } }
public struct DownloadProgress: Sendable {
    public enum Phase: Sendable { case listing; case downloading(completedFiles: Int, totalFiles: Int); case compiling(modelName: String) }
    public let phase: Phase; public let fractionCompleted: Double
}
public struct AsrModels: Sendable {
    public static func downloadAndLoad(version: AsrModelVersion, progressHandler: (@Sendable (DownloadProgress) -> Void)? = nil) async throws -> AsrModels { AsrModels() }
}
public actor AsrManager {
    public init(config: ASRConfig = .default) {}
    public func loadModels(_ models: AsrModels) async throws {}
    public var decoderLayerCount: Int { 1 }
    public var transcriptionProgressStream: AsyncThrowingStream<Double, Error> { AsyncThrowingStream { $0.finish() } }
    public func transcribe(_ url: URL, decoderState: inout TdtDecoderState) async throws -> ASRResult { throw CancellationError() }
}
public struct OfflineDiarizerConfig: Sendable { public static let `default` = OfflineDiarizerConfig() }
public struct DiarizationSegment: Sendable { public let speakerId: String; public let startTimeSeconds: Float; public let endTimeSeconds: Float }
public struct DiarizationResult: Sendable { public let segments: [DiarizationSegment] }
public final class OfflineDiarizerManager: @unchecked Sendable {
    public init(config: OfflineDiarizerConfig = .default) {}
    public func prepareModels() async throws {}
    public func process(_ url: URL, progressCallback: ((Int, Int) -> Void)? = nil) async throws -> DiarizationResult { throw CancellationError() }
}
