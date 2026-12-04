import AppKit
import Foundation

let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context
context.imageInterpolation = .high
let rect = NSRect(x: 0, y: 0, width: size, height: size)

NSColor(calibratedRed: 0.025, green: 0.027, blue: 0.055, alpha: 1).setFill()
rect.fill()

let glow = NSGradient(colors: [
    NSColor(calibratedRed: 0.30, green: 0.12, blue: 0.72, alpha: 0.95),
    NSColor(calibratedRed: 0.10, green: 0.08, blue: 0.28, alpha: 0.05)
])!
glow.draw(in: NSBezierPath(ovalIn: NSRect(x: 130, y: 270, width: 760, height: 650)), angle: 45)

let panel = NSBezierPath(roundedRect: NSRect(x: 105, y: 170, width: 814, height: 650), xRadius: 118, yRadius: 118)
NSColor(calibratedRed: 0.055, green: 0.06, blue: 0.12, alpha: 0.96).setFill()
panel.fill()
NSColor(calibratedRed: 0.52, green: 0.34, blue: 1, alpha: 0.8).setStroke()
panel.lineWidth = 9
panel.stroke()

let topBar = NSBezierPath(roundedRect: NSRect(x: 145, y: 735, width: 734, height: 48), xRadius: 22, yRadius: 22)
NSColor(calibratedRed: 0.22, green: 0.16, blue: 0.40, alpha: 1).setFill()
topBar.fill()

for (index, color) in [
    NSColor(calibratedRed: 1, green: 0.32, blue: 0.42, alpha: 1),
    NSColor(calibratedRed: 1, green: 0.72, blue: 0.25, alpha: 1),
    NSColor(calibratedRed: 0.32, green: 0.88, blue: 0.56, alpha: 1)
].enumerated() {
    color.setFill()
    NSBezierPath(ovalIn: NSRect(x: 178 + index * 54, y: 750, width: 20, height: 20)).fill()
}

let prompt = "›_"
let font = NSFont.monospacedSystemFont(ofSize: 390, weight: .bold)
let attributes: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: NSColor(calibratedRed: 0.72, green: 0.56, blue: 1, alpha: 1)
]
let textSize = (prompt as NSString).size(withAttributes: attributes)
(prompt as NSString).draw(
    at: NSPoint(x: (CGFloat(size) - textSize.width) / 2 - 12, y: 325),
    withAttributes: attributes
)

let pyAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 92, weight: .bold),
    .foregroundColor: NSColor(calibratedRed: 0.48, green: 0.77, blue: 1, alpha: 1)
]
("Py" as NSString).draw(at: NSPoint(x: 760, y: 205), withAttributes: pyAttributes)

context.flushGraphics()
NSGraphicsContext.restoreGraphicsState()
let data = rep.representation(using: .png, properties: [:])!
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
try data.write(to: destination)
print("Created GreyPy AppIcon 1024x1024")
