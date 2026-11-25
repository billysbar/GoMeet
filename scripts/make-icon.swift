#!/usr/bin/env swift
// Generates GoMeet's app icon (all macOS sizes) into
// GoMeet/Assets.xcassets/AppIcon.appiconset.
//
// Usage (from the repo root): swift scripts/make-icon.swift
//
// Original artwork drawn with Core Graphics (SF Symbols may not be used in
// app icons). Follows the macOS icon grid: a 824pt rounded square centred on
// a 1024pt canvas, with a soft drop shadow in the margin. Same construction
// as GoTodo's icon, in amber with a bell so the two are easy to tell apart.

import AppKit

let outputDir = URL(fileURLWithPath: "GoMeet/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

// MARK: - Palette

let gradientTop = NSColor(srgbRed: 1.00, green: 0.70, blue: 0.28, alpha: 1)
let gradientBottom = NSColor(srgbRed: 0.91, green: 0.42, blue: 0.10, alpha: 1)

// MARK: - Drawing (1024×1024 master, y axis up)

func drawIcon(in ctx: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Drop shadow beneath the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28,
                  color: NSColor.black.withAlphaComponent(0.30).cgColor)
    ctx.addPath(tilePath)
    ctx.setFillColor(gradientBottom.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Tile: vertical gradient, clipped to the rounded square.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [gradientTop.cgColor, gradientBottom.cgColor] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

    // Subtle top highlight for depth.
    let highlight = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                               colors: [NSColor.white.withAlphaComponent(0.18).cgColor,
                                        NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                               locations: [0, 1])!
    ctx.drawLinearGradient(highlight, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.midY), options: [])
    ctx.restoreGState()

    // Glyph: a bell with ring lines either side, with a soft shadow so it
    // lifts off the tile.
    let white = NSColor.white.cgColor
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14,
                  color: NSColor(srgbRed: 0.55, green: 0.22, blue: 0.0, alpha: 0.35).cgColor)
    ctx.setFillColor(white)

    // Body: dome, waist, flared skirt.
    let body = CGMutablePath()
    body.move(to: CGPoint(x: 296, y: 392))
    body.addCurve(to: CGPoint(x: 380, y: 560), control1: CGPoint(x: 352, y: 424), control2: CGPoint(x: 380, y: 476))
    body.addCurve(to: CGPoint(x: 512, y: 732), control1: CGPoint(x: 380, y: 668), control2: CGPoint(x: 436, y: 732))
    body.addCurve(to: CGPoint(x: 644, y: 560), control1: CGPoint(x: 588, y: 732), control2: CGPoint(x: 644, y: 668))
    body.addCurve(to: CGPoint(x: 728, y: 392), control1: CGPoint(x: 644, y: 476), control2: CGPoint(x: 672, y: 424))
    body.closeSubpath()
    ctx.addPath(body)
    // Rim.
    ctx.addPath(CGPath(roundedRect: CGRect(x: 272, y: 350, width: 480, height: 56),
                       cornerWidth: 28, cornerHeight: 28, transform: nil))
    // Knob on top and the clapper below.
    ctx.addEllipse(in: CGRect(x: 512 - 34, y: 724, width: 68, height: 68))
    ctx.addEllipse(in: CGRect(x: 512 - 50, y: 262, width: 100, height: 100))
    ctx.fillPath()

    // Ring lines: two arcs each side of the bell.
    ctx.setStrokeColor(white)
    ctx.setLineCap(.round)
    let centre = CGPoint(x: 512, y: 560)
    for (radius, width, alpha, spread) in [(CGFloat(232), CGFloat(34), CGFloat(0.95), CGFloat(0.42)),
                                           (CGFloat(316), CGFloat(30), CGFloat(0.70), CGFloat(0.34))] {
        ctx.setLineWidth(width)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(alpha).cgColor)
        for mid in [CGFloat(0.42), .pi - 0.42] {   // upper right, upper left
            ctx.addArc(center: centre, radius: radius, startAngle: mid - spread / 2, endAngle: mid + spread / 2, clockwise: false)
            ctx.strokePath()
        }
    }
    ctx.restoreGState()
}

func renderPNG(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let gctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gctx
    let ctx = gctx.cgContext
    ctx.interpolationQuality = .high
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    drawIcon(in: ctx)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// MARK: - Write the asset catalog

let entries: [(points: Int, scale: Int)] = [
    (16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2),
]

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

var images: [[String: String]] = []
for entry in entries {
    let pixels = entry.points * entry.scale
    let name = "icon_\(entry.points)x\(entry.points)\(entry.scale == 2 ? "@2x" : "").png"
    try renderPNG(pixels: pixels).write(to: outputDir.appendingPathComponent(name))
    images.append([
        "filename": name, "idiom": "mac",
        "scale": "\(entry.scale)x", "size": "\(entry.points)x\(entry.points)",
    ])
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: outputDir.appendingPathComponent("Contents.json"))

let catalogContents = outputDir.deletingLastPathComponent().appendingPathComponent("Contents.json")
if !FileManager.default.fileExists(atPath: catalogContents.path) {
    try Data(#"{ "info" : { "author" : "xcode", "version" : 1 } }"#.utf8).write(to: catalogContents)
}

print("Wrote \(entries.count) icon images to \(outputDir.path)")
