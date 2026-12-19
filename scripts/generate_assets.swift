#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// MARK: - Helpers

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

/// Approximates Apple's continuous-corner squircle path inside `rect`.
func squirclePath(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
    let bezier = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    let path = CGMutablePath()
    var points = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<bezier.elementCount {
        let type = bezier.element(at: i, associatedPoints: &points)
        switch type {
        case .moveTo:
            path.move(to: points[0])
        case .lineTo:
            path.addLine(to: points[0])
        case .curveTo, .cubicCurveTo:
            path.addCurve(to: points[2], control1: points[0], control2: points[1])
        case .quadraticCurveTo:
            path.addQuadCurve(to: points[1], control: points[0])
        case .closePath:
            path.closeSubpath()
        @unknown default:
            break
        }
    }
    return path
}

func makeBitmapContext(width: Int, height: Int) -> CGContext {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "GenerateAssets", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG for \(url.path)"])
    }
    try data.write(to: url, options: .atomic)
}

// MARK: - Wren Palette & Mark

let inkColor = rgba(30, 26, 23)          // #1E1A17
let wrenOrange = rgba(255, 122, 69)      // #FF7A45
let creamColor = rgba(251, 248, 243)     // #FBF8F3

/// The W: one rounded stroke, in a 96-unit square with origin top-left and y down.
let wrenPoints: [CGPoint] = [
    CGPoint(x: 20, y: 34), CGPoint(x: 33, y: 64), CGPoint(x: 48, y: 42),
    CGPoint(x: 63, y: 64), CGPoint(x: 76, y: 34)
]

// MARK: - Core App Icon Renderer (1024x1024 logical space, bottom-left origin)

func drawWrenIcon(in ctx: CGContext, size: CGFloat, includeOuterPadding: Bool = true) {
    let scale = size / 1024.0
    ctx.saveGState()
    ctx.scaleBy(x: scale, y: scale)

    // macOS HIG icon canvas: 824x824 squircle centered in 1024x1024
    let pad: CGFloat = includeOuterPadding ? 100.0 : 0.0
    let boxSize: CGFloat = 1024.0 - pad * 2.0
    let boxRect = CGRect(x: pad, y: pad, width: boxSize, height: boxSize)
    let squircle = squirclePath(in: boxRect, cornerRadius: boxSize * 0.225)

    // Ink squircle with the standard soft drop shadow
    ctx.saveGState()
    if includeOuterPadding {
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgba(0, 0, 0, 0.30))
    }
    ctx.addPath(squircle)
    ctx.setFillColor(inkColor)
    ctx.fillPath()
    ctx.restoreGState()

    // The orange W. Small sizes get a thicker stroke so the W stays legible.
    let unit = boxSize / 96.0
    let strokeUnits: CGFloat = size < 64 ? 12 : 10
    let path = CGMutablePath()
    for (i, p) in wrenPoints.enumerated() {
        let point = CGPoint(x: pad + p.x * unit, y: pad + (96 - p.y) * unit)
        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    ctx.addPath(path)
    ctx.setStrokeColor(wrenOrange)
    ctx.setLineWidth(strokeUnits * unit)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()

    ctx.restoreGState()
}

// MARK: - SVG Generator (assets/logo.svg)

