import Foundation
import Observation

@Observable @MainActor
final class PanelModel {
    private let display: Display
    private let file: URL
    let video: VideoController
    let login: LoginItem
    @ObservationIgnored private var connectionCheck: Task<Void, Never>?
    private(set) var input: InputSource?
    private(set) var schedule = ScheduleRecord()
    private var planFile: URL { file.deletingLastPathComponent().appending(path: "Schedule.json") }
    private(set) var invalidPlanFile = false
    private(set) var planWarning: String?
    private var lastAttempt: Date?
    @ObservationIgnored var planUpdated: (() -> Void)?
    @ObservationIgnored var now: () -> Date = Date.init
    private var storageError = false
    private(set) var library = Library()
    private(set) var values = Values()
    private var staged = Values()
    private var queue: [Control] = []
    private var saving = false
    private var refreshAfterWork = false
    private(set) var activity: String?
    private(set) var warning: String?
    private(set) var note: String?
    private(set) var lastSync: Date?
    var busy: Bool { saving || activity != nil || video.active }
    var online: Bool { !values.isEmpty }
    var canSave: Bool { !busy && values.complete && !storageError }
    var status: String {
        if let activity { return activity }
        if saving { return "正在调节…" }
        if storageError { return "预设文件不可用，已保留原文件" }
        return warning ?? note ?? (online ? "已与显示器同步" : "等待连接")
    }
    var hasError: Bool { !busy && (warning != nil || storageError) }
    var canAdjust: Bool { online && library.initial != nil && activity == nil && !video.active }
    var canClose: Bool { !video.active && !saving && (activity == nil || activity == "正在读取…") }

    init(display: Display = Display(), file: URL = Library.fileURL, video: VideoController? = nil,
         login: LoginItem? = nil) {
        self.login = login ?? LoginItem()
        self.video = video ?? VideoController(backend: MacVideo())
        self.display = display
        self.file = file
        do { library = try Library.load(file) }
        catch { storageError = true }
        do { schedule = try ScheduleRecord.load(planFile) }
        catch { invalidPlanFile = true }
        self.video.finished = { [weak self] in
            guard let self else { return }
            self.refreshAfterWork = false
            self.refresh()
        }
    }

    func value(_ key: Control) -> Int? { staged[key] ?? values[key] }

    private func commit(_ next: Library) -> Bool {
        guard !storageError else { return false }
        do {
            try next.store(file)
            library = next
            return true
        } catch {
            warning = "预设未保存，请检查文件权限"
            return false
        }
    }
    private func receive(_ reading: Reading) {
        values = reading.values
        if let source = reading.input { input = source }
        if !online { input = nil }
        lastSync = .now
        warning = reading.warning
        note = nil
        if values.complete && library.initial == nil && !storageError {
            var next = library
            next.initial = values
            _ = commit(next)
        }
    }

    func refresh() {
        guard !busy else { refreshAfterWork = true; return }
        video.reload()
        activity = "正在读取…"
        Task {
            let state = await display.snapshot()
            input = state.input
            receive(state)
            finish()
        }
    }

    // A monitor can finish connecting after login or wake without an additional
    // screen notification. Retry only missing readings, never a rejected write.
    func connect(retryDelays: [Duration] = [.seconds(2), .seconds(4), .seconds(8), .seconds(16)]) {
        connectionCheck?.cancel()
        refresh()
        guard hasPendingPlan else { return }
        connectionCheck = Task { [weak self] in
            for delay in retryDelays {
                do { try await Task.sleep(for: delay) } catch { return }
                guard let self, !Task.isCancelled, self.hasPendingPlan, !self.values.complete else { return }
                if !self.busy { self.refresh() }
            }
        }
    }

    private func finish() {
        activity = nil
        saving = false
        if refreshAfterWork { refreshAfterWork = false; refresh() }
        else { checkSchedule() }
    }

    // Coalesce rapid movement and keep the newest value on screen until confirmed.
    func change(_ key: Control, _ value: Int) {
        guard canAdjust, values[key] != nil, key.accepts(value), key != .mode,
              !key.isGain || values.customColor else { return }
        staged[key] = value
        if !queue.contains(key) { queue.append(key) }
        guard !saving else { return }
        saving = true
        Task {
            try? await Task.sleep(for: .milliseconds(95))
            while !queue.isEmpty {
                let key = queue.removeFirst()
                guard let requested = staged[key] else { continue }
                if values[key] != requested {
                    receive(await display.adjust(key, to: requested, previous: values))
                    if warning != nil {
                        queue.removeAll()
                        staged.removeAll()
                        break
                    }
                }
                if !queue.contains(key) { staged.removeValue(forKey: key) }
            }
            finish()
        }
    }

