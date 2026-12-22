// Run with "swift Scripts/Icon.swift" on macOS. No external images or packages.
import AppKit
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = root.appendingPathComponent(".build/icon/Kuycon.iconset", isDirectory: true)
let resources = root.appendingPathComponent("Resources", isDirectory: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
typealias Point = CGPoint
typealias Rect = CGRect

func ink(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255,
        CGFloat(hex & 255) / 255, alpha
    ])!
}

func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    .init(roundedRect: Rect(x: x,y: y,width: w,height: h),
          cornerWidth: r, cornerHeight: r, transform: nil)
}

func shape(_ x: CGFloat, _ y: CGFloat, _ draw: (CGMutablePath) -> Void) -> CGPath {
    let p = CGMutablePath()
    p.move(to: .init(x: x, y: y))
    draw(p)
    p.closeSubpath()
    return p
}

extension CGMutablePath {
    func line(_ x: CGFloat, _ y: CGFloat) { addLine(to: .init(x: x,y: y)) }
    func curve(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ a: CGFloat, _ b: CGFloat) {
        addCurve(to: .init(x: a, y: b), control1: .init(x:x, y:y), control2: .init(x:u, y:v))
    }
}

struct Artwork {
    let g: CGContext
    let scale: CGFloat
    func layer(_ draw: () -> Void) {
        g.saveGState()
        draw()
        g.restoreGState()
    }
    func fill(_ path: CGPath, _ color: CGColor) {
        g.addPath(path)
        g.setFillColor(color)
        g.fillPath()
    }
    func shade(_ path: CGPath, _ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ stops: [(CGFloat,Int)]) {
        layer {
            g.addPath(path)
            g.clip()
            let fade = CGGradient(colorsSpace: space, colors: stops.map { ink($0.1) } as CFArray,
                                  locations: stops.map { $0.0 })!
            g.drawLinearGradient(fade, start: .init(x:x, y:y), end: .init(x:u, y:v),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ stops: [(CGFloat,CGColor)]) {
        let pt = Point(x:x,y:y)
        let fade = CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
        g.drawRadialGradient(fade, startCenter: pt, startRadius: 0, endCenter: pt, endRadius: radius, options: [])
    }
    func shadow(_ dy: CGFloat, _ radius: CGFloat, _ alpha: CGFloat, _ draw: () -> Void) {
        layer {
            g.setShadow(offset: CGSize(width:0, height:-dy*scale), blur:radius*scale, color:ink(0x0C233F,alpha))
            draw()
        }
    }
    // One continuous outline, with flatter sides than a circular corner.
    func tile(_ inset: CGFloat) -> CGPath {
        let s = (1024 - 2*inset)/824
        var t = CGAffineTransform(a:s, b:0, c:0, d:s, tx:inset, ty:inset)
        let p = shape(412,0) {
            $0.line(533,0)
            $0.curve(665,0,705,10,753,48)
            $0.curve(810,94,824,149,824,291)
            $0.line(824,533)
            $0.curve(824,675,810,730,753,776)
            $0.curve(705,814,665,824,533,824)
            $0.line(291,824)
            $0.curve(159,824,119,814,71,776)
            $0.curve(14,730,0,675,0,533)
            $0.line(0,291)
            $0.curve(0,149,14,94,71,48)
            $0.curve(119,10,159,0,291,0)
        }
        return p.copy(using:&t)!
    }
    func backing() {
        shadow(18,24,0.27) { fill(tile(100),ink(0xAFB9CA)) }
        shade(tile(100),512,100,512,924,[(0,0xFFFFFF),(0.45,0xEFF5FD),(1,0xBBC8DA)])
        shade(tile(105),435,105,584,919,[(0,0xFAFCFF),(0.5,0xF1F5FB),(1,0xD2DDEB)])
        layer {
            g.addPath(tile(105))
            g.clip()
            glow(287,217,490,[(0,ink(0xFFFFFF)),(1,ink(0xFFFFFF,0))])
            g.translateBy(x:512,y:788)
            g.scaleBy(x:1,y:0.12)
            glow(0,0,235,[(0,ink(0x122043,0.49)),(1,ink(0x122043,0))])
        }
    }
    func landscape(_ canvas: CGPath) {
        layer {
            g.addPath(canvas)
            g.clip()
            shade(canvas,380,23,427,435,[(0,0x1854C5),(0.33,0x2B9AF7),(0.63,0x65D8FF),(0.83,0xBCF4FD),(1,0xFFF4B2)])
            glow(598,382,450,[(0,ink(0xFF9A36)),(0.36,ink(0xFFB74F,0.98)),(0.72,ink(0xFFE0B0,0.31)),(1,ink(0xFFFFE8,0))])
            glow(596,313,197,[(0,ink(0xFFFFE4)),(0.48,ink(0xFFEA95)),(1,ink(0xFFE7A7,0))])
            let sun = CGPath(ellipseIn:Rect(x:495,y:201,width:202,height:202),transform:nil)
            shade(sun,596,201,596,405,[(0,0xFFFFFF),(0.58,0xFFFEE5),(1,0xFFED91)])
            shade(shape(0,261) {
                $0.curve(279,206,380,430,637,380)
                $0.curve(796,349,844,229,1000,206)
                $0.line(1000,600); $0.line(0,600)
            },126,299,968,303,[(0,0x4A93E4),(0.54,0xF6A476),(0.83,0xD9787F),(1,0x9B6299)])
            shade(shape(0,203) {
                $0.curve(218,198,389,429,623,408)
                $0.curve(760,394,872,275,1000,296)
                $0.line(1000,610); $0.line(0,610)
            },40,274,911,424,[(0,0x1648BC),(0.28,0x4F7AD5),(0.57,0xAD80B8),(0.77,0xA34C81),(1,0x48267F)])
            shade(shape(0,308) {
                $0.curve(286,292,355,546,702,417)
                $0.curve(841,365,923,335,1000,351)
                $0.line(1000,609); $0.line(0,609)
            },347,363,406,581,[(0,0x64E4FF),(0.37,0x0B9FF4),(1,0x053EB7)])
            shade(shape(0,484) {
                $0.curve(210,627,529,455,741,401)
                $0.curve(858,371,923,371,1000,385)
                $0.line(1000,609); $0.line(0,609)
            },569,418,617,603,[(0,0x164CD5),(0.49,0x122E99),(1,0x07105B)])
            shade(shape(0,383) {
                $0.curve(328,397,378,638,1000,468)
                $0.line(1000,609); $0.line(0,609)
            },558,470,515,638,[(0,0x143396),(1,0x060E42)])
        }
    }
    func display() {
        let support = shape(411,583) {
            $0.line(589,583)
            $0.line(602,722)
            $0.curve(605,735,631,745,650,749)
            $0.line(350,749)
            $0.curve(369,745,395,735,398,722)
        }
        shade(support,500,612,500,749,[(0,0x495361),(0.24,0x798593),(0.59,0xBEC7CE),(0.82,0xF7F8F9),(1,0xDFE4EA)])
        let foot = round(318,747,364,25,9)
        shade(foot,318,750,682,750,[(0,0x626B75),(0.06,0xAAB2BC),(0.5,0x929AA3),(0.94,0xB7BCC4),(1,0x4E5969)])
        shade(shape(326,753) {
            $0.curve(308,753,324,745,354,733)
            $0.line(646,733)
            $0.curve(676,745,692,753,674,753)
        },500,731,500,755,[(0,0xECEFF2),(0.66,0xD4DAE0),(1,0xFFFFFF)])
        let casework = round(9,9,982,610,47)
        shade(casework,42,55,955,614,[(0,0x657485),(0.52,0xD6DDE5),(1,0x546070)])
        shade(round(11,11,978,606,45),501,9,501,618,[(0,0xFFFFFF),(0.24,0xCED5DC),(0.86,0x7C8892),(1,0xCDD4DB)])
        shade(round(15,15,970,596,42),500,15,500,615,[(0,0x171B27),(1,0x050912)])
        landscape(round(35,35,930,556,24))
    }

    func draw(_ isIcon: Bool) {
        if isIcon {
            backing()
            g.translateBy(x:156,y:228)
            g.scaleBy(x:0.712,y:0.712)
            shadow(11,16,0.34) {
                fill(round(9,9,982,610,47),ink(0x142744))
            }
        }
        display()
    }
}

func render(_ size: Int, _ destination: URL, icon: Bool = true) throws {
    let height = icon ? size : 380
    let oversample = size < 512 ? 4 : 2
    let scale = CGFloat(size*oversample) / (icon ? 1024 : 1000)
    func bitmap(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                  space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    let c = bitmap(size*oversample,height*oversample)
    c.translateBy(x:0,y:CGFloat(height*oversample))
    c.scaleBy(x:scale,y:-scale)
    if !icon { c.translateBy(x:0,y:5) }
    Artwork(g:c,scale:scale).draw(icon)
    let reduced = bitmap(size,height)
    reduced.interpolationQuality = .high
    reduced.draw(c.makeImage()!,in:Rect(x:0,y:0,width:size,height:height))
    let png = NSBitmapImageRep(cgImage:reduced.makeImage()!).representation(using:.png,properties:[:])!
    try png.write(to:destination)
}

try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
try FileManager.default.createDirectory(at:resources,withIntermediateDirectories:true)
try render(480,resources.appendingPathComponent("Monitor.png"),icon:false)
for side in [16,32,128,256,512] {
    for factor in [1,2] {
        let name = "icon_\(side)x\(side)\(factor == 2 ? "@2x" : "").png"
        try autoreleasepool { try render(side*factor,iconset.appendingPathComponent(name)) }
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath:"/usr/bin/iconutil")
tool.arguments = ["-c","icns","-o",resources.appendingPathComponent("Kuycon.icns").path,iconset.path]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
