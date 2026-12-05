#!/usr/bin/env swift
// PLACEHOLDER app icon generator. Replace with a designed Icon Composer asset before 1.0.
// Draws a graphite macOS squircle with a light key cap, a cursor arrow and an amber hint badge,
// then writes every macOS AppIcon size into Assets.xcassets/AppIcon.appiconset.
//
// Usage: swift scripts/generate-placeholder-icon.swift

import AppKit

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first
    ?? "mouseless/Resources/Assets.xcassets/AppIcon.appiconset")

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func linearGradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
}

/// Draws the icon on a 1024-point canvas; the context is pre-scaled to the target pixel size.
func drawIcon(in ctx: CGContext) {
    // macOS icon grid: 824 pt body centered on 1024 pt canvas, continuous-corner radius ~185 pt.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x00_00_00, alpha: 0.35))
    ctx.addPath(bodyPath)
    ctx.setFillColor(color(0x23_27_2E))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    ctx.drawLinearGradient(
        linearGradient([color(0x3A_41_4C), color(0x1B_1F_25)]),
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: []
    )
    ctx.restoreGState()

    // Key cap
    let cap = CGRect(x: 262, y: 250, width: 500, height: 500)
    let capPath = CGPath(roundedRect: cap, cornerWidth: 96, cornerHeight: 96, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 30, color: color(0x00_00_00, alpha: 0.45))
    ctx.addPath(capPath)
    ctx.setFillColor(color(0xC9_CD_D4))
    ctx.fillPath()
    ctx.restoreGState()

    let capTop = cap.insetBy(dx: 26, dy: 26).offsetBy(dx: 0, dy: 14)
    let capTopPath = CGPath(roundedRect: capTop, cornerWidth: 74, cornerHeight: 74, transform: nil)
    ctx.saveGState()
    ctx.addPath(capTopPath)
    ctx.clip()
    ctx.drawLinearGradient(
        linearGradient([color(0xFB_FB_FC), color(0xE3_E6_EA)]),
        start: CGPoint(x: 512, y: capTop.maxY),
        end: CGPoint(x: 512, y: capTop.minY),
        options: []
    )
    ctx.restoreGState()

    // Cursor arrow, unit coordinates with the tip at top-left; y flipped for CoreGraphics.
    let arrow: [(CGFloat, CGFloat)] = [
        (0, 0), (0, 0.74), (0.18, 0.575), (0.31, 0.86), (0.43, 0.805), (0.30, 0.525), (0.53, 0.525),
    ]
    let arrowOrigin = CGPoint(x: 400, y: 660)
    let arrowScale: CGFloat = 300
    let arrowPath = CGMutablePath()
    for (index, point) in arrow.enumerated() {
        let mapped = CGPoint(x: arrowOrigin.x + point.0 * arrowScale, y: arrowOrigin.y - point.1 * arrowScale)
        if index == 0 {
            arrowPath.move(to: mapped)
        } else {
            arrowPath.addLine(to: mapped)
        }
    }
    arrowPath.closeSubpath()
    ctx.addPath(arrowPath)
    ctx.setFillColor(color(0x1F_23_29))
    ctx.setStrokeColor(color(0xFF_FF_FF))
    ctx.setLineWidth(14)
    ctx.setLineJoin(.round)
    ctx.drawPath(using: .fillStroke)

    // Amber hint badge
    let badge = CGRect(x: 610, y: 600, width: 190, height: 130)
    let badgePath = CGPath(roundedRect: badge, cornerWidth: 40, cornerHeight: 40, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: color(0x00_00_00, alpha: 0.3))
    ctx.addPath(badgePath)
    ctx.setFillColor(color(0xFF_B2_3F))
    ctx.fillPath()
    ctx.restoreGState()

    let font = NSFont.systemFont(ofSize: 92, weight: .heavy)
    let text = NSAttributedString(string: "F", attributes: [
        .font: font,
        .foregroundColor: NSColor(cgColor: color(0x2A_1C_05)) ?? .black,
    ])
    let line = CTLineCreateWithAttributedString(text)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    ctx.textPosition = CGPoint(
        x: badge.midX - bounds.width / 2 - bounds.minX,
        y: badge.midY - bounds.height / 2 - bounds.minY
    )
    CTLineDraw(line, ctx)
}

func renderPNG(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    let ctx = context.cgContext
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    drawIcon(in: ctx)
    context.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let entries: [(points: Int, scale: Int)] = [
    (16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2),
]
var images: [[String: String]] = []
for entry in entries {
    let suffix = entry.scale == 1 ? "" : "@\(entry.scale)x"
    let filename = "icon_\(entry.points)x\(entry.points)\(suffix).png"
    try renderPNG(pixels: entry.points * entry.scale).write(to: outputDirectory.appendingPathComponent(filename))
    images.append([
        "filename": filename,
        "idiom": "mac",
        "scale": "\(entry.scale)x",
        "size": "\(entry.points)x\(entry.points)",
    ])
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: outputDirectory.appendingPathComponent("Contents.json"))
FileHandle.standardError.write(Data("Wrote \(entries.count) placeholder icons to \(outputDirectory.path)\n".utf8))
