import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon.swift <output_1024.png>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = 1024
let rect = NSRect(x: 0, y: 0, width: size, height: size)

guard let rep = NSBitmapImageRep(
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
) else {
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Outer macOS squircle background
let inset: CGFloat = 64
let bgRect = rect.insetBy(dx: inset, dy: inset)
let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 200, yRadius: 200)
bgPath.addClip()

let bgColors = [
    NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.20, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.12, green: 0.18, blue: 0.34, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.06, green: 0.26, blue: 0.36, alpha: 1.0).cgColor,
] as CFArray
let space = CGColorSpaceCreateDeviceRGB()
let bgGrad = CGGradient(colorsSpace: space, colors: bgColors, locations: [0.0, 0.55, 1.0])!
cg.drawLinearGradient(
    bgGrad,
    start: CGPoint(x: inset, y: CGFloat(size) - inset),
    end: CGPoint(x: CGFloat(size) - inset, y: inset),
    options: []
)

// Subtle inner rim
NSColor.white.withAlphaComponent(0.14).setStroke()
bgPath.lineWidth = 10
bgPath.stroke()

// Back cloned phone card (offset top-right)
let backCard = NSRect(x: 370, y: 270, width: 390, height: 540)
let backPath = NSBezierPath(roundedRect: backCard, xRadius: 56, yRadius: 56)
NSColor(calibratedRed: 0.15, green: 0.78, blue: 0.70, alpha: 0.22).setFill()
backPath.fill()
NSColor(calibratedRed: 0.25, green: 0.90, blue: 0.80, alpha: 0.65).setStroke()
backPath.lineWidth = 8
backPath.stroke()

// Front main phone frame
let frontCard = NSRect(x: 264, y: 190, width: 410, height: 575)
let frontPath = NSBezierPath(roundedRect: frontCard, xRadius: 60, yRadius: 60)
let screenColors = [
    NSColor(calibratedRed: 0.11, green: 0.16, blue: 0.28, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.20, alpha: 1.0).cgColor,
] as CFArray
let screenGrad = CGGradient(colorsSpace: space, colors: screenColors, locations: [0.0, 1.0])!
cg.saveGState()
frontPath.addClip()
cg.drawLinearGradient(
    screenGrad,
    start: CGPoint(x: frontCard.minX, y: frontCard.maxY),
    end: CGPoint(x: frontCard.maxX, y: frontCard.minY),
    options: []
)
cg.restoreGState()

NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.98, alpha: 0.95).setStroke()
frontPath.lineWidth = 14
frontPath.stroke()

// Top speaker notch pill
let notch = NSBezierPath(roundedRect: NSRect(x: 414, y: 716, width: 110, height: 18), xRadius: 9, yRadius: 9)
NSColor.white.withAlphaComponent(0.32).setFill()
notch.fill()

// Stylized "M" emblem inside screen
let mPath = NSBezierPath()
mPath.move(to: NSPoint(x: 355, y: 390))
mPath.line(to: NSPoint(x: 355, y: 565))
mPath.line(to: NSPoint(x: 469, y: 455))
mPath.line(to: NSPoint(x: 583, y: 565))
mPath.line(to: NSPoint(x: 583, y: 390))
mPath.lineCapStyle = .round
mPath.lineJoinStyle = .round
mPath.lineWidth = 42
NSColor(calibratedRed: 0.24, green: 0.90, blue: 0.62, alpha: 1.0).setStroke()
mPath.stroke()

// Green active Play/Root badge dot
let dot = NSBezierPath(ovalIn: NSRect(x: 580, y: 245, width: 48, height: 48))
NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.56, alpha: 1.0).setFill()
dot.fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outputPath))
