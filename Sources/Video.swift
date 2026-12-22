import AppKit
import Observation

struct DesktopSize: Hashable, Sendable {
    let width: Int
    let height: Int
    let pixels: Int
    let rows: Int
    var hidpi: Bool { pixels == width * 2 && rows == height * 2 }
    var label: String { "\(width) × \(height)" }
    var title: String {
        if hidpi { return label }
        return label + (width == 3840 && height == 2160 ? " · 原生" : " · 1×")
    }
    var recommended: Bool {
        width >= 1280 && width * 9 == height * 16 &&
        (hidpi || (width == 3840 && height == 2160 && pixels == width))
    }
}

struct VideoMode: Hashable, Sendable {
    let size: DesktopSize
    let milliHz: Int
    init(_ size: DesktopSize, _ frequency: Int) {
        self.size = size
        milliHz = frequency
    }
    init(_ mode: CGDisplayMode) {
        self.init(DesktopSize(width: mode.width, height: mode.height, pixels: mode.pixelWidth,
                              rows: mode.pixelHeight), Int((mode.refreshRate * 1000).rounded()))
    }
    static func hz(_ n: Int) -> String {
        if n == 0 { return "系统默认" }
        return (n % 1000 == 0 ? String(n / 1000) : String(format: "%.2f", Double(n) / 1000)) + " Hz"
    }
}

struct VideoSetting: Equatable, Sendable {
    var mode: VideoMode
    var hdr: Bool?
    var summary: String {
        mode.size.label + "  ·  " + VideoMode.hz(mode.milliHz) + (hdr == true ? "  ·  HDR" : "")
    }
}

struct VideoStatus: Equatable, Sendable {
    let id: CGDirectDisplayID
    let current: VideoSetting
    let modes: [VideoMode]
    var sizes: [DesktopSize] {
        Set(modes.map(\.size)).sorted { a, b in
            a.width == b.width ? a.pixels > b.pixels : a.width < b.width
        }
    }
    func rates(for size: DesktopSize) -> [Int] {
        Array(Set(modes.filter { $0.size == size }.map(\.milliHz))).sorted()
    }
}

@MainActor
protocol VideoBackend {
    func status() -> VideoStatus?
    func setMode(_ mode: VideoMode, id: CGDirectDisplayID, commit: Bool) -> Bool
    func setHDR(_ on: Bool, id: CGDirectDisplayID) -> Bool
}

/// Private HDR hooks are optional. Never assume that calling a setter means
/// that the system accepted it: the preview engine checks the actual display.
@MainActor
struct MacVideo: VideoBackend {
    private typealias GetHDR = @convention(c) (UInt32) -> UInt8
    private typealias SetHDR = @convention(c) (UInt32, UInt8) -> Void
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(p, to: type)
    }
    private static let supports = symbol("CoreDisplay_Display_SupportsHDRMode", GetHDR.self)
    private static let enabled = symbol("CoreDisplay_Display_IsHDRModeEnabled", GetHDR.self)
    private static let update = symbol("CoreDisplay_Display_SetHDRModeEnabled", SetHDR.self)

    private func displayID() -> CGDirectDisplayID? {
        let ids = NSScreen.screens.compactMap { s -> CGDirectDisplayID? in
            guard let id = s.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
                  CGDisplayVendorNumber(id) == 7540, CGDisplayModelNumber(id) == 10020,
                  s.localizedName == "Kuycon P27D", CGDisplayIsOnline(id) != 0 else { return nil }
            return id
        }
        guard ids.count == 1, let id = ids.first, CGDisplayIsInMirrorSet(id) == 0 else { return nil }
        return id
    }
    private func available(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? [])
            .filter { $0.isUsableForDesktopGUI() }
    }
    func status() -> VideoStatus? {
        guard let id = displayID(), let active = CGDisplayCopyDisplayMode(id) else { return nil }
        let mode = VideoMode(active)
        var modes = available(id).map(VideoMode.init).filter { $0.size.recommended && $0.milliHz > 0 }
        if !modes.contains(mode) { modes.append(mode) }
        var hdr: Bool?
        if Self.supports?(id) == 1, Self.update != nil, let on = Self.enabled?(id) { hdr = on != 0 }
        return VideoStatus(id: id, current: VideoSetting(mode: mode, hdr: hdr), modes: modes)
    }
    func setMode(_ mode: VideoMode, id: CGDirectDisplayID, commit: Bool) -> Bool {
        guard displayID() == id, let match = available(id).first(where: { VideoMode($0) == mode }) else { return false }
        if !commit { return CGDisplaySetDisplayMode(id, match, nil) == .success }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        guard CGConfigureDisplayWithDisplayMode(configuration, id, match, nil) == .success else {
            CGCancelDisplayConfiguration(configuration)
            return false
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
    }
    func setHDR(_ on: Bool, id: CGDirectDisplayID) -> Bool {
        guard displayID() == id, Self.supports?(id) == 1, let update = Self.update else { return false }
        update(id, on ? 1 : 0)
        return true
    }
}