    func temperature(_ value: Int) {
        guard canAdjust, !busy, values[.mode] != nil, value != values[.mode],
              Control.mode.accepts(value) else { return }
        activity = "正在切换色温…"
        Task {
            receive(await display.adjust(.mode, to: value, previous: values))
            finish()
        }
    }

    func apply(_ desired: Values) {
        guard canAdjust, !busy, desired.complete else { return }
        activity = "正在应用预设…"
        Task {
            receive(await display.apply(desired))
            if warning == nil { note = "已应用预设" }
            finish()
        }
    }

    func uniqueName(_ name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !n.isEmpty && n.count <= 24 && n != "初始设置" && !library.presets.contains { $0.name == n }
    }

    @discardableResult
    func save(_ name: String) -> Bool {
        guard canSave, uniqueName(name) else { return false }
        var next = library
        next.presets.insert(Preset(name: name.trimmingCharacters(in: .whitespacesAndNewlines), values: values), at: 0)
        guard commit(next) else { return false }
        note = "预设已保存到本机"
        return true
    }

    func remove(_ id: UUID) {
        var next = library
        next.presets.removeAll { $0.id == id }
        if commit(next) { note = "已删除预设" }
    }

    func switchInput(from: InputSource, to: InputSource) {
        guard online, !busy, !video.dirty, from == input, from != to else { return }
        video.reset()
        activity = "正在切换输入源…"
        Task {
            let result = await display.switchInput(from: from, to: to)
            warning = nil
            note = nil
            switch result {
            case .accepted: input = to; note = "已切换到 \(to.title)"
            case .unconfirmed:
                input = nil
                warning = "已发出指令，未确认切换结果"
            case .cancelled: warning = "未能切换，请刷新后重试"
            }
            finish()
        }
    }

    @discardableResult
    func saveSchedule(_ settings: LightSchedule) -> Bool {
        guard !busy, !invalidPlanFile, settings.valid else { return false }
        if settings.enabled && !canAdjust { return false }
        let next = ScheduleRecord(settings: settings, beforeWarm: schedule.beforeWarm)
        do { try next.save(planFile) }
        catch { planWarning = "计划保存失败，请检查文件权限"; return false }
        schedule = next
        lastAttempt = nil
        planWarning = nil
        warning = nil
        note = settings.enabled ? "计划已保存" : "已关闭自动调节"
        planUpdated?()
        checkSchedule()
        return true
    }

    var hasPendingPlan: Bool { schedule.settings.enabled || schedule.beforeWarm != nil }

    func checkSchedule() {
        let plan = schedule.settings
        guard hasPendingPlan, !busy, canAdjust, values.complete, !invalidPlanFile else { return }
        let phase = plan.phase(at: now())
        // A manual adjustment overrides the schedule until the *next* boundary,
        // even after reopening the menu, restarting the app or waking the Mac.
        guard schedule.appliedAt != phase.start, lastAttempt != phase.start else { return }
        let brightness = plan.enabled ? (phase.night ? plan.night : plan.day).brightness : nil
        runPeriod(phase, brightness: brightness, warming: plan.enabled && plan.warmNight && phase.night)
    }

    func retrySchedule() {
        guard !busy, hasPendingPlan else { return }
        lastAttempt = nil
        schedule.appliedAt = nil
        if !online { refresh() } else { checkSchedule() }
    }

    private func runPeriod(_ phase: LightSchedule.Phase, brightness: Int?, warming: Bool) {
        lastAttempt = phase.start
        planWarning = nil
        activity = "正在自动调节…"
        Task {
            let state = await display.snapshot()
            if warming && state.values.complete && state.values[.mode] != Temperature.warm.rawValue {
                var saved = schedule
                saved.beforeWarm = state.values
                do {
                    try saved.save(planFile)
                    schedule = saved
                } catch {
                    receive(state)
                    planWarning = "未能备份色温，已暂停本次调节"
                    finish()
                    return
                }
            }
            let result = await display.applyPeriod(from: state, brightness: brightness, warming: warming,
                                                   beforeWarm: schedule.beforeWarm)
            input = state.input
            receive(result)
            if result.warning == nil {
                if !warming { schedule.beforeWarm = nil }
                if schedule.settings.enabled {
                    schedule.appliedAt = phase.start
                    note = phase.night ? "已应用夜间设置" : "已应用白天设置"
                } else { note = "已关闭自动调节" }
                do { try schedule.save(planFile) }
                catch { planWarning = "无法保存执行记录" }
            } else {
                planWarning = result.warning
                if !state.values.complete { lastAttempt = nil }
            }
            finish()
        }
    }
}
