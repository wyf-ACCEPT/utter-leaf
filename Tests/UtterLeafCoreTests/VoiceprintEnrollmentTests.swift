import XCTest
@testable import UtterLeafCore

final class VoiceprintEnrollmentTests: XCTestCase {
    private func row(_ id: String, _ speaker: String, _ start: Double, _ end: Double) -> (speaker: String, row: MeetingUtterance) {
        (speaker, MeetingUtterance(id: id, start: start, end: end, speaker: speaker, text: id))
    }

    func testCandidatesMergeRunsCapLengthAndRankCleanFirst() {
        let rows = [
            row("a1", "4", 0, 4), row("a2", "4", 4.5, 8),          // merged 8 s run, clean
            row("b", "1", 10, 12),
            row("c", "4", 12.1, 20),                                 // 7.9 s, previous speaker too close
            row("d", "1", 20.5, 22),
            row("e", "4", 30, 33),                                   // too short
            row("f1", "4", 40, 60), row("f2", "4", 60.5, 80),        // 40 s run, capped
            row("g", "2", 81, 82),
        ]
        let samples = VoiceprintEnrollment.candidates(segments: rows, speaker: "4")
        XCTAssertEqual(samples.map(\.id), ["f1", "a1", "c"])
        XCTAssertEqual(samples[0].seconds, VoiceprintEnrollment.maxSeconds, accuracy: 1e-9)
        XCTAssertTrue(samples[0].clean, "a capped run ends inside the speaker's own speech")
        XCTAssertEqual(samples[1].text, "a1 a2")
        XCTAssertFalse(samples[2].clean)
        XCTAssertTrue(VoiceprintEnrollment.candidates(segments: rows, speaker: "2").isEmpty)
    }

    func testClipAddsPaddingWithinProviderLimit() {
        let sample = VoiceprintSample(id: "x", speaker: "4", start: 10, end: 10 + VoiceprintEnrollment.maxSeconds, text: "", clean: true)
        let clip = VoiceprintEnrollment.clip(sample)
        XCTAssertEqual(clip.sourceStart, 9.9, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(clip.probeEnd, 30)
    }

    /// Example from the AWS S3 documentation ("Authenticating Requests: Using Query Parameters").
    func testS3PresignMatchesAWSDocumentationExample() {
        let date = ISO8601DateFormatter().date(from: "2013-05-24T00:00:00Z")!
        let url = S3Presigner.url(method: "GET", bucket: "examplebucket", region: "us-east-1", key: "test.txt", expires: 86400,
                                  accessKey: "AKIAIOSFODNN7EXAMPLE", secret: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", date: date)
        XCTAssertEqual(url.host, "examplebucket.s3.amazonaws.com")
        XCTAssertTrue(url.absoluteString.hasSuffix("X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404"), url.absoluteString)
    }
}
