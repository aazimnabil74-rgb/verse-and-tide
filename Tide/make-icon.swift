// swiftc make-icon.swift -o /tmp/make-icon && /tmp/make-icon out.png
import AppKit
let n = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
body.addClip()
func c(_ h: UInt32, _ a: Double = 1) -> NSColor {
    NSColor(red: Double(h >> 16) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: a) }
NSGradient(colors: [c(0x0A2E4D), c(0x1E7C93), c(0xF7C98B)])!.draw(in: NSRect(x: 100, y: 100, width: 824, height: 824), angle: 90)
c(0xFFF1D6).setFill(); NSBezierPath(ovalIn: NSRect(x: 412, y: 590, width: 200, height: 200)).fill()
for (i, (y, color)) in [(560.0, c(0x2BA3AE)), (440, c(0x14788F)), (310, c(0x0B4A6B))].enumerated() {
    let p = NSBezierPath(); p.move(to: NSPoint(x: 0, y: 0)); p.line(to: NSPoint(x: 0, y: y))
    for x in stride(from: 0.0, through: n, by: 4) { p.line(to: NSPoint(x: x, y: y + 42 * sin(x / 92 + Double(i) * 1.9))) }
    p.line(to: NSPoint(x: n, y: 0)); p.close(); color.setFill(); p.fill()
    let foam = NSBezierPath(); foam.lineWidth = 20; foam.lineJoinStyle = .round
    for x in stride(from: 0.0, through: n, by: 4) { let q = NSPoint(x: x, y: y + 42 * sin(x / 92 + Double(i) * 1.9)); x == 0 ? foam.move(to: q) : foam.line(to: q) }
    c(0xEDF6F8).setStroke(); foam.stroke()
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
