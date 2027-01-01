// Draws Verse's app icon (1024x1024 PNG). Usage: swift make-icon.swift out.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// macOS icon grid: 824pt body, centered, continuous-ish corners.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
NSColor.black.setFill(); shape.fill()
ctx.restoreGState()

// Background gradient: deep violet -> magenta -> warm orange
ctx.saveGState()
shape.addClip()
let colors = [NSColor(red: 0.16, green: 0.07, blue: 0.38, alpha: 1),
              NSColor(red: 0.78, green: 0.20, blue: 0.55, alpha: 1),
              NSColor(red: 1.00, green: 0.62, blue: 0.35, alpha: 1)].map(\.cgColor) as CFArray
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])

// Soft glow blob
let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                      colors: [NSColor.white.withAlphaComponent(0.35).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 330, y: 760), startRadius: 0,
                       endCenter: CGPoint(x: 330, y: 760), endRadius: 520, options: [])

// Lyric lines: dim, BRIGHT (being sung, half-filled), dim
func bar(_ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ alpha: CGFloat) {
    let r = CGRect(x: 230, y: y, width: width, height: height)
    NSColor.white.withAlphaComponent(alpha).setFill()
    NSBezierPath(roundedRect: r, xRadius: height / 2, yRadius: height / 2).fill()
}
bar(640, 420, 56, 0.35)
bar(470, 564, 92, 0.40)          // active line track
ctx.saveGState()                  // karaoke fill on the active line
ctx.setShadow(offset: .zero, blur: 40, color: NSColor.white.withAlphaComponent(0.8).cgColor)
bar(470, 360, 92, 1.0)
ctx.restoreGState()
bar(340, 480, 56, 0.35)
bar(230, 300, 56, 0.22)
ctx.restoreGState()

// Subtle inner highlight
NSColor.white.withAlphaComponent(0.18).setStroke()
shape.lineWidth = 4
shape.stroke()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
