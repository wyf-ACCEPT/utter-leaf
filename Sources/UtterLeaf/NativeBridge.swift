import AppKit
import AVFoundation
import Carbon
import CoreAudio
import UtterLeafCore
import UtterLeafObjC

@MainActor final class Microphone {
    private var engine = AVAudioEngine()
    private var tapInstalled = false
    private var isolation: AVAudioUnitEffect?
    private var tapNode: AVAudioNode?
    /// True when the most recent start routed audio through Apple's voice isolation unit.
    private(set) var isolating = false
    private var configurationObserver: NSObjectProtocol?
    var onChunk: ((Data, Float) -> Void)?
    var onDisconnect: (() -> Void)?
    func ensurePermission() async throws {
        let permission = AVCaptureDevice.authorizationStatus(for: .audio)
        var granted = permission == .authorized
        if permission == .notDetermined { granted = await requestPermission() }
        guard granted else { throw AppFailure("麦克风未授权。请在系统设置 → 隐私与安全性 → 麦克风中允许 UtterLeaf。", code: "microphone_denied") }
    }
    /// Starts capture. With `voiceIsolation`, input passes through Apple's AUSoundIsolation effect
    /// (the model behind system Voice Isolation) before conversion, so background noise such as
    /// fan vibration is removed before audio reaches any ASR provider.
    func start(voiceIsolation: Bool = false) throws {
        guard Self.defaultInputAvailable() else {
            throw AppFailure("没有可用的麦克风输入设备。请检查输入设备后重试。", code: "microphone_unavailable")
        }
        do { try startOnce(voiceIsolation: voiceIsolation) }
        catch {
            // A long-lived engine can keep a stale device after sleep or an input change; rebuild once.
            NSLog("UtterLeaf: microphone start failed (%@); rebuilding audio engine", String(describing: error))
            stop(); rebuildEngine()
            do { try startOnce(voiceIsolation: voiceIsolation) }
            catch { stop(); rebuildEngine(); throw error }
        }
    }
    /// True when CoreAudio reports a default input device right now.
    static func defaultInputAvailable() -> Bool {
        var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown
    }
    private func rebuildEngine() {
        engine = AVAudioEngine(); isolation = nil; isolating = false; tapNode = nil; tapInstalled = false
    }
    /// AVAudioEngine raises Objective-C exceptions for invalid device formats; turn them into Swift errors.
    private func guarded(_ step: String, _ body: () -> Void) throws {
        do { try ULObjC.catching(body) }
        catch {
            NSLog("UtterLeaf: audio engine raised during %@: %@", step, error.localizedDescription)
            throw AppFailure("麦克风输入设备不可用或刚刚切换，请检查输入设备后重试。", code: "microphone_exception")
        }
    }
    private func startOnce(voiceIsolation: Bool) throws {
        let input = engine.inputNode
        let hardware = input.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0 else {
            throw AppFailure("没有可用的麦克风输入设备。", code: "microphone_unavailable")
        }
        var routed: AVAudioNode?
        try guarded("routing") { routed = voiceIsolation ? routeThroughIsolation(input: input, hardware: hardware) : resetRouting() }
        guard let node = routed else { throw AppFailure("没有可用的麦克风输入设备。", code: "microphone_unavailable") }
        let source = node.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: source, to: target) else {
            throw AppFailure("没有可用的麦克风输入设备。", code: "microphone_unavailable")
        }
        tapNode = node
        let tap: AVAudioNodeTapBlock = { [weak self] buffer, _ in
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / source.sampleRate) + 32)
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var consumed = false; var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, state in
                if consumed { state.pointee = .noDataNow; return nil }
                consumed = true; state.pointee = .haveData; return buffer
            }
            guard status != .error, let samples = output.int16ChannelData?[0], output.frameLength > 0 else { return }
            let count = Int(output.frameLength)
            var sum: Double = 0
            for i in 0..<count { let sample = Double(samples[i]) / 32768; sum += sample * sample }
            let rms = Float(sqrt(sum / Double(count)))
            let data = Data(bytes: samples, count: count * 2)
            DispatchQueue.main.async { self?.onChunk?(data, rms) }
        }
        try guarded("installTap") { node.installTap(onBus: 0, bufferSize: 2048, format: source, block: tap) }
        tapInstalled = true
        configurationObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.onDisconnect?() }
        }
        var startError: Error?
        do { try guarded("start") { engine.prepare(); do { try engine.start() } catch { startError = error } } }
        catch { stop(); throw error }
        if startError != nil { stop(); throw AppFailure("无法启动麦克风，请检查输入设备。", code: "audio_engine_start") }
    }
    private func requestPermission() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
    func stop() {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        let node = tapInstalled ? (tapNode ?? engine.inputNode) : nil, engine = engine
        if (try? ULObjC.catching({ node?.removeTap(onBus: 0); engine.stop() })) == nil { NSLog("UtterLeaf: audio engine raised while stopping") }
        tapInstalled = false; tapNode = nil
    }
    /// Builds input -> isolation -> muted main mixer. The mixer connection keeps the effect pulled in
    /// real time; its output volume is zero so the microphone is never played through the speakers.
    private func routeThroughIsolation(input: AVAudioInputNode, hardware: AVAudioFormat) -> AVAudioNode {
        let description = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, [description]) != nil,
              let mono = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: 1) else {
            NSLog("UtterLeaf: voice isolation unavailable; recording unprocessed microphone audio")
            return resetRouting()
        }
        let effect = isolation ?? AVAudioUnitEffect(audioComponentDescription: description)
        if isolation == nil { engine.attach(effect); isolation = effect }
        engine.disconnectNodeOutput(input); engine.disconnectNodeOutput(effect)
        engine.connect(input, to: effect, format: mono)
        engine.connect(effect, to: engine.mainMixerNode, format: mono)
        engine.mainMixerNode.outputVolume = 0
        if let parameters = effect.auAudioUnit.parameterTree?.allParameters {
            // Fully wet output, isolating speech (parameter 1 = 1.0 selects voice).
            parameters.first { $0.address == 0 }?.value = 100
            parameters.first { $0.address == 1 }?.value = 1
        }
        isolating = true
        return effect
    }
    private func resetRouting() -> AVAudioNode {
        if let isolation {
            engine.disconnectNodeOutput(engine.inputNode); engine.disconnectNodeOutput(isolation)
        }
        isolating = false
        return engine.inputNode
    }
}