func generateLogoSVG() -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="512" height="512" fill="none">
      <title>Wren</title>
      <rect x="2" y="2" width="96" height="96" rx="22" fill="#1E1A17"/>
      <path d="M22 36 L35 66 L50 44 L65 66 L78 36" stroke="#FF7A45" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>
    </svg>
    """
}

// MARK: - Hero Banner Renderer (assets/hero-banner.png, 1600x520)

func renderHeroBanner(to url: URL) throws {
    let width = 1600
    let height = 520
    let ctx = makeBitmapContext(width: width, height: height)

    let fullRect = CGRect(x: 0, y: 0, width: width, height: height)
    let bannerPath = squirclePath(in: fullRect, cornerRadius: 36)
    ctx.addPath(bannerPath)
    ctx.clip()

    // Warm cream ground
    ctx.setFillColor(creamColor)
    ctx.fill(fullRect)

    // App icon on the left
    ctx.saveGState()
    ctx.translateBy(x: 112, y: 90)
    drawWrenIcon(in: ctx, size: 340, includeOuterPadding: true)
    ctx.restoreGState()

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    // Wordmark
    let titleAttr: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 110, weight: .bold),
        .foregroundColor: NSColor(cgColor: inkColor)!,
        .kern: -3.0
    ]
    NSAttributedString(string: "Wren", attributes: titleAttr).draw(at: NSPoint(x: 492, y: 262))

    // Tagline
    let taglineAttr: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 36, weight: .medium),
        .foregroundColor: NSColor(srgbRed: 74 / 255, green: 66 / 255, blue: 60 / 255, alpha: 1),
        .kern: -0.4
    ]
    NSAttributedString(string: "Hold Caps Lock. Talk. Wren types.", attributes: taglineAttr)
        .draw(at: NSPoint(x: 496, y: 206))

    // Feature pills: orange tint on cream
    let pills = ["Native macOS Swift", "$0/mo BYOK · Groq", "Hold & 2× Tap Hands-Free"]
    let pillFont = NSFont.systemFont(ofSize: 20, weight: .semibold)
    let pillText = NSColor(srgbRed: 180 / 255, green: 70 / 255, blue: 28 / 255, alpha: 1) // #B4461C
    var pillX: CGFloat = 496
    let pillY: CGFloat = 128
    for text in pills {
        let attrStr = NSAttributedString(string: text, attributes: [.font: pillFont, .foregroundColor: pillText])
        let textSize = attrStr.size()
        let pillW = textSize.width + 38
        let pillH: CGFloat = 44
        let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(rgba(255, 122, 69, 0.12))
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(rgba(255, 122, 69, 0.45))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        attrStr.draw(at: NSPoint(x: pillX + 19, y: pillY + (pillH - textSize.height) / 2 + 1))
        pillX += pillW + 16
    }

    NSGraphicsContext.restoreGraphicsState()

    // Subtle outer border
    let outerBorder = squirclePath(in: fullRect.insetBy(dx: 1.5, dy: 1.5), cornerRadius: 34.5)
    ctx.addPath(outerBorder)
    ctx.setStrokeColor(rgba(30, 26, 23, 0.10))
    ctx.setLineWidth(3.0)
    ctx.strokePath()

    guard let cgImage = ctx.makeImage() else {
        throw NSError(domain: "GenerateAssets", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to render hero banner"])
    }
    try writePNG(cgImage, to: url)
}

// MARK: - Main Execution

let fileManager = FileManager.default
let scriptURL = URL(fileURLWithPath: #filePath)
let rootDir = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let assetsDir = rootDir.appendingPathComponent("assets", isDirectory: true)
let iconsetDir = assetsDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let icnsURL = assetsDir.appendingPathComponent("AppIcon.icns", isDirectory: false)
let svgURL = assetsDir.appendingPathComponent("logo.svg", isDirectory: false)
let heroURL = assetsDir.appendingPathComponent("hero-banner.png", isDirectory: false)

try fileManager.createDirectory(at: assetsDir, withIntermediateDirectories: true)
if fileManager.fileExists(atPath: iconsetDir.path) {
    try fileManager.removeItem(at: iconsetDir)
}
try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let iconSpecs: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

print("Generating AppIcon.iconset (16px..1024px)...")
for spec in iconSpecs {
    let ctx = makeBitmapContext(width: spec.pixels, height: spec.pixels)
    drawWrenIcon(in: ctx, size: CGFloat(spec.pixels), includeOuterPadding: true)
    guard let image = ctx.makeImage() else {
        throw NSError(domain: "GenerateAssets", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGImage for \(spec.name)"])
    }
    try writePNG(image, to: iconsetDir.appendingPathComponent(spec.name))
}

print("Compiling \(icnsURL.path) via iconutil...")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    throw NSError(domain: "GenerateAssets", code: Int(iconutil.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "iconutil exited with status \(iconutil.terminationStatus)"])
}

// Clean up intermediate .iconset directory so repo stays tidy
try? fileManager.removeItem(at: iconsetDir)

print("Writing \(svgURL.path)...")
try generateLogoSVG().write(to: svgURL, atomically: true, encoding: .utf8)

print("Rendering \(heroURL.path)...")
try renderHeroBanner(to: heroURL)

print("Done! Generated:")
print("  - \(icnsURL.path)")
print("  - \(svgURL.path)")
print("  - \(heroURL.path)")
