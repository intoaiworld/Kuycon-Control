import Foundation

// Do not import the C bridge in this target. Any accidental use of Hardware
// fails here, before a system display service can be reached.
func kc_connected() -> Int32 { fatalError("测试不能访问真实显示器") }
func kc_read(_ code: Int32, _ v: inout Int32, _ limit: inout Int32) -> Int32 {
    fatalError("测试不能访问真实显示器")
}
func kc_write(_ code: Int32, _ v: Int32) -> Int32 { fatalError("测试不能访问真实显示器") }

private let original: Values = [
    .brightness: 8, .contrast: 50, .sharpness: 2, .mode: 1,
    .red: 49, .green: 50, .blue: 45
]
private let custom: Values = [
    .brightness: 18, .contrast: 40, .sharpness: 3, .mode: 11,
    .red: 43, .green: 53, .blue: 47
]

private final class SimulatedDisplay: Transport, @unchecked Sendable {
    struct State {
        var values = original
        var online = true
        var source: InputSource? = .dp1
        var switchCount = 0
        var unconfirmedSwitch = false
        var misses: [Control: Int] = [:]
        var disconnectOnRead: Control?
        var ignore: Control?
        var leaveCustomAfterGain = false
        var resetBrightnessOnMode = false
        var writes: [Control] = []
        var reads: [Control: Int] = [:]
    }
    private let lock = NSLock()
    private var state = State()
    func edit<T>(_ body: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }
    var current: State { edit { $0 } }
    func connected() -> Bool { current.online }
    func input() -> InputSource? { current.source }
    func selectInput(_ source: InputSource) -> Bool {
        edit { state in
            state.switchCount += 1
            if state.unconfirmedSwitch { state.source = nil } else { state.source = source }
            return true
        }
    }
    func read(_ key: Control) -> Int? {
        edit { state in
            state.reads[key, default: 0] += 1
            if state.disconnectOnRead == key { state.online = false }
            guard state.online else { return nil }
            if state.misses[key, default: 0] > 0 {
                state.misses[key, default: 0] -= 1
                return nil
            }
            return state.values[key]
        }
    }
    func write(_ key: Control, _ v: Int) -> Bool {
        edit { state in
            state.writes.append(key)
            guard state.online else { return false }
            if state.ignore == key { return true }
            // This simulated panel resets gains and contrast on every mode switch.
            if key == .mode {
                for k in Control.colors { state.values[k] = 50 }
                state.values[.contrast] = 35
                if state.resetBrightnessOnMode { state.values[.brightness] = 67 }
            }
            if key.isGain && state.leaveCustomAfterGain {
                state.values[.mode] = 1
                state.values[.blue] = 27
            }
            state.values[key] = v
            return true
        }
    }
}

private struct Failure: Error, CustomStringConvertible {
    let description: String
}
private func check(_ success: Bool, _ detail: String, line: Int = #line) throws {
    if !success { throw Failure(description: "第 \(line) 行，\(detail)") }
}

@MainActor
private func settle(_ model: PanelModel) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while model.busy {
        try check(ContinuousClock.now < deadline, "等待界面同步超时")
        try await Task.sleep(for: .milliseconds(5))
    }
}