enum InsertionMethod: String { case accessibility, clipboardPaste, pasteDispatched }
@MainActor protocol DictationTarget: AnyObject {
    var displayName: String { get }
    var diagnosticID: String? { get }
    func insert(_ text: String, allowActivation: Bool) async throws -> InsertionMethod
}

extension DictationTarget { var diagnosticID: String? { nil } }

@MainActor final class InputTarget: DictationTarget {
    let app: NSRunningApplication
    let element: AXUIElement
    let selection: CFTypeRef?
    let selectionSupported: Bool
    private var terminalWindow: AXUIElement?
    private var terminalInputChanged = false
    private var inputMonitor: Any?
    private var appMonitor: NSObjectProtocol?
    var displayName: String { app.localizedName ?? "原应用" }
    var diagnosticID: String? { app.bundleIdentifier }
    init(app: NSRunningApplication, element: AXUIElement, selection: CFTypeRef?) {
        self.app = app; self.element = element; self.selection = selection; selectionSupported = selection != nil
    }
    /// Opaque terminal surfaces cannot expose a text range. Only explicitly supported hosts use this path.
    convenience init(app: NSRunningApplication, terminalElement: AXUIElement, window: AXUIElement) {
        self.init(app: app, element: terminalElement, selection: nil)
        terminalWindow = window
        inputMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { [weak self] _ in
            Task { @MainActor in self?.terminalInputChanged = true }
        }
        appMonitor = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let activated = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            Task { @MainActor in
                guard let self else { return }
                if activated.processIdentifier != app.processIdentifier && activated.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    self.terminalInputChanged = true
                }
            }
        }
    }
    deinit {
        if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
        if let appMonitor { NSWorkspace.shared.notificationCenter.removeObserver(appMonitor) }
    }
    static func prepareCapture() -> TargetCapture {
        let app = NSWorkspace.shared.frontmostApplication
        let application = app.map { AXUIElementCreateApplication($0.processIdentifier) }
        func attribute(_ name: String) -> AXUIElement? {
            guard let application else { return nil }
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(application, name as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return unsafeBitCast(value, to: AXUIElement.self)
        }
        let window = attribute(kAXFocusedWindowAttribute)
        return TargetCapture(bundleID: app?.bundleIdentifier, sameContext: {
            guard let app, !app.isTerminated, let window,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  let current = attribute(kAXFocusedWindowAttribute) else { return false }
            return CFEqual(window, current)
        }, probe: {
            guard AXIsProcessTrusted() else { return .unavailable("capture_permission", retry: false) }
            guard let app, let application else { return .unavailable("capture_no_app", retry: false) }
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                return .unavailable("capture_utterleaf_foreground", retry: false)
            }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
                return .unavailable("capture_context_changed", retry: false)
            }
            var focused: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused)
            guard result == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else {
                return .unavailable("capture_focus_ax_\(result.rawValue)", retry: true)
            }
            let element = unsafeBitCast(focused, to: AXUIElement.self)
            var subrole: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
            guard subrole as? String != kAXSecureTextFieldSubrole else { return .unavailable("capture_secure", retry: false) }
            var selection: CFTypeRef?
            let rangeResult = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selection)
            guard rangeResult == .success, let selection, CFGetTypeID(selection) == AXValueGetTypeID() else {
                if app.bundleIdentifier == "dev.herdr.app", rangeResult == .attributeUnsupported, let window {
                    return .captured(InputTarget(app: app, terminalElement: element, window: window))
                }
                return .unavailable("capture_selection_ax_\(rangeResult.rawValue)", retry: true)
            }
            return .captured(InputTarget(app: app, element: element, selection: selection))
        })
    }
    private func validate() throws {
        guard AXIsProcessTrusted(), !app.isTerminated else { throw AppFailure("原应用不可用或辅助功能未授权。文字已保留，可复制后手动粘贴。", code: "target_unavailable") }
        if let terminalWindow {
            let application = AXUIElementCreateApplication(app.processIdentifier)
            var currentWindow: CFTypeRef?, focused: CFTypeRef?
            AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &currentWindow)
            AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused)
            guard TerminalReturnPolicy.allows(inputChanged: terminalInputChanged,
                sameWindow: currentWindow.map { CFEqual($0, terminalWindow) } ?? false,
                sameElement: focused.map { CFEqual($0, element) } ?? false,
                foregroundMatches: NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier) else {
                throw AppFailure("终端焦点或窗口已变化，文字已保留，请复制后粘贴。", code: "terminal_context_changed")
            }
            return
        }
        guard selectionSupported else { throw AppFailure("无法验证原输入框的光标位置。文字已保留，可复制后手动粘贴。", code: "target_selection_unsupported") }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
            throw AppFailure("当前应用已变化，已停止自动输入。文字已保留。", code: "target_focus_changed")
        }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        var current: CFTypeRef?; var range: CFTypeRef?; var subrole: CFTypeRef?
        let focusedResult = AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &current)
        guard focusedResult == .success, let current else {
            throw AppFailure("暂时无法读取原输入框。文字已保留，可复制后粘贴。", code: "target_focus_ax_\(focusedResult.rawValue)")
        }
        guard CFEqual(current, element) else {
            throw AppFailure("原输入框已变化，已停止自动输入。文字已保留。", code: "target_element_changed")
        }
        let rangeResult = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range)
        guard rangeResult == .success, let range else {
            throw AppFailure("暂时无法读取原光标位置。文字已保留，可复制后粘贴。", code: "target_selection_ax_\(rangeResult.rawValue)")
        }
        guard let selection, CFEqual(range, selection) else {
            throw AppFailure("原光标位置已变化，已停止自动输入。文字已保留。", code: "target_cursor_changed")
        }
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        guard subrole as? String != kAXSecureTextFieldSubrole else { throw AppFailure("无法输入到密码框。", code: "target_secure") }
    }
    private func readText() -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
    private func readRange() -> NSRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(unsafeBitCast(value, to: AXValue.self), .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return NSRange(location: range.location, length: range.length)
    }
    private func confirms(_ text: String, before: String?, range: NSRange?) -> Bool {
        var substring: String?
        if let range {
            var inserted = CFRange(location: range.location, length: text.utf16.count)
            if let parameter = AXValueCreate(.cfRange, &inserted) {
                var value: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value) == .success { substring = value as? String }
            }
        }
        return InsertionVerification.confirms(before: before, originalRange: range, inserted: text,
            after: readText(), currentRange: readRange(), insertedSubstring: substring)
    }
    func insert(_ text: String, allowActivation: Bool) async throws -> InsertionMethod {
        try Task.checkCancellation()
        if terminalWindow != nil && !TerminalReturnPolicy.acceptsText(text) {
            throw AppFailure("多行或控制字符可能被终端执行，文字已保留，请确认后手动粘贴。", code: "terminal_control_text")
        }
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let mayReturnFromOwnApp = terminalWindow != nil && foreground == ProcessInfo.processInfo.processIdentifier
        if (allowActivation || mayReturnFromOwnApp) && foreground != app.processIdentifier {
            app.activate(); try await Task.sleep(for: .milliseconds(180))
        }
        try validate()
        let before = readText(), range = readRange()
        // Web/Electron composers require real paste/input events; an AX success can be a no-op.
        if terminalWindow == nil && !InsertionVerification.prefersKeyboardPaste(bundleID: app.bundleIdentifier) {
            var writable = DarwinBoolean(false)
            if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &writable) == .success && writable.boolValue {
                let result = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFTypeRef)
                if result == .success {
                    try await Task.sleep(for: .milliseconds(100))
                    if confirms(text, before: before, range: range) { return .accessibility }
                    // Fall back only when both the original content and selection are unchanged.
                    guard let before, readText() == before, readRange() == range else {
                        throw AppFailure("原应用没有确认输入结果。请先检查输入框，避免重复输入；正文已保留。", code: "target_write_uncertain")
                    }
                } else if result != .attributeUnsupported && result != .notImplemented {
                    throw AppFailure("原应用没有确认输入结果。请先检查输入框，避免重复输入；正文已保留。", code: "target_write_uncertain")
                }
            }
        }
        try validate()
        return try await paste(text, before: before, range: range)
    }
    private func paste(_ text: String, before: String?, range: NSRange?) async throws -> InsertionMethod {
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            throw AppFailure("无法向原应用粘贴，请检查辅助功能权限；文字已保留。", code: "paste_permission")
        }
        let pasteboard = NSPasteboard.general
        let snapshot = pasteboard.pasteboardItems?.map { item -> NSPasteboardItem in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
        try validate()
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            pasteboard.clearContents(); if !snapshot.isEmpty { pasteboard.writeObjects(snapshot) }
            throw AppFailure("无法写入剪贴板，文字已保留。", code: "pasteboard_write")
        }
        let ownedCount = pasteboard.changeCount
        defer {
            // Preserve a user's newer clipboard copy while this paste is in flight.
            if pasteboard.changeCount == ownedCount && pasteboard.string(forType: .string) == text {
                pasteboard.clearContents(); if !snapshot.isEmpty { pasteboard.writeObjects(snapshot) }
            }
        }
        down.flags = .maskCommand; up.flags = .maskCommand
        // Use the normal session keyboard route so Cocoa menus and web paste handlers run.
        // The foreground app/field/range were verified immediately before this synchronous pair.
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        for milliseconds in [40, 80, 140, 240, 400] {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            if confirms(text, before: before, range: range) { return .clipboardPaste }
        }
        if let before, readText() == before, readRange() == range {
            throw AppFailure("粘贴后原输入框没有变化，正文已保留。可复制后粘贴，或重试输入。", code: "paste_not_applied")
        }

        return .pasteDispatched
    }
}

