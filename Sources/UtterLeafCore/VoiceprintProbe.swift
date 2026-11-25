import Foundation

/// One sampled utterance placed into the probe audio.
public struct VoiceprintProbeClip: Codable, Equatable {
    public var speaker: String
    public var segmentID: String
    public var sourceStart: Double
    public var sourceEnd: Double
    public var probeStart: Double
    public var probeEnd: Double
}

public enum VoiceprintProbeError: Error { case unsupportedAudio }

/// Labels a free diarized transcript (e.g. Feishu) by matching a few sampled clips per speaker
/// against registered voiceprints, instead of re-transcribing the whole meeting.
public enum VoiceprintProbe {
    public static let silence = 1.0
    static let padding = 0.1

    /// Pick clean single-speaker clips, round-robin across speakers until the probe is long enough
    /// for voiceprint matching (ssd_version 300 is advised for audio of at least three minutes).
    public static func plan<G: RandomNumberGenerator>(segments: [(speaker: String, row: MeetingUtterance)], minSeconds: Double = 200,
                                                      maxPerSpeaker: Int = 8, using rng: inout G) -> [VoiceprintProbeClip] {
        let rows = segments.sorted { $0.row.start < $1.row.start }
        var pools: [String: [(String, MeetingUtterance)]] = [:]
        for (i, item) in rows.enumerated() {
            let length = item.row.end - item.row.start
            let previous = i > 0 ? rows[i - 1].row.end : -.infinity
            let next = i + 1 < rows.count ? rows[i + 1].row.start : .infinity
            guard item.speaker != "unknown", (4...15).contains(length),
                  item.row.start - previous >= 0.3, next - item.row.end >= 0.3 else { continue }
            pools[item.speaker, default: []].append((item.speaker, item.row))
        }
        for key in pools.keys { pools[key]?.shuffle(using: &rng) }
        var chosen: [(String, MeetingUtterance)] = [], total = 0.0, round = 0
        while total < minSeconds, round < maxPerSpeaker {
            var added = false
            for key in pools.keys.sorted() where round < pools[key]!.count {
                let pick = pools[key]![round]; chosen.append(pick)
                total += pick.1.end - pick.1.start + 2 * padding + silence; added = true
            }
            if !added { break }
            round += 1
        }
        chosen.shuffle(using: &rng)
        var clips: [VoiceprintProbeClip] = [], cursor = 0.0
        for (speaker, row) in chosen {
            let start = max(0, row.start - padding), end = row.end + padding
            clips.append(.init(speaker: speaker, segmentID: row.id, sourceStart: start, sourceEnd: end, probeStart: cursor, probeEnd: cursor + end - start))
            cursor += end - start + silence
        }
        return clips
    }

    public static func seconds(_ clips: [VoiceprintProbeClip]) -> Double { (clips.last?.probeEnd ?? 0) + silence }

    /// The registered name each clip was matched to, or nil when the provider returned only a cluster ID.
    public static func matches(clips: [VoiceprintProbeClip], recognized: [MeetingUtterance], names: Set<String>) -> [String?] {
        clips.map { clip in
            var overlap: [String: Double] = [:]
            for row in recognized {
                let shared = min(row.end, clip.probeEnd) - max(row.start, clip.probeStart)
                if shared > 0 { overlap[row.speaker, default: 0] += shared }
            }
            guard let best = overlap.max(by: { $0.value < $1.value }), names.contains(best.key),
                  best.value >= 0.3 * (clip.probeEnd - clip.probeStart) else { return nil }
            return best.key
        }
    }