@MainActor @Observable
final class VideoController {
    private let backend: any VideoBackend
    private let timeout: Int
    private(set) var info: VideoStatus?
    private(set) var draft: VideoSetting?
    private(set) var countdown = 0
    private(set) var operation: String?
    private(set) var message: String?
    private(set) var failed = false
    @ObservationIgnored var finished: (() -> Void)?
    @ObservationIgnored var presentPreview: (() -> Void)?
    private var trial: VideoStatus?
    private var ticker: Task<Void, Never>?
    private var abortRequested = false
    var active: Bool { trial != nil }
    var dirty: Bool { draft != info?.current }
    var title: String? {
        operation ?? (countdown > 0 ? "\(countdown) 秒后自动还原" : message)
    }

    init(backend: any VideoBackend, timeout: Int = 15) {
        self.backend = backend
        self.timeout = timeout
        reload()
    }

    func reload() {
        guard !active else { return }
        let fresh = backend.status()
        if fresh != info { info = fresh; reset() }
    }
    func reset() {
        guard !active else { return }
        message = nil
        failed = false
        draft = info?.current
    }
    func select(size: DesktopSize) {
        guard !active, let info, let old = draft else { return }
        let rates = info.rates(for: size)
        guard let rate = rates.min(by: { abs(old.mode.milliHz - $0) < abs(old.mode.milliHz - $1) }) else { return }
        draft?.mode = VideoMode(size, rate)
        clearFeedback()
    }
    func select(rate: Int) {
        guard !active, let old = draft, let info, info.rates(for: old.mode.size).contains(rate) else { return }
        draft?.mode = VideoMode(old.mode.size, rate)
        clearFeedback()
    }
    func select(hdr: Bool) {
        guard !active, info?.current.hdr != nil else { return }
        draft?.hdr = hdr
        clearFeedback()
    }
    private func clearFeedback() { message = nil; failed = false }

    func preview() {
        guard !active, dirty, let info, let target = draft else { return }
        guard let now = backend.status(), now.current == info.current, now.id == info.id,
              now.modes.contains(target.mode) else {
            reload()
            message = "显示状态已变化，请重新选择"
            failed = true
            return
        }
        trial = now
        abortRequested = false
        clearFeedback()
        operation = "正在切换显示…"
        Task { [self] in
            guard await match(target, id: now.id), !abortRequested else {
                await revert(error: !abortRequested)
                return
            }
            operation = nil
            countdown = timeout
            presentPreview?()
            ticker = Task { [weak self] in
                let deadline = ContinuousClock.now + .seconds(self?.timeout ?? 15)
                while !Task.isCancelled {
                    let left = ContinuousClock.now.duration(to: deadline).components
                    let remaining = max(0, Int(ceil(Double(left.seconds) + Double(left.attoseconds) / 1e18)))
                    if remaining == 0 { self?.restore(); return }
                    self?.countdown = remaining
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                }
            }
        }
    }

    private func waitFor(id: CGDirectDisplayID, test: (VideoSetting) -> Bool) async -> Bool {
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(200))
            if let state = backend.status(), state.id == id && test(state.current) { return true }
        }
        return false
    }
    private func match(_ goal: VideoSetting, id: CGDirectDisplayID) async -> Bool {
        guard let actual = backend.status(), actual.id == id else { return false }
        if actual.current.mode != goal.mode {
            guard backend.setMode(goal.mode, id: id, commit: false),
                  await waitFor(id: id, test: { $0.mode == goal.mode }) else { return false }
        }
        if let wanted = goal.hdr, backend.status()?.current.hdr != wanted {
            guard backend.setHDR(wanted, id: id) else { return false }
        }
        return await waitFor(id: id, test: { $0 == goal })
    }

    func keep() {
        guard let trial, let draft, operation == nil, countdown > 0 else { return }
        ticker?.cancel()
        countdown = 0
        operation = "正在保留设置…"
        Task {
            guard backend.status()?.current == draft, backend.status()?.id == trial.id else {
                await revert(error: true); return
            }
            let committingMode = trial.current.mode != draft.mode
            if committingMode {
                guard backend.setMode(draft.mode, id: trial.id, commit: true) else {
                    await revert(error: true); return
                }
            }
            guard await waitFor(id: trial.id, test: { $0 == draft }), !abortRequested else {
                await revert(error: !abortRequested, undoCommit: committingMode); return
            }
            finish("显示设置已保留", error: false)
        }
    }
    func restore() {
        guard active else { return }
        abortRequested = true
        guard operation == nil else { return }
        ticker?.cancel()
        countdown = 0
        operation = "正在还原…"
        Task { await revert(error: false) }
    }
    private func revert(error: Bool, undoCommit: Bool = false) async {
        guard let trial else { return }
        operation = "正在还原…"
        var pendingCommit = undoCommit
        for attempt in 0..<3 {
            if attempt != 0 { try? await Task.sleep(for: .milliseconds(500)) }
            // A mode accepted for future sessions must be rolled back with the
            // same scope if the post-commit check fails or the app exits.
            if pendingCommit, backend.status()?.id == trial.id {
                pendingCommit = !backend.setMode(trial.current.mode, id: trial.id, commit: true)
            }
            if await match(trial.current, id: trial.id), !pendingCommit {
                finish(error ? "新设置未生效，已还原" : "已还原显示设置", error: error)
                return
            }
        }
        finish("未能确认还原，请检查系统显示设置", error: true)
    }
    private func finish(_ text: String, error: Bool) {
        ticker?.cancel()
        ticker = nil
        trial = nil
        operation = nil
        countdown = 0
        info = backend.status()
        draft = info?.current
        failed = error
        message = text
        finished?()
    }
}
