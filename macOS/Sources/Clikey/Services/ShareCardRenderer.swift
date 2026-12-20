import AppKit
import CoreGraphics
import CoreText
import Foundation

/// 高清 @2x「Clikey 键鼠报告分享海报」离屏渲染器（纯 CoreGraphics，毫秒级生成）
enum ShareCardRenderer {
    struct Input {
        let title: String
        let subtitle: String
        let summary: UsageSummary
        let layout: KeyboardLayoutDefinition
        let palette: HeatmapPalette
        let scaleMode: HeatmapScaleMode
        let deviceCount: Int
        let isDark: Bool
    }

    /// 渲染 PNG 字节数据（1200x760pt @2x = 2400x1520 物理像素）
    static func renderPNG(input: Input) -> Data? {
        guard let cgImage = renderImage(input: input) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .png, properties: [:])
    }

    static func renderNSImage(input: Input) -> NSImage? {
        guard let cgImage = renderImage(input: input) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: 1200, height: 760))
    }

    private static func renderImage(input: Input) -> CGImage? {
        let logicalW: CGFloat = 1200
        let logicalH: CGFloat = 760
        let scale: CGFloat = 2.0
        let pxW = Int(logicalW * scale)
        let pxH = Int(logicalH * scale)

        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: pxW,
                height: pxH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        // 转为左上角原点坐标系，方便与键盘布局和卡片坐标 1:1 对齐
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: logicalH)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)

        let dark = input.isDark
        let accent = cgColor(input.palette.heatComponents(for: 0.72), alpha: 1.0, cs: cs)
        let secondary = cgColor(input.palette.heatComponents(for: 0.12), alpha: 1.0, cs: cs)
        let textPrimary = dark ? CGColor(colorSpace: cs, components: [0.95, 0.96, 0.98, 1])! : CGColor(colorSpace: cs, components: [0.10, 0.11, 0.14, 1])!
        let textSecondary = dark ? CGColor(colorSpace: cs, components: [0.64, 0.67, 0.73, 1])! : CGColor(colorSpace: cs, components: [0.42, 0.45, 0.50, 1])!

        // 1. 海报底图
        let bgColors = dark
            ? [CGColor(colorSpace: cs, components: [0.085, 0.09, 0.11, 1])!, CGColor(colorSpace: cs, components: [0.115, 0.12, 0.15, 1])!]
            : [CGColor(colorSpace: cs, components: [0.96, 0.965, 0.978, 1])!, CGColor(colorSpace: cs, components: [0.92, 0.935, 0.96, 1])!]
        if let grad = CGGradient(colorsSpace: cs, colors: bgColors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: logicalW, y: logicalH), options: [])
        }

        // 2. 主内容卡片容器
        let cardRect = CGRect(x: 34, y: 32, width: logicalW - 68, height: logicalH - 64)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 26, cornerHeight: 26, transform: nil)
        ctx.addPath(cardPath)
        ctx.setFillColor(dark ? CGColor(colorSpace: cs, components: [0.135, 0.14, 0.165, 1])! : CGColor(colorSpace: cs, components: [1, 1, 1, 0.97])!)
        ctx.fillPath()
        ctx.addPath(cardPath)
        ctx.setStrokeColor(dark ? CGColor(colorSpace: cs, components: [1, 1, 1, 0.10])! : CGColor(colorSpace: cs, components: [0, 0, 0, 0.08])!)
        ctx.setLineWidth(1.2)
        ctx.strokePath()

        // 3. 顶部品牌与日期标题
        let badgeRect = CGRect(x: 68, y: 64, width: 42, height: 42)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: badgeRect, cornerWidth: 11, cornerHeight: 11, transform: nil))
        ctx.clip()
        let badgeGradColors = [secondary, accent] as CFArray
        if let bgGrad = CGGradient(colorsSpace: cs, colors: badgeGradColors, locations: [0, 1]) {
            ctx.drawLinearGradient(bgGrad, start: badgeRect.origin, end: CGPoint(x: badgeRect.maxX, y: badgeRect.maxY), options: [])
        }
        ctx.restoreGState()
        drawText("C", in: ctx, at: CGPoint(x: badgeRect.midX, y: badgeRect.midY), fontSize: 22, weight: .bold, color: CGColor(colorSpace: cs, components: [1, 1, 1, 1])!, align: .center)

        drawText("Clikey · \(input.title)", in: ctx, at: CGPoint(x: 124, y: 74), fontSize: 23, weight: .bold, color: textPrimary, align: .left)
        let deviceNote = input.deviceCount > 1 ? " · 已整合 \(input.deviceCount) 台设备" : ""
        drawText("\(input.subtitle)\(deviceNote) · \(input.layout.name)", in: ctx, at: CGPoint(x: 124, y: 100), fontSize: 13, weight: .medium, color: textSecondary, align: .left)

        // 右上角色板标识
        drawText("总交互 \(input.summary.totalAllEvents.formatted()) 次", in: ctx, at: CGPoint(x: logicalW - 68, y: 84), fontSize: 15, weight: .semibold, color: accent, align: .right)

        // 4. 4 张 KPI 指标条
        let kpiY: CGFloat = 128
        let kpiH: CGFloat = 76
        let kpiGap: CGFloat = 14
        let kpiTotalW = logicalW - 136
        let kpiW = (kpiTotalW - kpiGap * 3) / 4.0

        let ergo = input.summary.ergonomics
        let lrText = ergo.totalClassified > 0
            ? "左 \(Int((ergo.leftHandRatio * 100).rounded()))% / 右 \(Int((ergo.rightHandRatio * 100).rounded()))%"
            : "暂无分布"

        let kpis: [(String, String, String)] = [
            ("键盘敲击", input.summary.totalKeystrokes.formatted(), input.summary.cachedTopKeys.first.map { "最常按：\($0.displayName) (\($0.count.formatted()))" } ?? "暂无记录"),
            ("鼠标点击", input.summary.totalMouseClicks.formatted(), "左键 \(input.summary.mouseLeftClicks.formatted()) · 滚轮 \(input.summary.mouseScrolls.formatted())"),
            ("峰值时段", input.summary.peakHourBucket?.label ?? "--:--", input.summary.peakHourBucket.map { "该小时 \($0.totalCount.formatted()) 次" } ?? "暂无活跃数据"),
            ("左右手均衡", lrText, "已点亮 \(input.summary.triggeredKeyCount) / \(input.layout.keyCount) 键")
        ]

        for (i, item) in kpis.enumerated() {
            let x = 68 + CGFloat(i) * (kpiW + kpiGap)
            let r = CGRect(x: x, y: kpiY, width: kpiW, height: kpiH)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil))
            ctx.setFillColor(dark ? CGColor(colorSpace: cs, components: [0.18, 0.19, 0.22, 1])! : CGColor(colorSpace: cs, components: [0.965, 0.97, 0.98, 1])!)
            ctx.fillPath()
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil))
            ctx.setStrokeColor(dark ? CGColor(colorSpace: cs, components: [1, 1, 1, 0.08])! : CGColor(colorSpace: cs, components: [0, 0, 0, 0.06])!)
            ctx.setLineWidth(1)
            ctx.strokePath()

            drawText(item.0, in: ctx, at: CGPoint(x: x + 14, y: kpiY + 19), fontSize: 11.5, weight: .medium, color: textSecondary, align: .left)
            drawText(item.1, in: ctx, at: CGPoint(x: x + 14, y: kpiY + 42), fontSize: 21, weight: .bold, color: textPrimary, align: .left)
            drawText(item.2, in: ctx, at: CGPoint(x: x + 14, y: kpiY + 62), fontSize: 10.5, weight: .regular, color: textSecondary, align: .left)
        }

        // 5. 实体键盘热力图主体
        let deckRect = CGRect(x: 68, y: 222, width: logicalW - 136, height: 394)
        ctx.addPath(CGPath(roundedRect: deckRect, cornerWidth: 18, cornerHeight: 18, transform: nil))
        ctx.setFillColor(dark ? CGColor(colorSpace: cs, components: [0.075, 0.08, 0.095, 1])! : CGColor(colorSpace: cs, components: [0.925, 0.932, 0.946, 1])!)
        ctx.fillPath()

        let keyRects = KeyboardHeatmapLayoutEngine.computeKeyRects(for: input.layout, in: deckRect.size)
        let effectiveMax = computeEffectiveMax(summary: input.summary, layout: input.layout)
        for item in keyRects {
            let shifted = item.rect.offsetBy(dx: deckRect.minX, dy: deckRect.minY)
            let count = input.summary.effectiveKeyCount(for: item.spec.keyCode)
            let intensity = normalizedIntensity(count: count, maxCount: effectiveMax, mode: input.scaleMode)

            let kp = CGPath(roundedRect: shifted, cornerWidth: item.cornerRadius, cornerHeight: item.cornerRadius, transform: nil)
            if intensity <= 0.001 {
                ctx.addPath(kp)
                ctx.setFillColor(dark ? CGColor(colorSpace: cs, components: [0.20, 0.21, 0.24, 1])! : CGColor(colorSpace: cs, components: [1, 1, 1, 0.96])!)
                ctx.fillPath()
            } else {
                let c = input.palette.heatComponents(for: intensity)
                ctx.saveGState()
                ctx.addPath(kp)
                ctx.clip()
                let topC = CGColor(colorSpace: cs, components: [min(1, c.r * 1.15 + 0.06), min(1, c.g * 1.15 + 0.06), min(1, c.b * 1.15 + 0.06), 1])!
                let botC = CGColor(colorSpace: cs, components: [min(1, c.r * 0.82), min(1, c.g * 0.82), min(1, c.b * 0.82), 1])!
                if let g = CGGradient(colorsSpace: cs, colors: [topC, botC] as CFArray, locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: shifted.midX, y: shifted.minY), end: CGPoint(x: shifted.midX, y: shifted.maxY), options: [])
                }
                ctx.restoreGState()
            }

            ctx.addPath(kp)
            ctx.setStrokeColor(dark ? CGColor(colorSpace: cs, components: [1, 1, 1, intensity > 0 ? 0.35 : 0.12])! : CGColor(colorSpace: cs, components: [0, 0, 0, 0.09])!)
            ctx.setLineWidth(0.8)
            ctx.strokePath()

            let labelCol: CGColor
            if intensity <= 0.001 {
                labelCol = dark ? CGColor(colorSpace: cs, components: [0.85, 0.87, 0.90, 1])! : CGColor(colorSpace: cs, components: [0.20, 0.22, 0.26, 1])!
            } else {
                let c = input.palette.heatComponents(for: intensity)
                let lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
                labelCol = lum > 0.60 ? CGColor(colorSpace: cs, components: [0.08, 0.09, 0.11, 0.88])! : CGColor(colorSpace: cs, components: [1, 1, 1, 0.96])!
            }

            let fontSize: CGFloat = item.compact ? 9.5 : (item.glyph.count > 2 ? 10 : 12.5)
            let centerY = (count > 0 && !item.compact) ? shifted.midY - 5 : shifted.midY
            if !item.glyph.isEmpty {
                drawText(item.glyph, in: ctx, at: CGPoint(x: shifted.midX, y: centerY), fontSize: fontSize, weight: .semibold, color: labelCol, align: .center)
            }
            if count > 0 && !item.compact {
                drawText(shortCount(count), in: ctx, at: CGPoint(x: shifted.midX, y: shifted.maxY - 9), fontSize: 8.5, weight: .medium, color: labelCol, align: .center)
            }
        }

        // 6. 底部 Top 5 热门键胶囊 + 隐私水印
        let top5 = input.summary.topKeys(limit: 5)
        drawText("Top 5 常用键：", in: ctx, at: CGPoint(x: 68, y: 652), fontSize: 12.5, weight: .semibold, color: textSecondary, align: .left)
        var chipX: CGFloat = 166
        for (idx, item) in top5.enumerated() {
            let label = "#\(idx + 1) \(item.displayName) · \(item.count.formatted())"
            let chipW = max(112, CGFloat(label.count) * 8.2 + 24)
            if chipX + chipW > logicalW - 68 { break }
            let cr = CGRect(x: chipX, y: 638, width: chipW, height: 28)
            ctx.addPath(CGPath(roundedRect: cr, cornerWidth: 14, cornerHeight: 14, transform: nil))
            ctx.setFillColor(dark ? CGColor(colorSpace: cs, components: [1, 1, 1, 0.08])! : CGColor(colorSpace: cs, components: [0, 0, 0, 0.05])!)
            ctx.fillPath()
            drawText(label, in: ctx, at: CGPoint(x: cr.midX, y: cr.midY), fontSize: 11.5, weight: .medium, color: textPrimary, align: .center)
            chipX += chipW + 10
        }

        // 页脚隐私与开源声明
        drawText("Clikey · 100% 本地统计 · 零明文记录 · 零后台联网", in: ctx, at: CGPoint(x: 68, y: 696), fontSize: 11.5, weight: .medium, color: textSecondary, align: .left)
        drawText("github.com/jevangao/Clikey", in: ctx, at: CGPoint(x: logicalW - 68, y: 696), fontSize: 11.5, weight: .semibold, color: textSecondary, align: .right)

        return ctx.makeImage()
    }

    private enum TextAlign { case left, center, right }

    private static func drawText(
        _ string: String,
        in ctx: CGContext,
        at point: CGPoint,
        fontSize: CGFloat,
        weight: NSFont.Weight,
        color: CGColor,
        align: TextAlign
    ) {
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: color) ?? .labelColor
        ]
        let attrStr = NSAttributedString(string: string, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let drawX: CGFloat
        switch align {
        case .left:   drawX = point.x
        case .center: drawX = point.x - width * 0.5
        case .right:  drawX = point.x - width
        }

        ctx.saveGState()
        // 文本绘制局部恢复标准向上坐标轴，避免文字倒置
        ctx.translateBy(x: drawX, y: point.y + (ascent - descent) * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func cgColor(_ c: (r: Double, g: Double, b: Double), alpha: Double, cs: CGColorSpace) -> CGColor {
        CGColor(colorSpace: cs, components: [c.r, c.g, c.b, alpha])!
    }

    private static func computeEffectiveMax(summary: UsageSummary, layout: KeyboardLayoutDefinition) -> Int {
        var m = summary.maxKeyCount
        for k in layout.keys {
            let c = summary.effectiveKeyCount(for: k.keyCode)
            if c > m { m = c }
        }
        return m
    }

    private static func normalizedIntensity(count: Int, maxCount: Int, mode: HeatmapScaleMode) -> Double {
        guard count > 0, maxCount > 0 else { return 0 }
        switch mode {
        case .logarithmic:
            let num = log1p(Double(count))
            let den = log1p(Double(maxCount))
            return den > 0 ? min(1.0, max(0.08, num / den)) : 0
        case .linear:
            return min(1.0, max(0.08, Double(count) / Double(maxCount)))
        }
    }

    private static func shortCount(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 10_000 { return String(format: "%.0fk", Double(count) / 1_000) }
        if count >= 1_000 { return String(format: "%.1fk", Double(count) / 1_000) }
        return "\(count)"
    }
}
