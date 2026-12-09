#!/usr/bin/env swift
import AppKit
import CoreGraphics

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-png-1024>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()

guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)

// Outer macOS icon margin & rounded squircle
let iconRect = rect.insetBy(dx: 84, dy: 84)
let squircle = CGPath(roundedRect: iconRect, cornerWidth: 196, cornerHeight: 196, transform: nil)

ctx.saveGState()
ctx.addPath(squircle)
ctx.clip()

// Quiet Studio Ocean Dark subtle vertical gradient
let bgColors = [
    CGColor(red: 0.086, green: 0.125, blue: 0.173, alpha: 1.0), // #16202c
    CGColor(red: 0.118, green: 0.176, blue: 0.243, alpha: 1.0), // #1e2d3e
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: 512, y: 84),
        end: CGPoint(x: 512, y: 940),
        options: []
    )
}
ctx.restoreGState()

// Subtle hairline border
ctx.saveGState()
ctx.addPath(squircle)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.12))
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

// Crisp white page sheet
let pageRect = CGRect(x: 268, y: 214, width: 488, height: 596)
let pagePath = CGPath(roundedRect: pageRect, cornerWidth: 44, cornerHeight: 44, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
ctx.addPath(pagePath)
ctx.setFillColor(CGColor(red: 0.965, green: 0.973, blue: 0.984, alpha: 1.0))
ctx.fillPath()
ctx.restoreGState()

// Accent heading bar (Quiet Studio blue #2563eb)
let headingRect = CGRect(x: 340, y: 668, width: 256, height: 34)
let headingPath = CGPath(roundedRect: headingRect, cornerWidth: 14, cornerHeight: 14, transform: nil)
ctx.addPath(headingPath)
ctx.setFillColor(CGColor(red: 0.145, green: 0.388, blue: 0.922, alpha: 1.0))
ctx.fillPath()

// Clean body lines
let lineSpecs: [(y: CGFloat, w: CGFloat, alpha: CGFloat)] = [
    (592, 344, 0.22),
    (526, 310, 0.18),
    (460, 344, 0.18),
    (394, 240, 0.16),
    (310, 300, 0.16),
]
for spec in lineSpecs {
    let r = CGRect(x: 340, y: spec.y, width: spec.w, height: 22)
    let p = CGPath(roundedRect: r, cornerWidth: 11, cornerHeight: 11, transform: nil)
    ctx.addPath(p)
    ctx.setFillColor(CGColor(red: 0.12, green: 0.15, blue: 0.20, alpha: spec.alpha))
    ctx.fillPath()
}

// Small blue dot indicator at bottom-right of sheet
let dotRect = CGRect(x: 642, y: 266, width: 42, height: 42)
ctx.setFillColor(CGColor(red: 0.376, green: 0.647, blue: 0.980, alpha: 1.0))
ctx.fillEllipse(in: dotRect)

guard let image = ctx.makeImage() else {
    fputs("Failed to render image\n", stderr)
    exit(1)
}
let rep = NSBitmapImageRep(cgImage: image)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

try pngData.write(to: URL(fileURLWithPath: outputPath))
