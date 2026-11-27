import XCTest
import AVFoundation
import UtterLeafCore
@testable import UtterLeaf

/// Live check (opt-in): audio captured while the WebSocket connects is queued and then sent at 2x real
/// time. Uses a synthetic speech fixture; run with UTTERLEAF_LIVE_ASR=1.
final class LiveStreamPacingTests: XCTestCase {
    @MainActor func testBacklogSentAtDoubleSpeedStillTranscribes() async throws {
        guard ProcessInfo.processInfo.environment["UTTERLEAF_LIVE_ASR"] == "1" else { throw XCTSkip("Live Doubao streaming check") }
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".local/verification/meeting-smoke/alice.wav")
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let pcm = Data(bytes: buffer.int16ChannelData![0], count: Int(buffer.frameLength) * 2)
        for pipeline in [ASRPipeline.final, .realtime] {
        let api = Providers()
        let started = ContinuousClock.now
        try await api.startStream(pipeline: pipeline, job: UUID(), price: .asr(pipeline))
        let connectMs = AppModel.milliseconds(since: started)
        // Mirror AppModel: 200 ms chunks, at least 100 ms apart, starting with a backlog.
        let clock = ContinuousClock(); var last = clock.now - .seconds(1)
        for offset in stride(from: 0, to: pcm.count, by: 6400) {
            try await clock.sleep(until: last + .milliseconds(100)); last = clock.now
            let end = min(offset + 6400, pcm.count)
            try await api.send(Data(pcm[offset..<end]), final: end == pcm.count)
        }
        let text = try await api.endStream()
        print("live pacing \(pipeline.rawValue): connect \(Int(connectMs)) ms, total \(Int(AppModel.milliseconds(since: started))) ms, transcript chars \(text.count)")
        XCTAssertFalse(text.isEmpty)
        }
    }
}
