import AppKit

enum MenuBarIcon {
    /// A monochrome template lets macOS draw the correct contrast for the
    /// menu bar, including its highlighted state and different backing scales.
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            NSColor.black.setFill()
            let screen = NSRect(x: 0, y: 0, width: 18, height: 12.5)
            let bezel = NSBezierPath(roundedRect: screen, xRadius: 2.25, yRadius: 2.25)
            bezel.windingRule = .evenOdd
            bezel.append(NSBezierPath(roundedRect: screen.insetBy(dx: 1.5, dy: 1.5),
                                     xRadius: 0.9, yRadius: 0.9))
            bezel.fill()

            // Center the K on the screen, excluding the stand. The angled
            // strokes extend slightly right for optical balance at menu size.
            let letter = NSBezierPath()
            letter.move(to: NSPoint(x: 6, y: 2.75))
            for (x, y) in [(7.75, 2.75), (7.75, 5.9), (10.45, 2.75), (12.55, 2.75),
                           (9.65, 5.95), (12.7, 9.75), (10.5, 9.75), (8.45, 7.05),
                           (7.75, 7.75), (7.75, 9.75), (6, 9.75)] {
                letter.line(to: NSPoint(x: x, y: y))
            }
            letter.close()
            letter.fill()

            NSRect(x: 7.75, y: 12, width: 2.5, height: 3).fill()
            NSBezierPath(roundedRect: NSRect(x: 5, y: 14.5, width: 8, height: 1.5),
                         xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Kuycon Control"
        return image
    }
}
