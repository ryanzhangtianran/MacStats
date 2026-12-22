// 生成 icon/AppIcon.icns 和 README 用的 icon/icon.png。运行：swift icon/make-icon.swift
import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }

/// 按 Apple 的 1024 网格：824 的深色圆角方块，分段仪表环加脉冲线，带微光。
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(px) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()

    func stroke(_ points: [NSPoint], width: CGFloat, _ color: NSColor, glow: NSColor? = nil, radius: CGFloat = 0) {
        NSGraphicsContext.saveGraphicsState()
        if let glow {
            let shadow = NSShadow()
            shadow.shadowColor = glow
            shadow.shadowBlurRadius = radius * scale // 阴影不随坐标变换缩放
            shadow.set()
        }
        let path = NSBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.line(to: $0) }
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: color(0.13, 0.16, 0.21), ending: color(0.035, 0.045, 0.07))!.draw(in: tile, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    tile.lineWidth = 10
    color(1, 1, 1, 0.13).setStroke()
    tile.stroke()
    NSGraphicsContext.restoreGraphicsState()

    let blue = color(0.38, 0.55, 0.90), cyan = color(0.42, 0.85, 0.90)
    let segments = 40, filled: CGFloat = 0.7
    for i in 0..<segments {
        let fraction = CGFloat(i) / CGFloat(segments - 1), angle = (225 - 270 * fraction) * .pi / 180
        let points = [268, 326].map { NSPoint(x: 512 + $0 * cos(angle), y: 512 + $0 * sin(angle)) }
        if fraction < filled {
            let lit = blue.blended(withFraction: fraction / filled, of: cyan)!
            stroke(points, width: 20, lit, glow: lit.withAlphaComponent(0.6), radius: 22)
        } else {
            stroke(points, width: 20, color(1, 1, 1, 0.13))
        }
    }

    let pulse: [(CGFloat, CGFloat)] = [(-190, 0), (-95, 0), (-47, 112), (19, -120), (66, 45), (95, 0), (190, 0)]
    stroke(pulse.map { NSPoint(x: 512 + $0.0, y: 512 + $0.1) }, width: 30, color(0.85, 0.97, 1),
           glow: cyan.withAlphaComponent(0.8), radius: 36)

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
