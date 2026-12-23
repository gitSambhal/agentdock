// Draws the app icon: a project folder with a check mark. Usage: swift make_icon.swift <folder.iconset>
import AppKit

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // The drawing uses a 1024 point canvas.
    let scale = NSAffineTransform(); scale.scale(by: CGFloat(pixels) / 1024); scale.concat()
    color(0xB9C6D6).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186).fill()
    // A tab of a second project, then the front tab and its edge.
    color(0xB2453A).setFill()
    NSBezierPath(roundedRect: NSRect(x: 510, y: 560, width: 210, height: 150), xRadius: 44, yRadius: 44).fill()
    color(0x3D63D8).setFill()
    NSBezierPath(roundedRect: NSRect(x: 232, y: 560, width: 270, height: 196), xRadius: 50, yRadius: 50).fill()
    NSBezierPath(roundedRect: NSRect(x: 232, y: 290, width: 560, height: 362), xRadius: 52, yRadius: 52).fill()
    NSRect(x: 232, y: 560, width: 100, height: 92).fill()
    color(0xF7F8FA).setFill()
    NSBezierPath(roundedRect: NSRect(x: 232, y: 272, width: 560, height: 346), xRadius: 52, yRadius: 52).fill()
    NSRect(x: 232, y: 540, width: 560, height: 78).fill()
    let check = NSBezierPath()
    check.move(to: NSPoint(x: 402, y: 446)); check.line(to: NSPoint(x: 482, y: 366)); check.line(to: NSPoint(x: 630, y: 526))
    check.lineWidth = 58; check.lineCapStyle = .round; check.lineJoinStyle = .round
    color(0x1B1E24).setStroke(); check.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
