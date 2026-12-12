#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics

/// 使用原生 CoreGraphics 绘制 Apple 工业设计风格的 1024x1024 经典 iPod Classic macOS 应用图标
func renderIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    let cs = CGColorSpaceCreateDeviceRGB()

    // 1. macOS 标准圆角矩形底座（留出标准 10% 边距以贴合 Dock 视觉大小）
    let inset = size * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // 外阴影
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.018),
        blur: size * 0.04,
        color: CGColor(colorSpace: cs, components: [0, 0, 0, 0.28])!
    )
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.95, 0.96, 0.98, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // 阳极氧化铝银白渐变背景
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bgColors = [
        CGColor(colorSpace: cs, components: [0.98, 0.985, 0.995, 1.0])!,
        CGColor(colorSpace: cs, components: [0.89, 0.905, 0.93, 1.0])!,
        CGColor(colorSpace: cs, components: [0.81, 0.83, 0.865, 1.0])!
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.midX, y: cardRect.minY),
        options: []
    )

    // 顶部柔和环境光
    let glowColors = [
        CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.55])!,
        CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.0])!
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: cardRect.midX, y: cardRect.maxY),
        startRadius: 0,
        endCenter: CGPoint(x: cardRect.midX, y: cardRect.maxY),
        endRadius: cardRect.width * 0.75,
        options: []
    )
    ctx.restoreGState()

    // 底座微弱高光描边
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.75])!)
    ctx.setLineWidth(size * 0.004)
    ctx.strokePath()
    ctx.restoreGState()

    // 2. 居中的经典 iPod Classic 机身轮廓
    let bodyWidth = cardRect.width * 0.58
    let bodyHeight = cardRect.height * 0.80
    let bodyRect = CGRect(
        x: cardRect.midX - bodyWidth / 2,
        y: cardRect.midY - bodyHeight / 2,
        width: bodyWidth,
        height: bodyHeight
    )
    let bodyRadius = bodyWidth * 0.14
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: bodyRadius, cornerHeight: bodyRadius, transform: nil)

    // 机身投影
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.014),
        blur: size * 0.032,
        color: CGColor(colorSpace: cs, components: [0.05, 0.08, 0.14, 0.25])!
    )
    ctx.addPath(bodyPath)
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.99, 0.99, 1.0, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // 机身拉丝白银渐变
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let bodyColors = [
        CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 1.0])!,
        CGColor(colorSpace: cs, components: [0.95, 0.96, 0.975, 1.0])!,
        CGColor(colorSpace: cs, components: [0.89, 0.905, 0.93, 1.0])!
    ] as CFArray
    let bodyGrad = CGGradient(colorsSpace: cs, colors: bodyColors, locations: [0.0, 0.65, 1.0])!
    ctx.drawLinearGradient(
        bodyGrad,
        start: CGPoint(x: bodyRect.minX, y: bodyRect.maxY),
        end: CGPoint(x: bodyRect.maxX, y: bodyRect.minY),
        options: []
    )
    ctx.restoreGState()

    // 机身精致细边框
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.68, 0.71, 0.76, 0.8])!)
    ctx.setLineWidth(size * 0.004)
    ctx.strokePath()
    ctx.restoreGState()

    // 3. iPod 彩色屏幕（深邃蓝青渐变 + 动态音频波形）
    let screenMarginX = bodyWidth * 0.105
    let screenMarginTop = bodyHeight * 0.08
    let screenWidth = bodyWidth - screenMarginX * 2
    let screenHeight = bodyHeight * 0.365
    let screenRect = CGRect(
        x: bodyRect.minX + screenMarginX,
        y: bodyRect.maxY - screenMarginTop - screenHeight,
        width: screenWidth,
        height: screenHeight
    )
    let screenRadius = screenWidth * 0.065
    let screenPath = CGPath(roundedRect: screenRect, cornerWidth: screenRadius, cornerHeight: screenRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(screenPath)
    ctx.clip()

    let screenColors = [
        CGColor(colorSpace: cs, components: [0.07, 0.17, 0.34, 1.0])!,
        CGColor(colorSpace: cs, components: [0.09, 0.36, 0.62, 1.0])!,
        CGColor(colorSpace: cs, components: [0.12, 0.62, 0.78, 1.0])!
    ] as CFArray
    let screenGrad = CGGradient(colorsSpace: cs, colors: screenColors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        screenGrad,
        start: CGPoint(x: screenRect.minX, y: screenRect.maxY),
        end: CGPoint(x: screenRect.maxX, y: screenRect.minY),
        options: []
    )

    // 屏幕顶部状态栏微条
    let topBarHeight = screenHeight * 0.16
    ctx.setFillColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.14])!)
    ctx.fill(CGRect(x: screenRect.minX, y: screenRect.maxY - topBarHeight, width: screenWidth, height: topBarHeight))

    // 屏幕内居中均衡器音频波形（9 根圆角声波柱）
    let barHeights: [CGFloat] = [0.22, 0.42, 0.68, 0.52, 0.84, 0.62, 0.74, 0.38, 0.24]
    let barCount = barHeights.count
    let waveAreaWidth = screenWidth * 0.72
    let barSpacing = waveAreaWidth / CGFloat(barCount)
    let barWidth = barSpacing * 0.54
    let waveStartX = screenRect.midX - waveAreaWidth / 2 + (barSpacing - barWidth) / 2
    let waveCenterY = screenRect.minY + (screenHeight - topBarHeight) * 0.5
    let maxWaveHeight = (screenHeight - topBarHeight) * 0.70

    for (idx, hRatio) in barHeights.enumerated() {
        let h = maxWaveHeight * hRatio
        let bx = waveStartX + CGFloat(idx) * barSpacing
        let by = waveCenterY - h / 2
        let barRect = CGRect(x: bx, y: by, width: barWidth, height: h)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)
        ctx.addPath(barPath)
        let alpha: CGFloat = (idx == 4) ? 0.98 : 0.88
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.93, 0.99, 1.0, alpha])!)
        ctx.fillPath()
    }

    // 屏幕玻璃斜向高光
    ctx.beginPath()
    ctx.move(to: CGPoint(x: screenRect.minX, y: screenRect.maxY))
    ctx.addLine(to: CGPoint(x: screenRect.maxX, y: screenRect.maxY))
    ctx.addLine(to: CGPoint(x: screenRect.minX, y: screenRect.minY + screenHeight * 0.35))
    ctx.closePath()
    ctx.setFillColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.08])!)
    ctx.fillPath()
    ctx.restoreGState()

    // 屏幕内凹边框
    ctx.saveGState()
    ctx.addPath(screenPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.12, 0.16, 0.22, 0.55])!)
    ctx.setLineWidth(size * 0.005)
    ctx.strokePath()
    ctx.restoreGState()

    // 4. 经典 Click Wheel 滚轮
    let wheelDiameter = bodyWidth * 0.68
    let lowerRegionTop = screenRect.minY
    let lowerRegionBottom = bodyRect.minY
    let wheelCenter = CGPoint(
        x: bodyRect.midX,
        y: (lowerRegionTop + lowerRegionBottom) / 2
    )
    let wheelRect = CGRect(
        x: wheelCenter.x - wheelDiameter / 2,
        y: wheelCenter.y - wheelDiameter / 2,
        width: wheelDiameter,
        height: wheelDiameter
    )

    // 滚轮外环（浅灰磨砂质感）
    ctx.saveGState()
    let wheelPath = CGPath(ellipseIn: wheelRect, transform: nil)
    ctx.addPath(wheelPath)
    ctx.clip()
    let wheelColors = [
        CGColor(colorSpace: cs, components: [0.86, 0.88, 0.905, 1.0])!,
        CGColor(colorSpace: cs, components: [0.80, 0.825, 0.855, 1.0])!
    ] as CFArray
    let wheelGrad = CGGradient(colorsSpace: cs, colors: wheelColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        wheelGrad,
        start: CGPoint(x: wheelRect.midX, y: wheelRect.maxY),
        end: CGPoint(x: wheelRect.midX, y: wheelRect.minY),
        options: []
    )
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(wheelPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.65, 0.68, 0.73, 0.75])!)
    ctx.setLineWidth(size * 0.003)
    ctx.strokePath()
    ctx.restoreGState()

    // Click Wheel 四个方向的极简刻度点
    let dotRadius = wheelDiameter * 0.024
    let dotOffset = wheelDiameter * 0.365
    let dotPositions = [
        CGPoint(x: wheelCenter.x, y: wheelCenter.y + dotOffset),
        CGPoint(x: wheelCenter.x, y: wheelCenter.y - dotOffset),
        CGPoint(x: wheelCenter.x - dotOffset, y: wheelCenter.y),
        CGPoint(x: wheelCenter.x + dotOffset, y: wheelCenter.y)
    ]
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.46, 0.49, 0.54, 0.85])!)
    for pt in dotPositions {
        ctx.fillEllipse(in: CGRect(x: pt.x - dotRadius, y: pt.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
    }

    // 滚轮中心确认键
    let centerBtnDiameter = wheelDiameter * 0.36
    let centerBtnRect = CGRect(
        x: wheelCenter.x - centerBtnDiameter / 2,
        y: wheelCenter.y - centerBtnDiameter / 2,
        width: centerBtnDiameter,
        height: centerBtnDiameter
    )
    ctx.saveGState()
    let centerPath = CGPath(ellipseIn: centerBtnRect, transform: nil)
    ctx.addPath(centerPath)
    ctx.clip()
    let centerColors = [
        CGColor(colorSpace: cs, components: [0.99, 0.995, 1.0, 1.0])!,
        CGColor(colorSpace: cs, components: [0.90, 0.915, 0.94, 1.0])!
    ] as CFArray
    let centerGrad = CGGradient(colorsSpace: cs, colors: centerColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        centerGrad,
        start: CGPoint(x: centerBtnRect.midX, y: centerBtnRect.maxY),
        end: CGPoint(x: centerBtnRect.midX, y: centerBtnRect.minY),
        options: []
    )
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(centerPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.68, 0.71, 0.76, 0.75])!)
    ctx.setLineWidth(size * 0.003)
    ctx.strokePath()
    ctx.restoreGState()

    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, to url: URL, pixelSize: Int) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 2)
    }
    try pngData.write(to: url)
}

let args = CommandLine.arguments
let outDir = args.count > 1 ? URL(fileURLWithPath: args[1], isDirectory: true) : URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconsetDir = outDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)

let fm = FileManager.default
try? fm.removeItem(at: iconsetDir)
try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let master = renderIcon(size: 1024)
try savePNG(master, to: outDir.appendingPathComponent("AppIcon-1024.png"), pixelSize: 1024)

let entries: [(String, Int)] = [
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

for (filename, px) in entries {
    let img = renderIcon(size: CGFloat(px))
    try savePNG(img, to: iconsetDir.appendingPathComponent(filename), pixelSize: px)
}

print("✔ 已生成图标资源集: \(iconsetDir.path)")