@main @MainActor
private struct OfflineTests {
    struct Context {
        let port: SimulatedDisplay
        let display: Display
        let file: URL
        @MainActor func panel() async throws -> PanelModel {
            let model = PanelModel(display: display, file: file, video: VideoController(backend: SimVideo()), login: LoginItem(service: SimLogin()))
            model.refresh()
            try await settle(model)
            return model
        }
    }
    static var total = 0
    static var failures = 0
    static func run(_ name: String, _ test: @MainActor (Context) async throws -> Void) async {
        total += 1
        let port = SimulatedDisplay()
        let temp = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appending(path: ".build/tests/\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            try await test(Context(port: port, display: Display(port: port),
                                   file: temp.appending(path: "P27D.json")))
            print("✓ \(name)")
        } catch {
            failures += 1
            print("✗ \(name)　\(error)")
        }
    }

    static func date(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }
    static func waitFor(_ ready: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(8)
        while !ready() {
            try check(ContinuousClock.now < end, "超时")
            try await Task.sleep(for: .milliseconds(20))
        }
    }
    static func main() async {
        await run("七项参数的边界和离散色温值") { c in
            for key in Control.allCases {
                for value in -1...101 {
                    let allowed = key == .mode ? [1,2,4,5,6,8,11].contains(value)
                        : (0...(key == .sharpness ? 4 : 100)).contains(value)
                    try check(key.accepts(value) == allowed, "\(key) 错判 \(value)")
                }
            }
            for (key, value) in [(Control.mode, 7), (.brightness, -1), (.sharpness, 5), (.contrast, 101)] {
                let r = await c.display.adjust(key, to: value, previous: original)
                try check(r.warning != nil && r.values == original, "越界写入没有提示")
            }
            try check(c.port.current.writes.isEmpty, "请求越界仍触发写入")
        }
        await run("断开、中途断线和重新连接") { c in
            c.port.edit { $0.online = false }
            let p = try await c.panel()
            try check(!p.online && p.hasError && !p.canSave && !p.canAdjust, "断开后按钮仍可用")
            p.change(.brightness, 42)
            p.apply(custom)
            try check(!p.busy && c.port.current.writes.isEmpty, "离线仍尝试写入")
            c.port.edit { $0.online = true; $0.disconnectOnRead = .mode }
            p.refresh()
            try await settle(p)
            try check(!p.online && p.values.isEmpty && p.library.initial == nil, "断线后仍保留部分参数")
            c.port.edit { $0.online = true; $0.disconnectOnRead = nil }
            p.refresh()
            try await settle(p)
            try check(p.online && p.values == original && p.library.initial == original, "重连失败")
        }
        await run("读取失败自动重试，缺失参数不能保存") { c in
            c.port.edit { $0.misses = [.brightness: 1, .blue: 2] }
            let p = try await c.panel()
            try check(p.value(.brightness) == 8 && c.port.current.reads[.brightness] == 2, "未重试")
            try check(p.value(.blue) == nil && p.hasError && !p.canSave && !p.save("残缺"), "保存了残缺预设")
            try check(p.library.initial == nil, "初始值不完整")
            p.change(.brightness, 9)
            p.temperature(11)
            try check(!p.canAdjust && !p.busy && c.port.current.writes.isEmpty, "不可在初始读取不完整时调节")
        }
        await run("写入被忽略会还原界面、停止队列") { c in
            let p = try await c.panel()
            c.port.edit { $0.ignore = .brightness }
            p.change(.brightness, 9)
            p.change(.contrast, 65)
            try await settle(p)
            try check(p.hasError && p.value(.brightness) == 8 && p.value(.contrast) == 50, "界面残留了未生效的值")
            try check(c.port.current.writes == [.brightness], "遇到错误后还在写")
        }
        await run("连续调节合并到最后一次，等待中的刷新不会丢失") { c in
            let p = try await c.panel()
            for n in 10...90 { p.change(.brightness, n) }
            p.change(.sharpness, 0)
            p.change(.contrast, 65)
            p.change(.contrast, 50)
            p.refresh()
            try check(!p.canSave && !p.canClose && p.value(.brightness) == 90, "调节中状态错误")
            try await settle(p)
            let s = c.port.current
            try check(s.writes == [.brightness, .sharpness], "写入次数或顺序错误")
            try check(p.values == s.values && p.value(.brightness) == 90 && p.value(.sharpness) == 0, "最终参数不符")
            try check(s.reads[.green] == 2 && p.canClose, "丢失刷新请求")
        }
        await run("色温切换重读联动参数，自定义模式才能改颜色") { c in
            let p = try await c.panel()
            p.change(.red, 25)
            p.temperature(3)
            try check(!p.busy && c.port.current.writes.isEmpty, "不该调整颜色")
            p.temperature(11)
            try await settle(p)
            try check(p.values.customColor && p.value(.red) == 50 && p.value(.contrast) == 35, "联动参数未刷新")
            p.change(.red, 44)
            try await settle(p)
            try check(p.value(.red) == 44 && c.port.current.writes == [.mode, .red], "自定义颜色写入失败")
            c.port.edit { $0.values[.mode] = 1 }
            p.change(.green, 23)
            try await settle(p)
            try check(p.hasError && !p.values.customColor && c.port.current.writes == [.mode, .red], "外部切换色温后误写")
        }
        await run("写入颜色时设备退出自定义模式") { c in
            c.port.edit { $0.values = custom; $0.leaveCustomAfterGain = true }
            let p = try await c.panel()
            p.change(.red, 44)
            p.change(.brightness, 21)
            try await settle(p)
            try check(p.hasError && p.values == c.port.current.values && c.port.current.writes == [.red],
                      "模式变化后未重新同步并停止队列")
        }
        await run("预设命名、保存、重载、删除和初始值保留") { c in
            let p = try await c.panel()
            try check(!p.save("　") && !p.save("初始设置") && !p.save(String(repeating: "白", count: 25)), "允许非法名称")
            try check(p.save("  办公  ") && !p.save("办公"), "名称清理或重名检测失败")
            let id = p.library.presets[0].id
            c.port.edit { $0.values = custom }
            let next = try await c.panel()
            try check(next.library.initial == original && next.library.presets == p.library.presets, "重新加载丢失数据")
            try check(next.library.presets[0].values == original, "旧预设随显示器变化")
            next.remove(id)
            let saved = try Library.load(c.file)
            try check(saved.presets.isEmpty && saved.initial == original, "删除预设后初始值不正确")
        }
        await run("应用自定义预设，先切色温再恢复颜色和画面") { c in
            let p = try await c.panel()
            p.apply(custom)
            try await settle(p)
            try check(!p.hasError && p.values == custom && c.port.current.values == custom, "预设没生效")
            let writes = c.port.current.writes
            try check(writes == [.mode, .red, .green, .blue, .brightness, .contrast, .sharpness], "恢复顺序错误")
            p.apply(custom)
            try await settle(p)
            try check(c.port.current.writes == writes, "重复应用产生多余写入")
            p.apply(original)
            try await settle(p)
            try check(p.values.matches(original) && !p.hasError, "恢复初始设置失败")
            try check(!c.port.current.writes.dropFirst(writes.count).contains(where: { $0.isGain }), "非自定义模式写入颜色")
        }
        await run("残缺预设拒绝应用，应用途中未确认即停止") { c in
            var incomplete = custom
            incomplete[.blue] = nil
            let bad = await c.display.apply(incomplete)
            try check(bad.warning != nil && c.port.current.writes.isEmpty, "忽略了预设缺项")
            c.port.edit { $0.ignore = .green }
            let result = await c.display.apply(custom)
            try check(result.warning != nil && result.values == c.port.current.values, "失败后没有据实回读")
            try check(c.port.current.writes == [.mode, .red, .green], "忽略失败继续写入后续参数")
        }
        await run("损坏或越界的预设文件保留原文") { c in
            var bad = original
            bad[.brightness] = 101
            try Library(initial: bad).store(c.file)
            let before = try Data(contentsOf: c.file)
            let p = try await c.panel()
            try check(p.hasError && !p.canSave && !p.save("覆盖"), "未阻止覆盖损坏文件")
            try check(try Data(contentsOf: c.file) == before, "损坏文件被改写")
        }
        await run("白天、夜间、跨午夜和相同时间校验") { _ in
            var s = LightSchedule()
            for (t, night) in [(date(21, 7, 59, 59), true), (date(21, 8, 0), false), (date(21, 19, 59, 59), false),
                              (date(21, 20, 0), true), (date(22, 0, 0), true), (date(22, 8, 0, 1), false)] {
                let phase = s.phase(at: t)
                try check(phase.night == night && phase.start <= t && phase.next > t, "时段判断异常 \(t) \(phase)")
            }
            try check(s.phase(at: date(22, 2, 0)).start == date(21, 20, 0), "跨午夜有多次触发")
            s.day.minute = 22*60
            s.night.minute = 6*60
            try check(!s.phase(at: date(22, 3, 0)).night && s.phase(at: date(22, 10, 0)).night, "跨日作息不正确")
            s.day.minute = s.night.minute
            try check(!s.valid, "同一时刻不能设置两个动作")
        }
        await run("计划默认关闭，保存后立即应用，手调保持到下一时段") { c in
            let p = try await c.panel()
            var t = date(21, 19, 0)
            p.now = { t }
            var plan = LightSchedule()
            try check(!p.schedule.settings.enabled && c.port.current.writes.isEmpty, "首次启动有写入")
            plan.enabled = true
            try check(p.saveSchedule(plan), "保存失败")
            try await settle(p)
            try check(p.values[.brightness] == 25, "白天没有生效")
            p.change(.brightness, 31)
            try await settle(p)
            p.refresh()
            try await settle(p)
            try check(p.values[.brightness] == 31, "手动调整被自动覆盖")
            t = date(21, 20, 0)
            p.checkSchedule()
            try await settle(p)
            try check(p.values[.brightness] == 10 && c.port.current.writes == [.brightness,.brightness,.brightness], "夜间切换失败")
            t = date(22, 7, 30)
            p.checkSchedule()
            try check(!p.busy, "同一夜间不应重复调节")
            plan.enabled = false
            try check(p.saveSchedule(plan), "关闭失败")
            t = date(22, 8, 0)
            p.checkSchedule()
            try check(!p.busy && p.values[.brightness] == 10, "关闭后仍执行")
        }
        await run("夜间暖色，重启和唤醒后恢复白天原色温") { c in
            let p = try await c.panel()
            p.now = { date(21,22,0) }
            let plan = LightSchedule(enabled: true, warmNight: true)
            try check(p.saveSchedule(plan), "未保存")
            try await settle(p)
            try check(p.values[.mode] == 4 && p.values[.brightness] == 10, "暖色未生效")
            let next = PanelModel(display: c.display, file: c.file, video: VideoController(backend: SimVideo()), login: LoginItem(service: SimLogin()))
            next.now = { date(22, 3, 0) }
            next.refresh()
            try await settle(next)
            try check(c.port.current.writes == [.mode,.brightness,.contrast], "没有保护对比度，或重开重复执行")
            next.now = { date(22,9,30) }
            next.refresh()
            try await settle(next)
            try check(next.values[.brightness] == 25 && next.values[.mode] == 1, "没有恢复")
            try check(try Library.load(c.file).initial == original, "自动计划影响初始预设")
        }
        await run("夜间前记录最新自定义颜色，关闭后恢复且保留手调亮度") { c in
            let p = try await c.panel()
            var t = date(21,11,0)
            p.now = { t }
            var plan = LightSchedule(enabled: true, warmNight: true)
            try check(p.saveSchedule(plan), "未保存")
            try await settle(p)
            c.port.edit { $0.values = custom; $0.resetBrightnessOnMode = true }
            t = date(21,20,0)
            p.checkSchedule()
            try await settle(p)
            try check(p.schedule.beforeWarm == custom && p.values[.mode] == 4 &&
                      p.values[.contrast] == 40 && p.values[.brightness] == 10, "夜间丢失原有设置")
            p.change(.brightness, 16)
            try await settle(p)
            plan.enabled = false
            try check(p.saveSchedule(plan), "关闭失败")
            try await settle(p)
            var expected = custom
            expected[.brightness] = 16
            try check(p.values == expected && !p.hasPendingPlan, "没有恢复自定义颜色或手调亮度")
            let next = try await c.panel()
            try check(!next.hasPendingPlan && next.values == expected && next.library.initial == original, "重启覆盖设置")
        }
        await run("手动改色温后关闭暖色不强行覆盖") { c in
            let p = try await c.panel()
            p.now = { date(22, 2, 0) }
            try check(p.saveSchedule(LightSchedule(enabled: true, warmNight: true)), "暖色开启失败")
            try await settle(p)
            p.temperature(Temperature.cool.rawValue)
            try await settle(p)
            let baseline = c.port.current
            try check(p.saveSchedule(LightSchedule()), "关闭失败")
            try await settle(p)
            try check(c.port.current.writes == baseline.writes && p.values == baseline.values, "覆盖了手动设置")
        }
        await run("断开时关闭夜间暖色，重连后只恢复一次") { c in
            let p = try await c.panel()
            p.now = { date(22, 2, 0) }
            try check(p.saveSchedule(LightSchedule(enabled: true, warmNight: true)), "暖色开启失败")
            try await settle(p)
            c.port.edit { $0.online = false }
            p.refresh()
            try await settle(p)
            try check(p.saveSchedule(LightSchedule()) && p.hasPendingPlan, "丢失待恢复色温")
            c.port.edit { $0.online = true }
            let next = try await c.panel()
            try check(next.values[.mode] == 1 && next.values[.brightness] == 10 && !next.hasPendingPlan, "重连恢复失败")
            let count = c.port.current.writes.count
            next.refresh()
            try await settle(next)
            try check(count == c.port.current.writes.count, "重复恢复")
        }
        await run("损坏的计划文件保留原文，不写入显示器或影响预设") { c in
            let url = c.file.deletingLastPathComponent().appending(path: "Schedule.json")
            var plan = LightSchedule(enabled: true)
            plan.day.minute = plan.night.minute
            try ScheduleRecord(settings: plan).save(url)
            let contents = try Data(contentsOf: url)
            let p = try await c.panel()
            try check(p.invalidPlanFile && !p.saveSchedule(LightSchedule()) && p.canSave, "损坏的计划未隔离")
            try check(try Data(contentsOf: url) == contents && c.port.current.writes.isEmpty, "损坏文件触发操作")
        }
        await run("调节中遇到时间切换，断开后重新连接") { c in
            let p = try await c.panel()
            p.now = { date(21, 9, 0) }
            try check(p.saveSchedule(LightSchedule(enabled: true)), "未启用")
            try await settle(p)
            p.change(.brightness, 15)
            p.now = { date(21, 20, 1) }
            p.checkSchedule()
            try await settle(p)
            try check(p.values[.brightness] == 10, "忙时错过计划")
            c.port.edit { $0.online = false }
            p.now = { date(22, 8, 0) }
            p.checkSchedule()
            try await settle(p)
            try check(!p.online && p.planWarning != nil, "未识别离线")
            c.port.edit { $0.online = true }
            p.refresh()
            try await settle(p)
            try check(p.values[.brightness] == 25, "重连没有应用")
        }
        await run("亮度未确认不循环写入，手动重试成功") { c in
            let p = try await c.panel()
            p.now = { date(22, 8, 1) }
            c.port.edit { $0.ignore = .brightness }
            try check(p.saveSchedule(LightSchedule(enabled: true)), "未启用")
            try await settle(p)
            p.checkSchedule()
            try check(p.planWarning != nil && c.port.current.writes == [.brightness], "失败后重写")
            c.port.edit { $0.ignore = nil }
            p.retrySchedule()
            try await settle(p)
            try check(p.values[.brightness] == 25 && p.planWarning == nil, "重试不成功")
        }
        await run("输入源先验证，未确认时不重试，不修改预设") { c in
            let p = try await c.panel()
            try check(p.input == .dp1, "输入源错误")
            p.switchInput(from: .hdmi2, to: .hdmi1)
            p.switchInput(from: .dp1, to: .dp1)
            try check(!p.busy && c.port.current.switchCount == 0, "误切换")
            p.switchInput(from: .dp1, to: .hdmi2)
            try await settle(p)
            try check(p.input == .hdmi2 && c.port.current.switchCount == 1, "切换失败")
            c.port.edit { $0.unconfirmedSwitch = true }
            p.switchInput(from: .hdmi2, to: .dp2)
            try await settle(p)
            try check(p.hasError && p.input == nil && c.port.current.switchCount == 2 && c.port.current.writes.isEmpty, "错误处理")
        }
        await run("预览超时会恢复分辨率、刷新率和 HDR") { _ in
            let b = SimVideo()
            let original = b.current
            let video = VideoController(backend: b, timeout: 1)
            video.select(size: SimVideo.wide)
            video.select(rate: 144000)
            video.select(hdr: true)
            try check(b.changes == 0 && video.dirty, "未试用就修改了设置")
            video.preview()
            try await waitFor { video.countdown > 0 }
            try check(b.current == video.draft && b.commitCount == 0, "试用行为不符")
            try await waitFor { !video.active }
            try check(b.current == original && video.dirty == false && !video.failed, "超时未还原")
        }
        await run("保留设置与手动还原") { _ in
            let b = SimVideo()
            let video = VideoController(backend: b)
            video.select(rate: 123456)
            try check(!video.dirty, "接受无效刷新率")
            video.select(rate: 144000)
            video.preview()
            try await waitFor { video.countdown > 0 }
            video.keep()
            try await waitFor { !video.active }
            try check(b.current.mode.milliHz == 144000 && b.commitCount == 1, "未保留")
            video.select(hdr: true)
            video.preview()
            try await waitFor { video.countdown > 0 }
            video.restore()
            try await waitFor { !video.active }
            try check(b.current.hdr == false && b.current.mode.milliHz == 144000, "手动还原失败")
        }
        await run("切换失败回退，模式过期或换设备时拒绝应用") { _ in
            let b = SimVideo()
            let original = b.current
            let video = VideoController(backend: b)
            b.allowHDR = false
            video.select(hdr: true)
            video.select(rate: 60000)
            video.preview()
            try await waitFor { !video.active }
            try check(video.failed && b.current == original, "部分失败未复原")
            video.select(rate: 144000)
            b.id = 99
            video.preview()
            try check(video.failed && b.current == original && !video.active, "向新显示器写入")
        }
        await run("试用过程中退出，回退失败保护与忙时阻止其他写入") { c in
            let b = SimVideo()
            let original = b.current
            let video = VideoController(backend: b)
            let p = PanelModel(display: c.display, file: c.file, video: video, login: LoginItem(service: SimLogin()))
            p.refresh()
            try await settle(p)
            video.select(rate: 60000)
            video.preview()
            try check(!p.canClose && !p.canAdjust && !p.canSave, "试用时按钮未锁定")
            p.change(.brightness, 55)
            p.switchInput(from: .dp1, to: .hdmi2)
            video.restore()
            try await waitFor { !p.busy }
            try check(b.current == original && c.port.current.writes.isEmpty && c.port.current.switchCount == 0, "退出时出错")
            b.allowPermanent = false
            video.select(rate: 144000)
            video.preview()
            try await waitFor { video.countdown > 0 }
            video.keep()
            try await waitFor { !p.busy }
            try check(b.current == original && video.failed, "不能永久保留时未还原")
        }
        await run("保留后显示器自行改变 HDR，回退本次与已保存的显示模式") { _ in
            let b = SimVideo()
            b.changeHDROnCommit = true
            let initial = b.current
            let video = VideoController(backend: b)
            video.select(rate: 144000)
            video.preview()
            try await waitFor { video.countdown > 0 }
            video.keep()
            try await waitFor { !video.active }
            try check(video.failed && b.storedMode == initial.mode && b.current == initial && b.commitCount == 2,
                      "没有撤销失败的永久设置")
        }
        await run("登录项开关只操作一次，尊重系统设置中的更改") { _ in
            let mac = SimLogin()
            let item = LoginItem(service: mac)
            try check(!item.enabled && mac.registrations == 0, "程序启动时擅自注册")
            item.setEnabled(true)
            item.setEnabled(true)
            try check(item.enabled && mac.registrations == 1 && item.failure == nil, "重复注册")
            let reopened = LoginItem(service: mac)
            try check(reopened.enabled, "重新打开没有读取系统状态")
            mac.status = .notRegistered
            reopened.refresh()
            try check(!reopened.enabled && mac.registrations == 1, "忽略了系统关闭")
            mac.status = .enabled
            reopened.refresh()
            reopened.setEnabled(false)
            reopened.setEnabled(false)
            try check(!reopened.enabled && mac.removals == 1, "注销异常")
        }
        await run("待允许或注册失败时开关不误报，系统确认后更新") { _ in
            let mac = SimLogin()
            let item = LoginItem(service: mac)
            mac.fail = true
            item.setEnabled(true)
            try check(item.failure != nil && !item.enabled, "错误显示为开启")
            mac.fail = false
            mac.afterRegister = .requiresApproval
            item.setEnabled(true)
            try check(item.needsApproval && !item.enabled && item.failure == nil, "没有识别待允许")
            item.setEnabled(true)
            try check(mac.settingsVisits == 1 && mac.registrations == 2, "反复注册或没有指引")
            mac.status = .enabled
            item.refresh()
            try check(item.enabled && !item.needsApproval, "允许后未更新")
            mac.fail = true
            item.setEnabled(false)
            try check(item.enabled && item.failure != nil, "关闭失败应保留真实状态")
        }
        await run("未接显示器也能设置登录项，不更改画面或亮度计划") { c in
            c.port.edit { $0.online = false }
            let url = c.file.deletingLastPathComponent().appending(path: "Schedule.json")
            try ScheduleRecord(settings: LightSchedule(enabled: true)).save(url)
            let originalData = try Data(contentsOf: url)
            let p = try await c.panel()
            p.login.setEnabled(true)
            try check(p.login.enabled && !p.online && p.schedule.settings.enabled, "开关与屏幕连接状态耦合")
            p.login.setEnabled(false)
            try check(try Data(contentsOf: url) == originalData && c.port.current.writes.isEmpty, "误改亮度计划")
        }
        await run("登录时外接屏稍后就绪，未打开面板也能补上本时段") { c in
            let url = c.file.deletingLastPathComponent().appending(path: "Schedule.json")
            try ScheduleRecord(settings: LightSchedule(enabled: true), appliedAt: date(21,20,0)).save(url)
            c.port.edit { $0.online = false }
            let mac = SimLogin()
            mac.status = .enabled
            let p = PanelModel(display: c.display, file: c.file, video: VideoController(backend: SimVideo()),
                               login: LoginItem(service: mac))
            p.now = { date(22, 8, 5) }
            p.connect(retryDelays: [.milliseconds(120), .milliseconds(120), .milliseconds(120)])
            try await settle(p)
            try check(!p.online && c.port.current.writes.isEmpty, "离线时执行")
            c.port.edit { $0.online = true; $0.misses = [.brightness: 2] }
            try await waitFor { p.values[.brightness] == 25 && !p.busy }
            try await Task.sleep(for: .milliseconds(200))
            try check(c.port.current.writes == [.brightness] && p.login.enabled && mac.registrations == 0,
                      "启动补做动作重复或重新注册了登录项")
        }
        await run("同一时段重启保留手调亮度，不用开启面板") { c in
            let url = c.file.deletingLastPathComponent().appending(path: "Schedule.json")
            try ScheduleRecord(settings: LightSchedule(enabled: true), appliedAt: date(21,20,0)).save(url)
            c.port.edit { $0.values[.brightness] = 14 }
            let p = PanelModel(display: c.display, file: c.file, video: VideoController(backend: SimVideo()),
                               login: LoginItem(service: SimLogin()))
            p.now = { date(22, 1, 30) }
            p.connect(retryDelays: [.milliseconds(45)])
            try await settle(p)
            try await Task.sleep(for: .milliseconds(80))
            try check(p.values[.brightness] == 14 && c.port.current.writes.isEmpty, "覆盖同一时段内的手调亮度")
            p.now = { date(22, 8, 0) }
            p.checkSchedule()
            try await settle(p)
            try check(p.values[.brightness] == 25, "没有自动切换到下一时段")
        }
        print("\(total - failures)/\(total) 项离线测试通过")
        if failures > 0 { exit(1) }
    }
}
