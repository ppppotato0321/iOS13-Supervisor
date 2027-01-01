// 生成 1024×1024 应用图标 PNG（蓝底 + 手机 + 盾牌 + 挂锁）。
// 用法：make_icon <输出.png>
import AppKit
import Foundation

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let size = 1024

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else {
    fputs("无法创建位图\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("无法创建绘图上下文\n", stderr)
    exit(1)
}
NSGraphicsContext.current = ctx
ctx.imageInterpolation = .high
ctx.shouldAntialias = true

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    return NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

// 背景：蓝色渐变圆角方块（macOS 图标比例：824×824，圆角 185，居中）
let bgRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 185, yRadius: 185)
if let grad = NSGradient(colors: [color(10, 52, 190), color(62, 139, 255)]) {
    grad.draw(in: bgPath, angle: 90) // 下深上浅
}
// 顶部高光
let gloss = NSBezierPath(ovalIn: NSRect(x: 170, y: 560, width: 684, height: 420))
color(255, 255, 255, 0.10).setFill()
gloss.fill()

// 手机：白色圆角机身
let phoneRect = NSRect(x: 362, y: 200, width: 300, height: 620)
let phone = NSBezierPath(roundedRect: phoneRect, xRadius: 60, yRadius: 60)
color(255, 255, 255).setFill()
phone.fill()

// 屏幕：深蓝
let screenRect = NSRect(x: 382, y: 268, width: 260, height: 484)
let screen = NSBezierPath(roundedRect: screenRect, xRadius: 34, yRadius: 34)
if let grad = NSGradient(colors: [color(7, 26, 92), color(17, 47, 140)]) {
    grad.draw(in: screen, angle: 90)
}
// 听筒
let speaker = NSBezierPath(roundedRect: NSRect(x: 466, y: 776, width: 92, height: 12), xRadius: 6, yRadius: 6)
color(190, 208, 255).setFill()
speaker.fill()
// Home 键
let home = NSBezierPath(ovalIn: NSRect(x: 494, y: 222, width: 36, height: 36))
color(190, 208, 255).setFill()
home.fill()

// 盾牌（白色）
let cx: CGFloat = 512
let shield = NSBezierPath()
shield.move(to: NSPoint(x: cx - 98, y: 600))
shield.curve(to: NSPoint(x: cx, y: 642), controlPoint1: NSPoint(x: cx - 55, y: 625), controlPoint2: NSPoint(x: cx - 25, y: 636))
shield.curve(to: NSPoint(x: cx + 98, y: 600), controlPoint1: NSPoint(x: cx + 25, y: 636), controlPoint2: NSPoint(x: cx + 55, y: 625))
shield.line(to: NSPoint(x: cx + 98, y: 520))
shield.curve(to: NSPoint(x: cx, y: 408), controlPoint1: NSPoint(x: cx + 98, y: 462), controlPoint2: NSPoint(x: cx + 56, y: 428))
shield.curve(to: NSPoint(x: cx - 98, y: 520), controlPoint1: NSPoint(x: cx - 56, y: 428), controlPoint2: NSPoint(x: cx - 98, y: 462))
shield.close()
color(255, 255, 255).setFill()
shield.fill()

// 挂锁（蓝色）：锁梁 + 锁体 + 钥匙孔
let lockBlue = color(24, 86, 235)
lockBlue.setStroke()
let shackle = NSBezierPath()
shackle.appendArc(withCenter: NSPoint(x: cx, y: 528), radius: 30, startAngle: 0, endAngle: 180)
shackle.lineWidth = 16
shackle.lineCapStyle = .round
shackle.stroke()

let lockBody = NSBezierPath(roundedRect: NSRect(x: cx - 50, y: 460, width: 100, height: 74), xRadius: 14, yRadius: 14)
lockBlue.setFill()
lockBody.fill()

color(255, 255, 255).setFill()
let keyholeTop = NSBezierPath(ovalIn: NSRect(x: cx - 10, y: 494, width: 20, height: 20))
keyholeTop.fill()
let keyholeStem = NSBezierPath(roundedRect: NSRect(x: cx - 5, y: 470, width: 10, height: 34), xRadius: 4, yRadius: 4)
keyholeStem.fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("无法编码 PNG\n", stderr)
    exit(1)
}
do {
    try png.write(to: URL(fileURLWithPath: outPath))
} catch {
    fputs("写入失败：\(error.localizedDescription)\n", stderr)
    exit(1)
}
