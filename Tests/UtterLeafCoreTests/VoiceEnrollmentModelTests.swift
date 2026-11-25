import XCTest
@testable import UtterLeafCore
@testable import UtterLeaf

/// Synthetic provider for voiceprint enrollment: S3 staging plus Doubao list/register, no network.
@MainActor private final class FakeVoiceService {
    enum Register { case succeed, gateway504(createsLate: Bool) }
    var mode: Register = .succeed
    var roster: [(id: String, name: String)] = []
    var registerCalls: [[String: Any]] = []
    var s3: [String] = []
    var lists = 0
    private var pending: (id: String, name: String)?
    private var counter = 0

    func handle(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = request.url!
        if url.host?.hasSuffix("amazonaws.com") == true {
            s3.append("\(request.httpMethod ?? "") \(url.path)")
            if request.httpMethod == "PUT" { XCTAssertGreaterThan(request.httpBody?.count ?? 0, 44) }
            return (Data(), HTTPURLResponse(url: url, statusCode: request.httpMethod == "DELETE" ? 204 : 200, httpVersion: nil, headerFields: nil)!)
        }
        let action = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "Action" }?.value
        if action == "ListVoiceprint" {
            lists += 1
            if let late = pending, lists >= 3 { roster.append(late); pending = nil }
            let rows = roster.map { ["SpeakID": $0.id, "SpeakerName": $0.name, "Status": 1] as [String: Any] }
            return try ok(["Result": ["Code": 1000, "TotalCount": rows.count, "AudioEmbedding": rows]])
        }
        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as! [String: Any]
        registerCalls.append(body)
        counter += 1
        let entry = (id: "new-\(counter)", name: body["SpeakerName"] as! String)
        switch mode {
        case .succeed:
            roster.append(entry)
            return try ok(["Result": ["Code": 1000, "SpeakID": entry.id]])
        case .gateway504(let createsLate):
            if createsLate { pending = entry }
            return (Data("<html>504</html>".utf8), HTTPURLResponse(url: url, statusCode: 504, httpVersion: nil, headerFields: nil)!)
        }
    }
    private func ok(_ json: [String: Any]) throws -> (Data, URLResponse) {
        (try JSONSerialization.data(withJSONObject: json), HTTPURLResponse(url: URL(string: "https://openspeech.bytedance.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

final class VoiceEnrollmentModelTests: XCTestCase {
    @MainActor private func makeModel(_ service: FakeVoiceService, root: URL) throws -> MeetingModel {
        let api = MeetingAPI(credentials: { _ in "synthetic" }) { try service.handle($0) }
        let model = MeetingModel(ledger: LocalStore(root: root), api: api)
        model.voiceVerifyDelay = .milliseconds(1)
        var record = MeetingRecord(); record.seconds = 60; record.state = "transcribed"; record.nameCandidates = []
        record.segments = [
            MeetingUtterance(id: "a", start: 1, end: 13, speaker: "4", text: "first"),
            MeetingUtterance(id: "b", start: 14, end: 20, speaker: "1", text: "other"),
            MeetingUtterance(id: "c", start: 21, end: 30, speaker: "4", text: "second"),
        ]
        try model.store.prepare(record.id); try model.store.save(record)
        let rate = 16000
        try (VoiceprintProbe.header(rate: rate, dataBytes: rate * 2 * 40) + Data(count: rate * 2 * 40)).write(to: model.store.audio(record.id))
        model.select(record.id)
        return model
    }

    @MainActor func testEnrollRegistersEachChosenClipThroughPrivateStagingAndNamesSpeaker() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = FakeVoiceService(); service.roster = [("old", "Herbie")]
        let model = try makeModel(service, root: root)
        let samples = model.voiceSamples(for: "4")
        XCTAssertEqual(samples.map(\.id), ["a", "c"])
        let ok = await model.enrollVoice(speaker: "4", name: " PlanD ", samples: samples)
        XCTAssertTrue(ok, model.message)
        XCTAssertEqual(service.registerCalls.count, 2)
        XCTAssertEqual(service.registerCalls.compactMap { $0["SpeakerName"] as? String }, ["PlanD", "PlanD"])
        XCTAssertTrue(service.registerCalls.allSatisfy { ($0["AudioUrl"] as? String)?.contains("X-Amz-Signature=") == true })
        XCTAssertEqual(service.s3.filter { $0.hasPrefix("PUT /voiceprint/") }.count, 2)
        XCTAssertEqual(service.s3.filter { $0.hasPrefix("DELETE /voiceprint/") }.count, 2, "staged samples are removed")
        XCTAssertEqual(model.store.index.voices.map(\.name), ["Herbie", "PlanD", "PlanD"])
        XCTAssertNotEqual(model.store.index.voiceMutationUncertain, true)
        XCTAssertEqual(model.current?.speakerNames["4"], "PlanD")
        let files = try FileManager.default.contentsOfDirectory(atPath: model.store.folder(model.current!.id).path)
        XCTAssertFalse(files.contains("voiceprint-sample.wav"))
    }

    @MainActor func testGateway504IsResolvedByListingNotByRetrying() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = FakeVoiceService(); service.mode = .gateway504(createsLate: true)
        let model = try makeModel(service, root: root)
        let ok = await model.enrollVoice(speaker: "4", name: "PlanD", samples: Array(model.voiceSamples(for: "4").prefix(1)))
        XCTAssertTrue(ok, model.message)
        XCTAssertEqual(service.registerCalls.count, 1, "never resubmits after an unknown outcome")
        XCTAssertEqual(model.store.index.voices.map(\.id), ["new-1"])
        XCTAssertNotEqual(model.store.index.voiceMutationUncertain, true)
    }

    @MainActor func testUnresolvedRegistrationStaysUncertainAndStops() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = FakeVoiceService(); service.mode = .gateway504(createsLate: false)
        let model = try makeModel(service, root: root)
        let ok = await model.enrollVoice(speaker: "4", name: "PlanD", samples: model.voiceSamples(for: "4"))
        XCTAssertFalse(ok)
        XCTAssertEqual(service.registerCalls.count, 1, "stops at the first unknown outcome")
        XCTAssertEqual(model.store.index.voiceMutationUncertain, true)
        XCTAssertEqual(service.s3.filter { $0.hasPrefix("DELETE") }.count, 1)
        XCTAssertNil(model.current?.speakerNames["4"])
    }
}
