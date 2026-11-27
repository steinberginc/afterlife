// Renders the Afterlife app icon: a stylus with a halo on a dusk gradient.
// Usage: swift scripts/make-icon.swift <output.png>   (1024×1024)
import AppKit

let outputPath = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

// Apple icon grid: 824pt rounded square centered on a 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0, 0, 0, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(color(0.08, 0.05, 0.2))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
// Dusk: deep indigo at the bottom rising to violet and a warm glow at the top.
let sky = CGGradient(colorsSpace: space, colors: [
    color(0.06, 0.04, 0.18), color(0.22, 0.12, 0.48), color(0.55, 0.32, 0.78), color(0.98, 0.78, 0.66),
] as CFArray, locations: [0, 0.45, 0.78, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])

// Pen, tilted, with the halo above its eraser end.
ctx.translateBy(x: 540, y: 470)
ctx.rotate(by: -0.42)

let haloCenter = CGPoint(x: 0, y: 360)
let glow = CGGradient(colorsSpace: space, colors: [color(1, 0.93, 0.7, 0.75), color(1, 0.85, 0.6, 0)] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: haloCenter, startRadius: 0, endCenter: haloCenter, endRadius: 300, options: [])

// Pen body
func fillRounded(_ rect: CGRect, radius: CGFloat, colors: [CGColor]) {
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.clip()
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: 0), end: CGPoint(x: rect.maxX, y: 0), options: [])
    ctx.restoreGState()
}

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 14, height: -14), blur: 30, color: color(0.03, 0.01, 0.1, 0.55))
let white = [color(1, 1, 1), color(0.93, 0.92, 0.97), color(0.78, 0.76, 0.86)]
// Cone
ctx.beginPath()
ctx.move(to: CGPoint(x: -62, y: -70))
ctx.addLine(to: CGPoint(x: 62, y: -70))
ctx.addLine(to: CGPoint(x: 15, y: -230))
ctx.addLine(to: CGPoint(x: -15, y: -230))
ctx.closePath()
ctx.setFillColor(color(0.16, 0.13, 0.24))
ctx.fillPath()
fillRounded(CGRect(x: -62, y: -80, width: 124, height: 330), radius: 10, colors: white)
fillRounded(CGRect(x: -62, y: 250, width: 124, height: 70), radius: 44, colors: white)
ctx.restoreGState()
// Gold band, side switch, nib
fillRounded(CGRect(x: -62, y: 232, width: 124, height: 18), radius: 2,
            colors: [color(0.85, 0.62, 0.25), color(1, 0.86, 0.5), color(0.78, 0.55, 0.2)])
fillRounded(CGRect(x: -16, y: 10, width: 32, height: 110), radius: 16,
            colors: [color(0.62, 0.6, 0.72), color(0.5, 0.48, 0.6)])
fillRounded(CGRect(x: -10, y: -268, width: 20, height: 48), radius: 10,
            colors: [color(0.12, 0.1, 0.18), color(0.05, 0.04, 0.1)])

// Halo ring
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 36, color: color(1, 0.85, 0.45, 0.95))
ctx.setStrokeColor(color(1, 0.86, 0.48))
ctx.setLineWidth(24)
ctx.strokeEllipse(in: CGRect(x: haloCenter.x - 150, y: haloCenter.y - 40, width: 300, height: 80))
ctx.restoreGState()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
