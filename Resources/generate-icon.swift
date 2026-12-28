import AppKit
import Foundation

// 生成 RailTrace 的 1024x1024 图标源图。
// 画面：深蓝底 + 白色车头 + 下方铁轨。
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let S: CGFloat = 1024

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
    isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0
) else {
    fatalError("无法创建位图")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let cg = NSGraphicsContext.current!.cgContext
cg.clear(CGRect(x: 0, y: 0, width: S, height: S))

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

let deep = color(0.106, 0.294, 0.561)      // #1B4B8F
let deepDark = color(0.071, 0.220, 0.420)  // #12386B
let light = color(0.988, 0.988, 0.988)
let lamp = color(0.965, 0.769, 0.325)      // #F6C453
let rail = color(0.498, 0.659, 0.851)      // #7FA8D9
let sleeper = color(0.788, 0.859, 0.941)   // #C9DBF0

// 底板
let inset: CGFloat = 88
let plate = NSRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
let platePath = NSBezierPath(roundedRect: plate, xRadius: 216, yRadius: 216)
deep.setFill()
platePath.fill()

NSGraphicsContext.saveGraphicsState()
platePath.addClip()

// 铁轨：两条竖轨 + 三根枕木
for x in [CGFloat(430), CGFloat(594)] {
    let railRect = NSRect(x: x - 13, y: 120, width: 26, height: 300)
    rail.setFill()
    NSBezierPath(roundedRect: railRect, xRadius: 13, yRadius: 13).fill()
}
for y in [CGFloat(170), CGFloat(255), CGFloat(340)] {
    let tie = NSRect(x: 386, y: y - 13, width: 252, height: 26)
    sleeper.setFill()
    NSBezierPath(roundedRect: tie, xRadius: 13, yRadius: 13).fill()
}

// 车头
let body = NSRect(x: 262, y: 398, width: 500, height: 400)
NSColor.white.setFill()
NSBezierPath(roundedRect: body, xRadius: 132, yRadius: 132).fill()

// 车窗
let glass = NSRect(x: 332, y: 520, width: 360, height: 118)
deepDark.setFill()
NSBezierPath(roundedRect: glass, xRadius: 42, yRadius: 42).fill()

// 车灯
for cx in [CGFloat(374), CGFloat(650)] {
    let r = NSRect(x: cx - 36, y: 440, width: 72, height: 72)
    lamp.setFill()
    NSBezierPath(ovalIn: r).fill()
}

// 底部裙板
let skirt = NSRect(x: 330, y: 396, width: 364, height: 48)
color(0.855, 0.886, 0.925).setFill()
NSBezierPath(roundedRect: skirt, xRadius: 20, yRadius: 20).fill()

// 车头装饰条：一条横贯的蓝色腰线
let stripe = NSRect(x: 262, y: 742, width: 500, height: 34)
deep.setFill()
NSBezierPath(roundedRect: stripe, xRadius: 17, yRadius: 17).fill()

NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.restoreGraphicsState()

guard let data = rep.representation(using: .png, properties: [:]) else {
    fatalError("PNG 编码失败")
}
try data.write(to: URL(fileURLWithPath: out))
print("已生成 \(out)")
