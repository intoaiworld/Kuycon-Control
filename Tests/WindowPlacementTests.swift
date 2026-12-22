import Foundation
import CoreGraphics

@main
enum PlacementTests {
    static func main() {
        let content = CGSize(width: 368, height: 458)
        let full = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let desktop = CGRect(x: 0, y: 80, width: 1920, height: 970)
        let original = CGRect(x: 878, y: full.maxY + 111 - 483, width: 394, height: 483)
        precondition(!desktop.contains(original))
        let corrected = WindowPlacement.frame(screen: full, visible: desktop,
            menuHeight: 30, anchorX: 1050, content: content)!
        precondition(corrected == CGRect(x: 866, y: 584, width: 368, height: 458))
        print("✓ P27D 原始越界位置 -111 已排除，窗口顶边距屏幕顶部 38 点")
        var count = 0
        for bounds in [full,
            CGRect(x: -1440, y: -135, width: 1440, height: 900),
            CGRect(x: 1920, y: 0, width: 1200, height: 1920),
            CGRect(x: -500, y: 1080, width: 1280, height: 800),
            CGRect(x: -231, y: -768, width: 1366, height: 768),
            CGRect(x: 0, y: 0, width: 1024, height: 520),
            CGRect(x: 0, y: 0, width: 360, height: 420)] {
            let variants = [
                bounds, // Full-screen space, or automatically hidden menu bar and Dock.
                CGRect(x: bounds.minX, y: bounds.minY + 80, width: bounds.width, height: bounds.height - 110),
                CGRect(x: bounds.minX + 90, y: bounds.minY, width: bounds.width - 90, height: bounds.height - 37),
                CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width - 80, height: bounds.height - 25),
                bounds.insetBy(dx: 1.5, dy: 0.5)
            ]
            for area in variants {
                for anchor in [bounds.minX - 111, bounds.minX, bounds.minX + 7, bounds.midX,
                               bounds.maxX - 1, bounds.maxX, bounds.maxX + 111, CGFloat.nan] {
                    for bar in [CGFloat(22), 30, 38, 48] {
                        let f = WindowPlacement.frame(screen: bounds, visible: area,
                            menuHeight: bar, anchorX: anchor, content: content)!
                        precondition(area.insetBy(dx: 8, dy: 8).contains(f))
                        precondition(f.maxY <= bounds.maxY - bar - 8)
                        precondition(f.width <= content.width && f.height <= content.height)
                        if area.height >= 550 && area.width >= 390 { precondition(f.size == content) }
                        precondition(f == f.integral)
                        count += 1
                    }
                }
            }
        }
        precondition(WindowPlacement.frame(screen: full, visible: .zero, menuHeight: 30,
            anchorX: 123, content: content) == nil)
        print("✓ \(count) 组模拟边界通过，覆盖全屏、隐藏菜单栏、侧边程序坞、负坐标和小屏")
    }
}
