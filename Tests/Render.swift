// Render the actual views offscreen. No hardware access and no real preferences.
import SwiftUI

func kc_connected() -> Int32 { fatalError() }
func kc_read(_ code: Int32, _ v: inout Int32, _ limit: inout Int32) -> Int32 { fatalError() }
func kc_write(_ code: Int32, _ v: Int32) -> Int32 { fatalError() }

struct Sample: Transport {
    let online: Bool
    let mode: Int
    func input() -> InputSource? { .dp1 }
    func connected() -> Bool { online }
    func read(_ k: Control) -> Int? {
        [.brightness: 8, .contrast: 50, .sharpness: 2, .mode: mode, .red: 49, .green: 50, .blue: 45][k]
    }
    func write(_ key: Control, _ v: Int) -> Bool { fatalError() }
}

@main @MainActor
struct Render {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        NSImage(contentsOfFile: "Resources/Monitor.png")?.setName("Monitor")
        Task {
            var reference: CGSize?
            for name in ["picture", "color", "custom", "empty", "presets", "save", "disconnected", "dark", "video", "automatic", "video-dark", "automatic-dark", "input", "pending", "preview", "bad-time", "active", "manual", "unavailable", "no-hdr", "approval", "login-error", "login-only", "login-offline"] {
                let port = Sample(online: !["disconnected","unavailable","login-offline"].contains(name), mode: name == "custom" ? 11 : 1)
                let folder = URL(filePath: ".build/tests/\(UUID().uuidString)")
                let file = folder.appending(path: "P27D.json")
                defer { try? FileManager.default.removeItem(at: folder) }
                let backend = SimVideo()
                backend.offline = name == "unavailable"
                if name == "no-hdr" { backend.current.hdr = nil }
                var plan = LightSchedule()
                let now = Calendar.current.date(bySettingHour: 21, minute: 5, second: 0, of: Date())!
                if ["active", "manual"].contains(name) {
                    plan.enabled = true
                    if name == "active" { plan.night.brightness = 8 }
                    try! ScheduleRecord(settings: plan, appliedAt: plan.phase(at: now).start)
                        .save(folder.appending(path: "Schedule.json"))
                }
                let service = SimLogin()
                if ["active", "automatic-dark", "login-only", "login-offline"].contains(name) { service.status = .enabled }
                if name == "approval" { service.status = .requiresApproval }
                let model = PanelModel(display: Display(port: port), file: file, video: VideoController(backend: backend),
                                       login: LoginItem(service: service))
                if name == "login-error" { service.fail = true; model.login.setEnabled(true) }
                model.now = { now }
                model.refresh()
                while model.busy { try? await Task.sleep(for: .milliseconds(30)) }
                if name == "presets" {
                    model.save("我的日常设置")
                    model.save("长名称测试一二三四五六七八九十一二三四五六七八九")
                }
                var tab: Tab = ["color", "custom"].contains(name) ? .color :
                    (["empty", "presets"].contains(name) ? .presets : .picture)
                if ["video","video-dark","input","pending","preview","unavailable","no-hdr"].contains(name) { tab = .display }
                if ["automatic","automatic-dark","bad-time","active","manual","approval"].contains(name) || name.hasPrefix("login-") { tab = .automatic }
                if name == "pending" || name == "preview" {
                    model.video.select(rate: 144000)
                    model.video.select(hdr: true)
                }
                if name == "preview" {
                    model.video.preview()
                    try? await Task.sleep(for: .milliseconds(650))
                }
                if name == "automatic-dark" { plan.enabled = true; plan.warmNight = true }
                if name == "bad-time" { plan.night.minute = plan.day.minute }
                let panel = Panel(model: model, tab: tab, naming: name == "save",
                                  pending: name == "input" ? .hdmi1 : nil, editPlan: plan)
                let view = NSHostingView(rootView: panel)
                let w = NSWindow(contentRect: .init(origin: .zero, size: view.fittingSize),
                                 styleMask: .borderless, backing: .buffered, defer: false)
                w.appearance = NSAppearance(named: name.hasSuffix("dark") ? .darkAqua : .aqua)
                w.contentView = view
                w.setContentSize(view.fittingSize)
                w.displayIfNeeded()
                try? await Task.sleep(for: .milliseconds(120))
                let rect = view.bounds
                if reference == nil { reference = rect.size }
                precondition(rect.width == 368 && rect.height <= reference!.height && rect.height < 480)
                let rep = view.bitmapImageRepForCachingDisplay(in: rect)!
                view.cacheDisplay(in: rect, to: rep)
                try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: ".build/tests/\(name).png"))
                print("✓",name,rect.size)
            }
            application.terminate(nil)
        }
        application.run()
    }
}
