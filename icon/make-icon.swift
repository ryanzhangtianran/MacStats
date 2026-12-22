// 生成 icon/AppIcon.icns 和 README 用的 icon/icon.png。运行：swift icon/make-icon.swift
import AppKit

/// 按 Apple 的 1024 网格：824 的圆角方块，低饱和的灰蓝渐变，白色仪表盘。
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(px) / 1024)
    scale.concat()

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.29, green: 0.47, blue: 0.53, alpha: 1),
               ending: NSColor(srgbRed: 0.12, green: 0.18, blue: 0.29, alpha: 1))!.draw(in: tile, angle: -60)

    let center = NSPoint(x: 512, y: 470)
    func arc(from start: CGFloat, to end: CGFloat, _ color: NSColor) {
        let path = NSBezierPath()
        path.appendArc(withCenter: center, radius: 250, startAngle: start, endAngle: end, clockwise: true)
        path.lineWidth = 76
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
    arc(from: 215, to: -35, NSColor(white: 1, alpha: 0.2))
    arc(from: 215, to: 50, NSColor(white: 0.93, alpha: 1))

    // 指针指向进度末端
    let angle = CGFloat(50) * .pi / 180
    let needle = NSBezierPath()
    needle.move(to: center)
    needle.line(to: NSPoint(x: center.x + 150 * cos(angle), y: center.y + 150 * sin(angle)))
    needle.lineWidth = 48
    needle.lineCapStyle = .round
    needle.stroke()
    NSColor(white: 0.93, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 58, y: center.y - 58, width: 116, height: 116)).fill()

    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    try! draw(pt).write(to: set.appendingPathComponent("icon_\(pt)x\(pt).png"))
    try! draw(pt * 2).write(to: set.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
}
let iconutil = try! Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                                arguments: ["-c", "icns", set.path, "-o", dir.appendingPathComponent("AppIcon.icns").path])
iconutil.waitUntilExit()
precondition(iconutil.terminationStatus == 0, "iconutil 失败")
try! draw(256).write(to: dir.appendingPathComponent("icon.png"))
try! FileManager.default.removeItem(at: set)
