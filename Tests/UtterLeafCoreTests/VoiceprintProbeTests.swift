import XCTest
@testable import UtterLeafCore

private struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { state &+= 0x9E3779B97F4A7C15; var z = state; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
}

final class VoiceprintProbeTests: XCTestCase {
    private func rows(_ speakers: [String], length: Double = 6, gap: Double = 1) -> [(speaker: String, row: MeetingUtterance)] {
        var t = 0.0
        return speakers.enumerated().map { i, sp in
            defer { t += length + gap }
            return (sp, MeetingUtterance(id: "u\(i)", start: t, end: t + length, speaker: sp, text: "x"))
        }
    }

    func testPlanBalancesSpeakersSkipsUnclearRowsAndLaysOutProbe() {
        var input = rows(Array(repeating: ["1", "2", "3"], count: 10).flatMap { $0 })
        input.append(("unknown", MeetingUtterance(id: "unk", start: 500, end: 506, speaker: "unknown", text: "x")))
        input.append(("4", MeetingUtterance(id: "short", start: 600, end: 601, speaker: "4", text: "x")))
        var rng = SeededRNG(state: 7)
        let clips = VoiceprintProbe.plan(segments: input, minSeconds: 60, using: &rng)
        let counts = Dictionary(clips.map { ($0.speaker, 1) }, uniquingKeysWith: +)
        XCTAssertEqual(Set(counts.keys), ["1", "2", "3"])
        XCTAssertLessThanOrEqual((counts.values.max() ?? 0) - (counts.values.min() ?? 0), 1)
        XCTAssertGreaterThanOrEqual(VoiceprintProbe.seconds(clips), 60)
        for (a, b) in zip(clips, clips.dropFirst()) { XCTAssertEqual(b.probeStart, a.probeEnd + VoiceprintProbe.silence, accuracy: 1e-9) }
        XCTAssertEqual(Set(clips.map(\.segmentID)).count, clips.count)
    }

    func testPlanRejectsOverlappingNeighbours() {
        var rng = SeededRNG(state: 1)
        XCTAssertTrue(VoiceprintProbe.plan(segments: rows(["1", "2", "1", "2"], gap: 0.1), using: &rng).isEmpty)
    }

    func testAssignRequiresAgreementAndRegisteredNames() {
        func clip(_ sp: String, _ i: Int) -> VoiceprintProbeClip { .init(speaker: sp, segmentID: "\(sp)-\(i)", sourceStart: 0, sourceEnd: 5, probeStart: Double(i) * 10, probeEnd: Double(i) * 10 + 5) }
        let clips = [clip("1", 0), clip("1", 1), clip("1", 2), clip("2", 3), clip("2", 4), clip("3", 5), clip("3", 6),
                     clip("4", 7), clip("4", 8), clip("4", 9), clip("4", 10), clip("4", 11)]
        let said = ["Alice", "Alice", "Bob", "Bob", "Carol", "0", "0", "Dave", "0", "Dave", "1", "0"]
        let recognized = said.enumerated().map { MeetingUtterance(id: "r\($0)", start: Double($0) * 10, end: Double($0) * 10 + 5, speaker: $1, text: "x") }
        let labels = VoiceprintProbe.assign(clips: clips, recognized: recognized, names: ["Alice", "Bob", "Carol", "Dave"])
        XCTAssertEqual(labels, ["1": "Alice", "4": "Dave"], "split votes and unregistered cluster IDs stay unlabeled; unmatched clips abstain")
    }

    func testWriteProbeCopiesClipsWithSilence() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let rate = 100
        var pcm = Data(); for i in 0..<(rate * 10) { pcm.append(contentsOf: withUnsafeBytes(of: Int16(i).littleEndian) { Array($0) }) }
        let source = dir.appendingPathComponent("in.wav")
        try (VoiceprintProbe.header(rate: rate, dataBytes: pcm.count) + pcm).write(to: source)
        let clips = [VoiceprintProbeClip(speaker: "1", segmentID: "a", sourceStart: 2, sourceEnd: 3, probeStart: 0, probeEnd: 1)]
        let out = dir.appendingPathComponent("probe.wav")
        try VoiceprintProbe.writeProbe(source: source, clips: clips, destination: out)
        let data = try Data(contentsOf: out)
        XCTAssertEqual(data.count, 44 + 2 * rate * 2)
        let first = data.subdata(in: 44..<46).withUnsafeBytes { Int16(littleEndian: $0.loadUnaligned(as: Int16.self)) }
        XCTAssertEqual(first, 200)
        XCTAssertTrue(data.suffix(rate * 2).allSatisfy { $0 == 0 })
    }

    func testManualNamesOverrideVoiceLabels() {
        var meeting = MeetingRecord()
        meeting.voiceLabels = ["1": "Alice", "2": "Bob"]
        meeting.speakerNames = ["2": "Robert"]
        XCTAssertEqual(meeting.name(for: "1"), "Alice")
        XCTAssertEqual(meeting.name(for: "2"), "Robert")
        XCTAssertEqual(meeting.name(for: "3"), "说话人 3")
    }
}