    /// Label a diarized speaker only when at least two matched clips and two thirds of its matched clips agree.
    /// Unmatched clips (short or unclear audio) abstain instead of diluting the vote.
    public static func assign(clips: [VoiceprintProbeClip], matched: [String?]) -> [String: String] {
        var votes: [String: [String]] = [:], counts: [String: Int] = [:]
        for (clip, name) in zip(clips, matched) {
            counts[clip.speaker, default: 0] += 1
            if let name { votes[clip.speaker, default: []].append(name) }
        }
        var labels: [String: String] = [:]
        for (speaker, list) in votes {
            let tally = Dictionary(list.map { ($0, 1) }, uniquingKeysWith: +).sorted { $0.value > $1.value }
            guard let top = tally.first, top.value >= min(2, counts[speaker] ?? 0), 3 * top.value >= 2 * list.count,
                  tally.count < 2 || tally[1].value < top.value else { continue }
            labels[speaker] = top.key
        }
        return labels
    }
    public static func assign(clips: [VoiceprintProbeClip], recognized: [MeetingUtterance], names: Set<String>) -> [String: String] {
        assign(clips: clips, matched: matches(clips: clips, recognized: recognized, names: names))
    }

    /// Write the probe as 16-bit PCM WAV: each clip followed by `gap` seconds of silence.
    public static func writeProbe(source: URL, clips: [VoiceprintProbeClip], destination: URL, gap: Double = silence) throws {
        let input = try FileHandle(forReadingFrom: source); defer { try? input.close() }
        let (rate, dataOffset, dataSize) = try pcmLayout(input)
        let frameBytes = 2
        FileManager.default.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let output = try FileHandle(forWritingTo: destination); defer { try? output.close() }
        try output.truncate(atOffset: 0)
        try output.write(contentsOf: header(rate: rate, dataBytes: 0))
        var written = 0
        let silenceBytes = Data(count: Int(gap * Double(rate)) * frameBytes)
        for clip in clips {
            let from = min(dataSize, Int(clip.sourceStart * Double(rate)) * frameBytes)
            let to = min(dataSize, Int(clip.sourceEnd * Double(rate)) * frameBytes)
            try input.seek(toOffset: UInt64(dataOffset + from))
            let chunk = try input.read(upToCount: to - from) ?? Data()
            try output.write(contentsOf: chunk); try output.write(contentsOf: silenceBytes)
            written += chunk.count + silenceBytes.count
        }
        try output.seek(toOffset: 0); try output.write(contentsOf: header(rate: rate, dataBytes: written)); try output.synchronize()
    }

    static func pcmLayout(_ file: FileHandle) throws -> (rate: Int, offset: Int, size: Int) {
        try file.seek(toOffset: 0)
        guard let riff = try file.read(upToCount: 12), riff.count == 12, riff.prefix(4) == Data("RIFF".utf8), riff.suffix(4) == Data("WAVE".utf8) else { throw VoiceprintProbeError.unsupportedAudio }
        var offset = 12, rate: Int?
        while let head = try file.read(upToCount: 8), head.count == 8 {
            let id = String(decoding: head.prefix(4), as: UTF8.self), size = Int(le32(head, 4))
            if id == "fmt " {
                guard let fmt = try file.read(upToCount: size), fmt.count >= 16, le16(fmt, 0) == 1, le16(fmt, 2) == 1, le16(fmt, 14) == 16 else { throw VoiceprintProbeError.unsupportedAudio }
                rate = Int(le32(fmt, 4))
                if size % 2 == 1 { _ = try file.read(upToCount: 1) }
            } else if id == "data" {
                guard let rate else { throw VoiceprintProbeError.unsupportedAudio }
                return (rate, offset + 8, size)
            } else { try file.seek(toOffset: UInt64(offset + 8 + size + size % 2)) }
            offset += 8 + size + size % 2
        }
        throw VoiceprintProbeError.unsupportedAudio
    }
    static func header(rate: Int, dataBytes: Int) -> Data {
        var data = Data("RIFF".utf8); data.append(u32(36 + dataBytes)); data.append(Data("WAVEfmt ".utf8))
        data.append(u32(16)); data.append(u16(1)); data.append(u16(1)); data.append(u32(rate)); data.append(u32(rate * 2)); data.append(u16(2)); data.append(u16(16))
        data.append(Data("data".utf8)); data.append(u32(dataBytes)); return data
    }
    private static func le16(_ d: Data, _ i: Int) -> UInt16 { d.withUnsafeBytes { UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: i, as: UInt16.self)) } }
    private static func le32(_ d: Data, _ i: Int) -> UInt32 { d.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: i, as: UInt32.self)) } }
    private static func u16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
    private static func u32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
}