@MainActor final class GlobalHotKey {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var gesture = FnKeyGesture()
    private var available = false
    private var escapeConsumed = false
    var action: (() -> Void)?
    var canCancel: (() -> Bool)?
    var cancel: (() -> Void)?
    var onAvailabilityChange: ((Bool) -> Void)?

    func register() -> Bool {
        if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
                workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.gesture.reset() }
                })
            }
        }
        refresh()
        return available
    }

    private func refresh() {
        guard AXIsProcessTrusted() else {
            removeTap(); updateAvailability(false); return
        }
        if eventTap == nil { installTap() }
        if let eventTap, !CGEvent.tapIsEnabled(tap: eventTap) {
            gesture.reset(); CGEvent.tapEnable(tap: eventTap, enable: true)
        }
        updateAvailability(eventTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false)
    }

    private func installTap() {
        // A session event tap covers both this app and external input fields.
        // Only standalone Fn modifier events are consumed; other keys pass through.
        let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
                // The source is installed exclusively on the main run loop.
                return MainActor.assumeIsolated { owner.receive(type: type, event: event) }
            }, userInfo: context) else { return }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap); return
        }
        eventTap = tap; runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func receive(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            gesture.reset()
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let otherModifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
        let hasOtherModifiers = !event.flags.intersection(otherModifiers).isEmpty
        if event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) {
            if type == .keyDown && !hasOtherModifiers && (escapeConsumed || canCancel?() == true) {
                if !escapeConsumed {
                    escapeConsumed = true; gesture.otherKey()
                    Task { @MainActor [weak self] in self?.cancel?() }
                }
                return nil
            }
            if type == .keyUp && escapeConsumed { escapeConsumed = false; return nil }
        }
        if type == .flagsChanged && event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Function) {
            let down = event.flags.contains(.maskSecondaryFn)
            let consumed = down || gesture.isPressed
            if gesture.fnChanged(isDown: down, hasOtherModifiers: hasOtherModifiers) {
                // Return promptly to the OS; audio setup and AX reads run after the callback.
                Task { @MainActor [weak self] in self?.action?() }
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        if type == .keyDown || type == .keyUp { gesture.otherKey() }
        else if type == .flagsChanged { gesture.otherModifiersChanged(hasOtherModifiers: hasOtherModifiers) }
        return Unmanaged.passUnretained(event)
    }

    private func updateAvailability(_ value: Bool) {
        guard value != available else { return }
        available = value; onAvailabilityChange?(value)
    }
    private func removeTap() {
        gesture.reset(); escapeConsumed = false
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let eventTap { CFMachPortInvalidate(eventTap) }
        runLoopSource = nil; eventTap = nil
    }
    func unregister() {
        permissionTimer?.invalidate(); permissionTimer = nil
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll(); removeTap(); updateAvailability(false)
    }
}
