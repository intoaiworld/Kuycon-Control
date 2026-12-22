import SwiftUI

@main @MainActor
final class Application: NSObject, NSApplicationDelegate {
    let model = PanelModel()
    private var item: NSStatusItem!
    private var panel: ControlWindow?
    private var reconnect: Task<Void, Never>?
    private var nextAdjustment: Timer?

    static func main() {
        let app = NSApplication.shared
        let delegate = Application()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditingShortcuts()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = item.button else { return }
        button.image = MenuBarIcon.make()
        button.toolTip = "Kuycon Control · P27D"
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(hidePanel),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reconnectDisplay),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reconnectDisplay),
            name: NSWorkspace.screensDidWakeNotification, object: nil)
        model.planUpdated = { [weak self] in self?.armTimer() }
        model.video.presentPreview = { [weak self] in
            guard let self else { return }
            if let panel = self.panel, panel.isVisible { panel.refit() } else { self.show() }
        }
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: name, object: nil)
        }
        // Cold starts, including login, run the schedule with no window.
        armTimer()
        model.connect()
    }

    private func armTimer() {
        nextAdjustment?.invalidate()
        nextAdjustment = nil
        let plan = model.schedule.settings
        guard plan.enabled else { return }
        let now = Date()
        let next = plan.phase(at: now).next
        let fire = max(next.addingTimeInterval(0.3), now.addingTimeInterval(1))
        let timer = Timer(fire: fire, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.clockChanged() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        nextAdjustment = timer
    }
    @objc private func clockChanged() {
        armTimer()
        if model.schedule.settings.enabled {
            if model.values.complete { model.checkSchedule() } else { model.connect() }
        }
    }
    private func installEditingShortcuts() {
        let main = NSMenu()
        let app = NSMenu(title: "Kuycon Control")
        let edit = NSMenu(title: "编辑")
        for menu in [app, edit] {
            let item = NSMenuItem()
            main.addItem(item)
            item.submenu = menu
        }
        app.addItem(withTitle: "退出 Kuycon Control", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for (title, key, action) in [("剪切", "x", "cut:"), ("复制", "c", "copy:"),
                                    ("粘贴", "v", "paste:"), ("全选", "a", "selectAll:")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        NSApp.mainMenu = main
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.canClose { return .terminateNow }
        if model.video.active { model.video.restore() }
        Task {
            while !model.canClose { try? await Task.sleep(for: .milliseconds(60)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func reconnectDisplay() {
        panel?.refit()
        reconnect?.cancel()
        reconnect = Task {
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            panel?.refit()
            armTimer()
            model.connect()
        }
    }
    @objc private func hidePanel() {
        if let panel, panel.isVisible { panel.dismiss() }
    }
    @objc private func toggle() {
        if let panel, panel.isVisible { panel.dismiss(); return }
        let type = NSApp.currentEvent?.type
        let pointer = type == .leftMouseDown || type == .rightMouseDown
        show(click: pointer ? NSEvent.mouseLocation : nil)
    }
    private func show(click: NSPoint? = nil) {
        guard let button = item?.button else { return }
        model.login.refresh()
        if !model.busy { model.video.reload() }
        if !model.busy && (!model.online || Date().timeIntervalSince(model.lastSync ?? .distantPast) > 2) {
            model.refresh()
        }
        if panel == nil { panel = ControlWindow(model: model) }
        panel?.present(from: button, click: click)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
}
