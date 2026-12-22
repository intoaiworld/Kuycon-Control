import SwiftUI

/// Measure the entire panel once, then keep a stable outer frame while DDC reads,
/// tabs and focus change. Only exceptionally small desktops require scrolling.
private struct PanelSurface: View {
    let model: PanelModel
    let idealSize: CGSize
    @Environment(\.colorScheme) private var appearance

    var body: some View {
        GeometryReader { geometry in
            let narrow = geometry.size.width < idealSize.width
            let short = geometry.size.height < idealSize.height
            if narrow || short {
                ScrollView(narrow && short ? [.horizontal, .vertical] : (short ? .vertical : .horizontal)) {
                    Panel(model: model).frame(width: idealSize.width, height: idealSize.height)
                }
            } else {
                Panel(model: model)
            }
        }
        .background(appearance == .light ? Color.white : Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous)
            .strokeBorder(.primary.opacity(0.12), lineWidth: 0.75))
    }
}

@MainActor
final class ControlWindow: NSPanel {
    private let idealSize: CGSize
    private weak var anchor: NSStatusBarButton?
    private var anchorX: CGFloat?
    private var screenID: CGDirectDisplayID?
    private var session = 0

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(model: PanelModel) {
        let natural = NSHostingView(rootView: Panel(model: model)).fittingSize
        idealSize = CGSize(width: ceil(natural.width), height: ceil(natural.height))
        super.init(contentRect: CGRect(origin: .zero, size: idealSize),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        let view = NSHostingView(rootView: PanelSurface(model: model, idealSize: idealSize))
        view.sizingOptions = []
        contentView = view
        title = "Kuycon Control"
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        animationBehavior = .none
    }

    private func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID
    }

    func present(from button: NSStatusBarButton, click: NSPoint?) {
        anchor = button
        let statusWindow = button.window
        let rect = statusWindow?.convertToScreen(button.convert(button.bounds, to: nil))
        let screens = NSScreen.screens
        let hit = click.flatMap { p in screens.first { $0.frame.contains(p) } }
        let byIcon = rect.flatMap { r in screens.first { $0.frame.contains(NSPoint(x: r.midX, y: r.midY)) } }
        guard let display = hit ?? byIcon ?? statusWindow?.screen ?? NSScreen.main ?? screens.first else { return }
        screenID = displayID(display)
        if let r = rect, display.frame.minX <= r.midX, r.midX < display.frame.maxX,
           click.map({ abs($0.x - r.midX) <= max(r.width, 40) }) ?? true {
            anchorX = r.midX
        } else {
            anchorX = click?.x ?? display.visibleFrame.maxX
        }
        guard place() else { dismiss(); return }
        session += 1
        let current = session
        button.highlight(true)
        makeKeyAndOrderFront(nil)
        // Re-evaluate the safe area after AppKit finishes opening or revealing
        // a hidden menu bar. Never apply a stale correction to a later opening.
        for delay in [0.0, 0.25] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.session == current, self.isVisible else { return }
                self.refit()
            }
        }
    }

    private func place() -> Bool {
        guard let display = NSScreen.screens.first(where: { displayID($0) == screenID }) else { return false }
        let bar = max(NSStatusBar.system.thickness, display.safeAreaInsets.top,
                      min(64, anchor?.bounds.height ?? 0), 30)
        guard let target = WindowPlacement.frame(screen: display.frame, visible: display.visibleFrame,
                menuHeight: bar, anchorX: anchorX ?? display.visibleFrame.maxX,
                content: idealSize) else { return false }
        if frame != target { setFrame(target, display: true, animate: false) }
        contentView?.layoutSubtreeIfNeeded()
        return true
    }

    func refit() {
        if isVisible && !place() { dismiss() }
    }

    func dismiss() {
        session += 1
        anchor?.highlight(false)
        orderOut(nil)
    }

    override func cancelOperation(_ sender: Any?) { dismiss() }

    override func resignKey() {
        super.resignKey()
        let current = session
        DispatchQueue.main.async { [weak self] in
            guard let self, self.session == current, self.isVisible, !self.isKeyWindow else { return }
            self.dismiss()
        }
    }
}
