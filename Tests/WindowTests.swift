import SwiftUI

// Exercise the real window on the current screen without accessing any monitor.
func kc_connected() -> Int32 { fatalError() }
func kc_read(_ code: Int32, _ v: inout Int32, _ limit: inout Int32) -> Int32 { fatalError() }
func kc_write(_ code: Int32, _ v: Int32) -> Int32 { fatalError() }
private struct StubDisplay: Transport {
    func connected() -> Bool { true }
    func read(_ k: Control) -> Int? {
        [.brightness: 8, .contrast: 50, .sharpness: 2, .mode: 1, .red: 49, .green: 50, .blue: 45][k]
    }
    func write(_ key: Control, _ v: Int) -> Bool { fatalError() }
}

@main @MainActor
enum WindowTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task {
            let screen = NSScreen.screens.first!
            let folder = URL(filePath: ".build/tests/\(UUID().uuidString)")
            let file = folder.appending(path: "P27D.json")
            let model = PanelModel(display: Display(port: StubDisplay()), file: file, video: VideoController(backend: SimVideo()), login: LoginItem(service: SimLogin()))
            let panel = ControlWindow(model: model)
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
            let button = NSStatusBarButton(frame: CGRect(x: 0, y: 0, width: 28, height: 30))
            let holder = NSWindow(contentRect: CGRect(x: screen.frame.midX, y: screen.frame.maxY + 111,
                                                   width: 28, height: 30), styleMask: .borderless, backing: .buffered, defer: false)
            holder.contentView = button
            holder.setFrameOrigin(NSPoint(x: screen.frame.midX, y: screen.frame.maxY + 111))
            var repeatFrame: CGRect?
            var openings = 0
            for _ in 0..<3 {
                for x in [nil, screen.frame.minX + 1, screen.frame.midX, screen.frame.maxX - 1] as [CGFloat?] {
                    let click = x.map { CGPoint(x: $0, y: screen.frame.maxY - 5) }
                    model.refresh()
                    panel.present(from: button, click: click)
                    let initial = panel.frame
                    precondition(panel.isVisible && screen.visibleFrame.contains(initial))
                    precondition(initial.maxY <= screen.visibleFrame.maxY - 8)
                    if x == nil {
                        if let repeatFrame { precondition(repeatFrame == initial) }
                        repeatFrame = initial
                    }
                    try? await Task.sleep(for: .milliseconds(45))
                    precondition(panel.frame == initial)
                    precondition(panel.contentView!.bounds.size == panel.frame.size)
                    panel.dismiss()
                    precondition(!panel.isVisible)
                    openings += 1
                }
            }
            try? await Task.sleep(for: .milliseconds(300))
            precondition(!panel.isVisible)
            try? FileManager.default.removeItem(at: folder)
            print("✓ \(openings) 次透明面板打开、刷新、收起，含屏幕两边和偏移锚点，位置稳定")
            app.terminate(nil)
        }
        app.run()
    }
}
