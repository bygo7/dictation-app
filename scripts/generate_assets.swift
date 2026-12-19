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

// MARK: - Core App Icon Renderer (1024x1024 logical space, bottom-left origin)

func drawCapsFlowIcon(in ctx: CGContext, size: CGFloat, includeOuterPadding: Bool = true) {
    let scale = size / 1024.0
    ctx.saveGState()
    ctx.scaleBy(x: scale, y: scale)

    // macOS HIG icon canvas: 824x824 squircle centered in 1024x1024
    let pad: CGFloat = includeOuterPadding ? 100.0 : 0.0
    let boxSize: CGFloat = 1024.0 - pad * 2.0
    let boxRect = CGRect(x: pad, y: pad, width: boxSize, height: boxSize)
    let cornerRadius = boxSize * 0.225
    let squircle = squirclePath(in: boxRect, cornerRadius: cornerRadius)

    // 1. Subtle drop shadow for HIG icon presentation
    if includeOuterPadding {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: rgba(0, 0, 0, 0.48))
        ctx.addPath(squircle)
        ctx.setFillColor(rgba(11, 13, 20))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Clip to squircle for all interior layers
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // 2. Deep obsidian-navy radial gradient (#161B2E -> #0B0D14)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bgGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(24, 30, 52),
            rgba(16, 20, 35),
            rgba(11, 13, 20)
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawRadialGradient(
        bgGradient,
        startCenter: CGPoint(x: boxRect.minX + boxSize * 0.34, y: boxRect.maxY - boxSize * 0.28),
        startRadius: 20,
        endCenter: CGPoint(x: boxRect.midX, y: boxRect.midY),
        endRadius: boxSize * 0.78,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // 3. Ambient electric-indigo / cyan glow behind right wave bars
    let waveGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(99, 102, 241, 0.34),
            rgba(34, 211, 238, 0.14),
            rgba(34, 211, 238, 0.0)
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawRadialGradient(
        waveGlow,
        startCenter: CGPoint(x: boxRect.minX + boxSize * 0.72, y: boxRect.midY),
        startRadius: 0,
        endCenter: CGPoint(x: boxRect.minX + boxSize * 0.72, y: boxRect.midY),
        endRadius: boxSize * 0.44,
        options: [.drawsBeforeStartLocation]
    )

    // 4. Subtle top glass specular highlight
    let topSheen = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(255, 255, 255, 0.12),
            rgba(255, 255, 255, 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        topSheen,
        start: CGPoint(x: boxRect.midX, y: boxRect.maxY),
        end: CGPoint(x: boxRect.midX, y: boxRect.maxY - boxSize * 0.38),
        options: []
    )

    // 5. Tactile Keycap on the left-center
    let keycapW = boxSize * 0.45
    let keycapH = boxSize * 0.45
    let keycapX = boxRect.minX + boxSize * 0.125
    let keycapY = boxRect.midY - keycapH * 0.5
    let keycapRect = CGRect(x: keycapX, y: keycapY, width: keycapW, height: keycapH)
    let keycapRadius = keycapW * 0.22
    let keycapPath = squirclePath(in: keycapRect, cornerRadius: keycapRadius)

    // Keycap base shadow (tactile depth)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgba(0, 0, 0, 0.65))
    ctx.addPath(keycapPath)
    ctx.setFillColor(rgba(22, 26, 42))
    ctx.fillPath()
    ctx.restoreGState()

    // Keycap body gradient (slate-obsidian with subtle indigo tint)
    ctx.saveGState()
    ctx.addPath(keycapPath)
    ctx.clip()
    let keycapFill = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(46, 54, 82),
            rgba(28, 33, 52),
            rgba(20, 24, 38)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        keycapFill,
        start: CGPoint(x: keycapRect.midX, y: keycapRect.maxY),
        end: CGPoint(x: keycapRect.midX, y: keycapRect.minY),
        options: []
    )

    // Keycap inner top concave dish highlight
    let innerDishRect = keycapRect.insetBy(dx: keycapW * 0.06, dy: keycapH * 0.06)
    let innerDishPath = squirclePath(in: innerDishRect, cornerRadius: keycapRadius * 0.82)
    ctx.addPath(innerDishPath)
    ctx.setStrokeColor(rgba(255, 255, 255, 0.08))
    ctx.setLineWidth(3.0)
    ctx.strokePath()
    ctx.restoreGState()

    // Keycap crisp rim border (gradient from top-left white/indigo to right electric-indigo morph)
    ctx.saveGState()
    ctx.addPath(keycapPath)
    ctx.setLineWidth(5.5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let keycapBorderGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(255, 255, 255, 0.34),
            rgba(139, 92, 246, 0.55),
            rgba(99, 102, 241, 0.85)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        keycapBorderGrad,
        start: CGPoint(x: keycapRect.minX, y: keycapRect.maxY),
        end: CGPoint(x: keycapRect.maxX, y: keycapRect.minY),
        options: []
    )
    ctx.restoreGState()

    // 6. Crisp Vector Caps Lock Glyph (⇪) inside keycap
    // Arrow head + stem + horizontal bar below, centered cleanly
    let cx = keycapRect.midX
    let cy = keycapRect.midY
    let unit = keycapW * 0.44 // ~163px at 824 box

    let arrowPath = CGMutablePath()
    // Hollow bold outline style (clean Apple ⇪ silhouette)
    let arrowTopY = cy + unit * 0.52
    let arrowShoulderY = cy + unit * 0.03
    let arrowBaseY = cy - unit * 0.20
    let headHalfW = unit * 0.52
    let stemHalfW = unit * 0.23

    arrowPath.move(to: CGPoint(x: cx, y: arrowTopY))
    arrowPath.addLine(to: CGPoint(x: cx + headHalfW, y: arrowShoulderY))
    arrowPath.addLine(to: CGPoint(x: cx + stemHalfW, y: arrowShoulderY))
    arrowPath.addLine(to: CGPoint(x: cx + stemHalfW, y: arrowBaseY))
    arrowPath.addLine(to: CGPoint(x: cx - stemHalfW, y: arrowBaseY))
    arrowPath.addLine(to: CGPoint(x: cx - stemHalfW, y: arrowShoulderY))
    arrowPath.addLine(to: CGPoint(x: cx - headHalfW, y: arrowShoulderY))
    arrowPath.closeSubpath()

    // Base bar under arrow
    let barRect = CGRect(
        x: cx - stemHalfW - unit * 0.02,
        y: cy - unit * 0.50,
        width: (stemHalfW + unit * 0.02) * 2.0,
        height: unit * 0.16
    )
    let barPath = CGPath(roundedRect: barRect, cornerWidth: unit * 0.06, cornerHeight: unit * 0.06, transform: nil)

    // Subtle glow behind glyph
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 16, color: rgba(139, 92, 246, 0.45))
    ctx.addPath(arrowPath)
    ctx.addPath(barPath)
    ctx.setFillColor(rgba(244, 246, 255, 0.96))
    ctx.fillPath()
    ctx.restoreGState()

    // 7. Seamlessly morphing 3 Glowing Audio Wave Bars on the right
    // (#6366F1 electric-indigo -> #8B5CF6 violet -> #22D3EE cyan)
    let barWidth = boxSize * 0.068
    let barGap = boxSize * 0.044
    let firstBarX = keycapRect.maxX + boxSize * 0.045
    let barSpecs: [(heightFactor: CGFloat, topColor: CGColor, bottomColor: CGColor, glow: CGColor)] = [
        (0.28, rgba(129, 140, 248), rgba(99, 102, 241), rgba(99, 102, 241, 0.65)),
        (0.46, rgba(167, 139, 250), rgba(139, 92, 246), rgba(139, 92, 246, 0.70)),
        (0.32, rgba(103, 232, 249), rgba(34, 211, 238), rgba(34, 211, 238, 0.70))
    ]

    for (index, spec) in barSpecs.enumerated() {
        let bx = firstBarX + CGFloat(index) * (barWidth + barGap)
        let bh = boxSize * spec.heightFactor
        let by = boxRect.midY - bh * 0.5
        let rect = CGRect(x: bx, y: by, width: barWidth, height: bh)
        let pill = CGPath(roundedRect: rect, cornerWidth: barWidth * 0.5, cornerHeight: barWidth * 0.5, transform: nil)

        // Outer neon bloom
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 24, color: spec.glow)
        ctx.addPath(pill)
        ctx.setFillColor(spec.topColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Crisp vertical gradient fill
        ctx.saveGState()
        ctx.addPath(pill)
        ctx.clip()
        let barGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [spec.topColor, spec.bottomColor] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawLinearGradient(
            barGrad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
        ctx.restoreGState()
    }

    // 8. Inner glass rim stroke around outer squircle
    let innerRim = squirclePath(in: boxRect.insetBy(dx: 2.0, dy: 2.0), cornerRadius: cornerRadius - 2.0)
    ctx.saveGState()
    ctx.addPath(innerRim)
    ctx.setLineWidth(4.0)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(255, 255, 255, 0.26),
            rgba(139, 92, 246, 0.16),
            rgba(255, 255, 255, 0.04)
        ] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawLinearGradient(
        rimGrad,
        start: CGPoint(x: boxRect.midX, y: boxRect.maxY),
        end: CGPoint(x: boxRect.midX, y: boxRect.minY),
        options: []
    )
    ctx.restoreGState()

    ctx.restoreGState() // end squircle clip
    ctx.restoreGState() // end scale
}

