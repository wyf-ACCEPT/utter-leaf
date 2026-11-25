import Foundation
import CryptoKit

/// A stretch of one speaker talking, offered as a voiceprint registration sample.
public struct VoiceprintSample: Equatable, Identifiable {
    public var id: String
    public var speaker: String
    public var start: Double
    public var end: Double
    public var text: String
    /// No other speaker within `VoiceprintEnrollment.margin` before or after.
    public var clean: Bool
    public var seconds: Double { end - start }
    public init(id: String, speaker: String, start: Double, end: Double, text: String, clean: Bool) {
        self.id = id; self.speaker = speaker; self.start = start; self.end = end; self.text = text; self.clean = clean
    }
}

/// Picks registration samples for one diarized speaker. The provider accepts one 5–30 s clip per voiceprint.
public enum VoiceprintEnrollment {
    public static let minSeconds = 5.0
    public static let maxSeconds = 29.0
    static let joinGap = 1.5
    static let margin = 0.3

    /// Merge consecutive rows of `speaker` into runs, keep runs of at least `minSeconds`, cap them at
    /// `maxSeconds`, and rank clean runs first, longest first.
    public static func candidates(segments: [(speaker: String, row: MeetingUtterance)], speaker: String, limit: Int = 6) -> [VoiceprintSample] {
        let rows = segments.sorted { $0.row.start < $1.row.start }
        var runs: [(first: Int, last: Int)] = []
        for (i, item) in rows.enumerated() where item.speaker == speaker {
            if let run = runs.last, run.last == i - 1, item.row.start - rows[run.last].row.end < joinGap {
                runs[runs.count - 1].last = i
            } else { runs.append((i, i)) }
        }
        var samples: [VoiceprintSample] = []
        for run in runs {
            let start = rows[run.first].row.start
            var end = rows[run.last].row.end
            guard end - start >= minSeconds else { continue }
            let previous = run.first > 0 ? rows[run.first - 1].row.end : -.infinity
            let next = run.last + 1 < rows.count ? rows[run.last + 1].row.start : .infinity
            var clean = start - previous >= margin && next - end >= margin
            if end - start > maxSeconds { end = start + maxSeconds; clean = start - previous >= margin }
            let text = rows[run.first...run.last].map(\.row.text).joined(separator: " ")
            samples.append(.init(id: rows[run.first].row.id, speaker: speaker, start: start, end: end, text: text, clean: clean))
        }
        return Array(samples.sorted { ($0.clean ? 1 : 0, $0.seconds) > ($1.clean ? 1 : 0, $1.seconds) }.prefix(limit))
    }

    /// The single-clip layout written for upload, with the probe's small padding.
    public static func clip(_ sample: VoiceprintSample) -> VoiceprintProbeClip {
        let start = max(0, sample.start - VoiceprintProbe.padding), end = sample.end + VoiceprintProbe.padding
        return .init(speaker: sample.speaker, segmentID: sample.id, sourceStart: start, sourceEnd: end, probeStart: 0, probeEnd: end - start)
    }
}

/// AWS Signature V4 query-string presigning for one S3 object (virtual-hosted style, unsigned payload).
public enum S3Presigner {
    public static func host(bucket: String, region: String) -> String {
        region == "us-east-1" ? "\(bucket).s3.amazonaws.com" : "\(bucket).s3.\(region).amazonaws.com"
    }
    public static func url(method: String, bucket: String, region: String, key: String, expires: Int,
                           accessKey: String, secret: String, date: Date) -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = f.string(from: date), day = String(stamp.prefix(8))
        let host = host(bucket: bucket, region: region)
        let scope = "\(day)/\(region)/s3/aws4_request"
        let path = "/" + key.split(separator: "/", omittingEmptySubsequences: false).map { encode(String($0)) }.joined(separator: "/")
        let params = [("X-Amz-Algorithm", "AWS4-HMAC-SHA256"), ("X-Amz-Credential", "\(accessKey)/\(scope)"), ("X-Amz-Date", stamp),
                      ("X-Amz-Expires", String(expires)), ("X-Amz-SignedHeaders", "host")]
        let query = params.map { "\(encode($0.0))=\(encode($0.1))" }.sorted().joined(separator: "&")
        let canonical = [method, path, query, "host:\(host)\n", "host", "UNSIGNED-PAYLOAD"].joined(separator: "\n")
        let signingText = ["AWS4-HMAC-SHA256", stamp, scope, VolcBillingSigner.hex(SHA256.hash(data: Data(canonical.utf8)))].joined(separator: "\n")
        var key = VolcBillingSigner.hmac(Data(("AWS4" + secret).utf8), day)
        for part in [region, "s3", "aws4_request"] { key = VolcBillingSigner.hmac(key, part) }
        let signature = VolcBillingSigner.hex(VolcBillingSigner.hmac(key, signingText))
        return URL(string: "https://\(host)\(path)?\(query)&X-Amz-Signature=\(signature)")!
    }
    static func encode(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}
