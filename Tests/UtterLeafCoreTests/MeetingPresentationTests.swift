import XCTest
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UtterLeafCore
@testable import UtterLeaf

final class MeetingPresentationTests: XCTestCase {
    func testTXTFileDocumentWritesUTF8ToDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let text = "会议记录\n[01:23] Alice：支持中文、English 与 emoji 🌿。\n"
        let file = MeetingTextFile(text: text)
        let wrapper = file.utf8File
        let url = root.appendingPathComponent("Synthetic meeting.txt")
        try wrapper.write(to: url, options: .atomic, originalContentsURL: nil)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), text)
    }
    @MainActor func testNativeMeetingWorkflowPresentationWithSyntheticData() async throws {
        guard ProcessInfo.processInfo.environment["UTTERLEAF_NATIVE_PANEL_TEST"] == "1" else { throw XCTSkip("Requires an interactive macOS desktop") }
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = MeetingModel(ledger: LocalStore(root: root))
        var record = MeetingRecord(); record.title = "产品评审 · 合成会议"; record.state = "transcribed"; record.seconds = 125
        record.segments = [.init(id: "u0", start: 0, end: 30, speaker: "1", text: "嗯，那个，我们周三先完成设计稿。"), .init(id: "u1", start: 30, end: 65, speaker: "2", text: "好的，然后周五一起确认。")]
        for number in 3...5 {
            let start = Double(number) * 10
            record.segments.append(MeetingUtterance(id: "u\(number)", start: start, end: start + 5, speaker: String(number), text: "合成发言 \(number)"))
        }
        record.speakerNames = ["1": "Alice", "2": "Bob", "3": "Carol", "4": "Dave", "5": "Eve"]
        record.notes = "先确认方案与交付时间。"
        try model.store.saveVoices([VoiceIdentity(id: "synthetic-voice", name: "Alice")])
        for stage in ["raw", "brief"] {
            if stage == "brief" { record.brief = "# 会议纪要\n\n周三完成设计稿，周五一起确认。[u0][u1]"; record.state = "ready" }
            try model.store.save(record); model.selected = record.id
            let view = NSHostingView(rootView: ScrollView { MeetingsView(model: model, meetings: model.store, initialTab: stage == "brief" ? "Brief" : "转录").padding(24) }.frame(width: 1000, height: 1000).background(LeafTheme.mist).preferredColorScheme(.dark))
            view.frame = NSRect(x: 0, y: 0, width: 1000, height: 1000)
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            if let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: image)
                let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".local/verification/meeting-workflow-\(stage).png")
                try image.representation(using: .png, properties: [:])?.write(to: url)
            }
        }
        try model.store.saveVoices([VoiceIdentity(id: "synthetic-voice", name: "Alice"), VoiceIdentity(id: "synthetic-voice-2", name: "Alice"), VoiceIdentity(id: "synthetic-bob", name: "Bob")])
        record.segments += [.init(id: "u6", start: 70, end: 78, speaker: "1", text: "补充一句：设计稿里把交付节点也标出来。"), .init(id: "u7", start: 78.1, end: 84, speaker: "2", text: "收到。")]
        try model.store.save(record)
        let sheets: [(String, AnyView, CGFloat)] = [
            ("voice-enroll", AnyView(VoiceEnrollSheet(model: model, store: model.store, speaker: "1")), 620),
            ("voice-roster", AnyView(VoiceprintView(model: model, store: model.store)), 720),
        ]
        for (name, sheet, height) in sheets {
            let host = NSHostingView(rootView: sheet.preferredColorScheme(.dark))
            host.frame = NSRect(x: 0, y: 0, width: 640, height: height); host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            if let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: image)
                try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".local/verification/meeting-\(name).png"))
            }
        }
        let progress = NSHostingView(rootView: VStack(spacing: 20) {
            MeetingProcessingView(work: MeetingWorkProgress(.queued, started: Date().addingTimeInterval(-75)), canStop: false, stop: {})
            MeetingProcessingView(work: MeetingWorkProgress(.uploading, completed: 42, total: 100), canStop: false, stop: {})
            MeetingProcessingView(work: MeetingWorkProgress(.briefing, completed: 2, total: 5), canStop: false, stop: {})
        }.padding(24).frame(width: 800, height: 440).background(LeafTheme.mist).preferredColorScheme(.dark))
        progress.frame = NSRect(x: 0, y: 0, width: 800, height: 440); progress.layoutSubtreeIfNeeded()
        if let image = progress.bitmapImageRepForCachingDisplay(in: progress.bounds) {
            progress.cacheDisplay(in: progress.bounds, to: image)
            let path = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".local/verification/meeting-processing-preview.png")
            try image.representation(using: .png, properties: [:])?.write(to: path)
        }
        XCTAssertTrue(model.store.index.meetings.count == 1)
    }
}