// MARK: - SVG Generator (assets/logo.svg)

func generateLogoSVG() -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512" fill="none">
      <defs>
        <radialGradient id="bg" cx="35%" cy="28%" r="78%">
          <stop offset="0%" stop-color="#181E34"/>
          <stop offset="52%" stop-color="#101423"/>
          <stop offset="100%" stop-color="#0B0D14"/>
        </radialGradient>
        <radialGradient id="waveAura" cx="72%" cy="50%" r="44%">
          <stop offset="0%" stop-color="#6366F1" stop-opacity="0.34"/>
          <stop offset="45%" stop-color="#22D3EE" stop-opacity="0.14"/>
          <stop offset="100%" stop-color="#22D3EE" stop-opacity="0"/>
        </radialGradient>
        <linearGradient id="topSheen" x1="0.5" y1="0" x2="0.5" y2="0.38">
          <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.12"/>
          <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0"/>
        </linearGradient>
        <linearGradient id="keycapFill" x1="0.5" y1="0" x2="0.5" y2="1">
          <stop offset="0%" stop-color="#2E3652"/>
          <stop offset="55%" stop-color="#1C2134"/>
          <stop offset="100%" stop-color="#141826"/>
        </linearGradient>
        <linearGradient id="keycapBorder" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.34"/>
          <stop offset="55%" stop-color="#8B5CF6" stop-opacity="0.55"/>
          <stop offset="100%" stop-color="#6366F1" stop-opacity="0.88"/>
        </linearGradient>
        <linearGradient id="bar1" x1="0.5" y1="0" x2="0.5" y2="1">
          <stop offset="0%" stop-color="#818CF8"/>
          <stop offset="100%" stop-color="#6366F1"/>
        </linearGradient>
        <linearGradient id="bar2" x1="0.5" y1="0" x2="0.5" y2="1">
          <stop offset="0%" stop-color="#A78BFA"/>
          <stop offset="100%" stop-color="#8B5CF6"/>
        </linearGradient>
        <linearGradient id="bar3" x1="0.5" y1="0" x2="0.5" y2="1">
          <stop offset="0%" stop-color="#67E8F9"/>
          <stop offset="100%" stop-color="#22D3EE"/>
        </linearGradient>
        <linearGradient id="rimGrad" x1="0.5" y1="0" x2="0.5" y2="1">
          <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.28"/>
          <stop offset="50%" stop-color="#8B5CF6" stop-opacity="0.16"/>
          <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0.04"/>
        </linearGradient>
        <filter id="glow" x="-40%" y="-40%" width="180%" height="180%">
          <feGaussianBlur stdDeviation="8" result="blur"/>
          <feMerge>
            <feMergeNode in="blur"/>
            <feMergeNode in="SourceGraphic"/>
          </feMerge>
        </filter>
        <filter id="keyShadow" x="-20%" y="-20%" width="140%" height="150%">
          <feDropShadow dx="0" dy="8" stdDeviation="12" flood-color="#000000" flood-opacity="0.6"/>
        </filter>
      </defs>

      <!-- Obsidian-navy squircle -->
      <rect x="24" y="24" width="464" height="464" rx="104" fill="url(#bg)"/>
      <rect x="24" y="24" width="464" height="464" rx="104" fill="url(#waveAura)"/>
      <rect x="24" y="24" width="464" height="464" rx="104" fill="url(#topSheen)"/>
      <rect x="25.5" y="25.5" width="461" height="461" rx="102.5" stroke="url(#rimGrad)" stroke-width="3"/>

      <!-- Tactile Caps Lock Keycap -->
      <g filter="url(#keyShadow)">
        <rect x="82" y="151.6" width="208.8" height="208.8" rx="46" fill="url(#keycapFill)" stroke="url(#keycapBorder)" stroke-width="3"/>
        <rect x="94.5" y="164.1" width="183.8" height="183.8" rx="37.5" stroke="#FFFFFF" stroke-opacity="0.08" stroke-width="1.8"/>
      </g>

      <!-- Caps Lock Glyph (⇪) -->
      <g fill="#F4F6FF" fill-opacity="0.96">
        <path d="M186.4 208.2 L234.2 253.2 L207.5 253.2 L207.5 274.4 L165.3 274.4 L165.3 253.2 L138.6 253.2 Z"/>
        <rect x="163.5" y="287.5" width="45.8" height="14.7" rx="5.5"/>
      </g>

      <!-- 3 Glowing Audio Wave Bars (#6366F1 -> #8B5CF6 -> #22D3EE) -->
      <g filter="url(#glow)">
        <rect x="311.7" y="191.0" width="31.5" height="130.0" rx="15.75" fill="url(#bar1)"/>
        <rect x="363.6" y="149.3" width="31.5" height="213.4" rx="15.75" fill="url(#bar2)"/>
        <rect x="415.5" y="181.8" width="31.5" height="148.4" rx="15.75" fill="url(#bar3)"/>
      </g>
    </svg>
    """
}

// MARK: - Hero Banner Renderer (assets/hero-banner.png, 1600x520)

func renderHeroBanner(to url: URL) throws {
    let width = 1600
    let height = 520
    let ctx = makeBitmapContext(width: width, height: height)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    let fullRect = CGRect(x: 0, y: 0, width: width, height: height)
    let bannerPath = squirclePath(in: fullRect, cornerRadius: 36)
    ctx.addPath(bannerPath)
    ctx.clip()

    // Background obsidian-navy gradient
    let bgGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(18, 22, 38),
            rgba(11, 13, 20)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 0, y: CGFloat(height)),
        end: CGPoint(x: CGFloat(width), y: 0),
        options: []
    )

    // Left indigo aura behind icon
    let leftAura = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(99, 102, 241, 0.28),
            rgba(139, 92, 246, 0.10),
            rgba(11, 13, 20, 0.0)
        ] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawRadialGradient(
        leftAura,
        startCenter: CGPoint(x: 300, y: 260),
        startRadius: 0,
        endCenter: CGPoint(x: 300, y: 260),
        endRadius: 360,
        options: [.drawsBeforeStartLocation]
    )

    // Right cyan accent aura
    let rightAura = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            rgba(34, 211, 238, 0.16),
            rgba(11, 13, 20, 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        rightAura,
        startCenter: CGPoint(x: 1360, y: 120),
        startRadius: 0,
        endCenter: CGPoint(x: 1360, y: 120),
        endRadius: 420,
        options: [.drawsBeforeStartLocation]
    )

    // Subtle dot grid texture
    ctx.setFillColor(rgba(255, 255, 255, 0.04))
    for gx in stride(from: 36, to: width - 20, by: 36) {
        for gy in stride(from: 36, to: height - 20, by: 36) {
            ctx.fillEllipse(in: CGRect(x: CGFloat(gx), y: CGFloat(gy), width: 2.2, height: 2.2))
        }
    }

    // Draw the CapsFlow App Icon on the left
    ctx.saveGState()
    ctx.translateBy(x: 112, y: 90)
    drawCapsFlowIcon(in: ctx, size: 340, includeOuterPadding: true)
    ctx.restoreGState()

    // Draw typography using NSGraphicsContext (flipped = false -> standard AppKit bottom-left)
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    // Wordmark: "Caps" in crisp white + "Flow" in electric indigo/cyan tint
    let titleFont = NSFont.systemFont(ofSize: 92, weight: .bold)
    let capsAttr: [NSAttributedString.Key: Any] = [
        .font: titleFont,
        .foregroundColor: NSColor(srgbRed: 0.96, green: 0.97, blue: 1.0, alpha: 1.0),
        .kern: -2.2
    ]
    let flowAttr: [NSAttributedString.Key: Any] = [
        .font: titleFont,
        .foregroundColor: NSColor(srgbRed: 0.55, green: 0.62, blue: 1.0, alpha: 1.0),
        .kern: -2.2
    ]
    let wordmark = NSMutableAttributedString(string: "Caps", attributes: capsAttr)
    wordmark.append(NSAttributedString(string: "Flow", attributes: flowAttr))
    wordmark.draw(at: NSPoint(x: 492, y: 274))

    // Tagline: "Hold Caps Lock. Words flow."
    let taglineFont = NSFont.systemFont(ofSize: 34, weight: .medium)
    let taglineAttr: [NSAttributedString.Key: Any] = [
        .font: taglineFont,
        .foregroundColor: NSColor(srgbRed: 0.72, green: 0.76, blue: 0.88, alpha: 1.0),
        .kern: -0.4
    ]
    NSAttributedString(string: "Hold Caps Lock. Words flow.", attributes: taglineAttr)
        .draw(at: NSPoint(x: 496, y: 214))

    // 3 Feature Pill Badges
    let pills = [
        ("Native macOS Swift", rgba(99, 102, 241, 0.22), rgba(165, 180, 252, 0.95), rgba(99, 102, 241, 0.45)),
        ("$0/mo BYOK · Groq", rgba(139, 92, 246, 0.22), rgba(196, 181, 253, 0.95), rgba(139, 92, 246, 0.45)),
        ("Hold & 2× Tap Hands-Free", rgba(34, 211, 238, 0.16), rgba(103, 232, 249, 0.95), rgba(34, 211, 238, 0.40))
    ]
    let pillFont = NSFont.systemFont(ofSize: 20, weight: .semibold)
    var pillX: CGFloat = 496
    let pillY: CGFloat = 128
    for (text, fillCol, textCol, strokeCol) in pills {
        let attrStr = NSAttributedString(string: text, attributes: [
            .font: pillFont,
            .foregroundColor: NSColor(cgColor: textCol)!
        ])
        let textSize = attrStr.size()
        let pillW = textSize.width + 38
        let pillH: CGFloat = 44
        let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)

        ctx.addPath(pillPath)
        ctx.setFillColor(fillCol)
        ctx.fillPath()

        ctx.addPath(pillPath)
        ctx.setStrokeColor(strokeCol)
        ctx.setLineWidth(1.5)
        ctx.strokePath()

        attrStr.draw(at: NSPoint(x: pillX + 19, y: pillY + (pillH - textSize.height) / 2 + 1))
        pillX += pillW + 16
    }

    NSGraphicsContext.restoreGraphicsState()

    // Outer subtle border
    let outerBorder = squirclePath(in: fullRect.insetBy(dx: 1.5, dy: 1.5), cornerRadius: 34.5)
    ctx.addPath(outerBorder)
    ctx.setStrokeColor(rgba(255, 255, 255, 0.12))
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
    drawCapsFlowIcon(in: ctx, size: CGFloat(spec.pixels), includeOuterPadding: true)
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
