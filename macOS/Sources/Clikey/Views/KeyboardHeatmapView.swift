import SwiftUI

/// 预计算的单个键帽几何与显示元数据
struct KeyCapLayoutRect: Sendable {
    let spec: KeyCapSpec
    let rect: CGRect
    let compact: Bool
    let cornerRadius: CGFloat
    let glyph: String
}

/// 多配列键盘热力图纯坐标布局计算（支持 65% / 75% / 80% / 98% / 100% / MacBook 78 键）
enum KeyboardHeatmapLayoutEngine {
    static let keyGapRatio: CGFloat = 0.095
    static let deckPadding: CGFloat = 14

    /// 兼容旧调用（默认使用 MacBook 78 键布局）
    static func computeKeyRects(in size: CGSize) -> [KeyCapLayoutRect] {
        computeKeyRects(for: KeyboardLayoutCatalog.macBook78, in: size)
    }

    static func computeKeyRects(for layout: KeyboardLayoutDefinition, in size: CGSize) -> [KeyCapLayoutRect] {
        let innerWidth = max(size.width - deckPadding * 2, 260)
        let innerHeight = max(size.height - deckPadding * 2, 140)

        let unitByW = innerWidth / CGFloat(layout.totalWidthUnits)
        let unitByH = innerHeight / CGFloat(layout.totalHeightUnits)
        let unit = max(14, min(unitByW, unitByH))

        let totalW = CGFloat(layout.totalWidthUnits) * unit
        let totalH = CGFloat(layout.totalHeightUnits) * unit
        let originX = max(deckPadding, (size.width - totalW) * 0.5)
        let originY = max(deckPadding, (size.height - totalH) * 0.5)
        let gap = max(2.2, min(5.5, unit * keyGapRatio))

        var result: [KeyCapLayoutRect] = []
        result.reserveCapacity(layout.keys.count)

        for spec in layout.keys {
            let rawX = originX + CGFloat(spec.x) * unit
            let rawY = originY + CGFloat(spec.y) * unit
            let rawW = CGFloat(spec.widthUnits) * unit
            let rawH = CGFloat(spec.heightUnits) * unit
            let rect = CGRect(
                x: rawX + gap * 0.5,
                y: rawY + gap * 0.5,
                width: max(8, rawW - gap),
                height: max(8, rawH - gap)
            )
            let compact = spec.isCompact || spec.heightUnits < 0.78
            let radius: CGFloat = compact ? max(4, min(6, unit * 0.12)) : max(5, min(8.5, unit * 0.16))
            result.append(KeyCapLayoutRect(
                spec: spec,
                rect: rect,
                compact: compact,
                cornerRadius: radius,
                glyph: displayGlyph(for: spec)
            ))
        }

        return result
    }

    static func displayGlyph(for spec: KeyCapSpec) -> String {
        switch spec.keyCode {
        case "Backspace":     return "⌫"
        case "Enter":         return "↩"
        case "Tab":           return "⇥"
        case "CapsLock":      return "⇪"
        case "ShiftLeft":     return "⇧"
        case "ShiftRight":    return "⇧"
        case "ForwardDelete": return "⌦"
        default:              return spec.label
        }
    }
}

/// 跨平台多配列实体键盘热力图（双层硬件加速 Canvas，悬停零重绘底层键帽）
struct KeyboardHeatmapView: View {
    let summary: UsageSummary
    let layout: KeyboardLayoutDefinition
    @Binding var selectedLayoutId: KeyboardLayoutId
    @Binding var scaleMode: HeatmapScaleMode
    @Binding var palette: HeatmapPalette
    @Binding var selectedKeyCode: String?

    @State private var hoveredKeyCode: String? = nil
    @Environment(\.colorScheme) private var colorScheme

    private var activeInspectKey: String? {
        hoveredKeyCode ?? selectedKeyCode
    }

    private var effectiveMaxKeyCount: Int {
        var m = summary.maxKeyCount
        for spec in layout.keys {
            let c = summary.effectiveKeyCount(for: spec.keyCode)
            if c > m { m = c }
        }
        return m
    }

    private var litCountInCurrentLayout: Int {
        layout.keys.reduce(0) { partial, spec in
            partial + (summary.effectiveKeyCount(for: spec.keyCode) > 0 ? 1 : 0)
        }
    }

    var body: some View {
        let maxEffective = effectiveMaxKeyCount

        VStack(alignment: .leading, spacing: 14) {
            headerBar(maxEffective: maxEffective)

            GeometryReader { geo in
                let keyRects = KeyboardHeatmapLayoutEngine.computeKeyRects(for: layout, in: geo.size)

                ZStack {
                    KeyboardHeatmapCanvas(
                        layout: layout,
                        keyCounts: summary.keyCounts,
                        maxKeyCount: maxEffective,
                        scaleMode: scaleMode,
                        palette: palette,
                        selectedKeyCode: selectedKeyCode,
                        colorScheme: colorScheme
                    )
                    .equatable()

                    if let hoveredKeyCode {
                        KeyboardHoverCanvas(
                            layout: layout,
                            hoveredKeyCode: hoveredKeyCode,
                            colorScheme: colorScheme
                        )
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let hit = keyRects.first(where: { $0.rect.contains(location) })?.spec.keyCode
                        if hoveredKeyCode != hit {
                            hoveredKeyCode = hit
                        }
                    case .ended:
                        if hoveredKeyCode != nil {
                            hoveredKeyCode = nil
                        }
                    }
                }
                .onTapGesture { location in
                    guard let hit = keyRects.first(where: { $0.rect.contains(location) })?.spec.keyCode else { return }
                    selectedKeyCode = (selectedKeyCode == hit) ? nil : hit
                }
            }
            .aspectRatio(max(2.35, min(3.7, layout.aspectRatio)), contentMode: .fit)
            .frame(minHeight: 248, maxHeight: 350)

            footerLegend(maxEffective: maxEffective)
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }

    // MARK: - 顶部控制与固定占位详情胶囊（悬停进出零布局抖动）

    private func headerBar(maxEffective: Int) -> some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [palette.accentColor.opacity(0.24), palette.secondaryColor.opacity(0.14)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 34, height: 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(palette.accentColor.opacity(0.32), lineWidth: 0.8)
                        )
                    Image(systemName: "keyboard.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("键盘热力图")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text("悬停查看详情 · 点击键帽筛选 24 小时节奏")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            inspectKeyPillSlot(maxEffective: maxEffective)
                .frame(height: 30)

            HStack(spacing: 8) {
                layoutSwitcher
                paletteSwitcher
                scaleModeSwitcher
            }
        }
    }

    private var layoutSwitcher: some View {
        Menu {
            ForEach(KeyboardLayoutCatalog.all) { item in
                Button {
                    selectedLayoutId = item.id
                } label: {
                    if item.id == selectedLayoutId {
                        Label("\(item.name)（\(item.keyCount)键）", systemImage: "checkmark")
                    } else {
                        Text("\(item.name)（\(item.keyCount)键）")
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "keyboard")
                    .font(.caption2)
                Text(layout.shortName)
                    .font(.caption.weight(.medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .liquidGlassCapsule(interactive: true)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("切换物理键盘配列（兼容外接 65%/75%/87/98/104 键盘）")
    }

    @ViewBuilder
    private func inspectKeyPillSlot(maxEffective: Int) -> some View {
        if let keyCode = activeInspectKey {
            let count = summary.effectiveKeyCount(for: keyCode)
            let total = max(summary.totalKeystrokes, 1)
            let percent = Double(count) / Double(total) * 100.0
            let intensity = HeatmapIntensityHelper.normalizedIntensity(
                for: count,
                maxKeyCount: maxEffective,
                scaleMode: scaleMode
            )
            let dotColor = intensity > 0 ? palette.heatColor(for: intensity) : Color.secondary.opacity(0.5)

            HStack(spacing: 8) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)

                Text(EventKey.displayName(for: keyCode))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text("\(count.formatted()) 次")
                    .font(.subheadline.monospacedDigit().weight(.bold))
                    .foregroundStyle(intensity > 0 ? palette.accentColor : .secondary)

                Text(String(format: "%.1f%%", percent))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                if selectedKeyCode == keyCode {
                    Button {
                        selectedKeyCode = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("取消选中该键")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .liquidGlassCapsule(tint: intensity > 0 ? palette.accentColor.opacity(0.25) : nil)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "hand.point.up.left")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text("悬停键帽查看统计")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.04))
            )
        }
    }

    private var paletteSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(HeatmapPalette.allCases) { item in
                let isCurrent = palette == item
                Button {
                    palette = item
                } label: {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: item.previewColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(isCurrent ? 0.95 : 0.25), lineWidth: isCurrent ? 2 : 0.8)
                        )
                        .scaleEffect(isCurrent ? 1.12 : 0.95)
                }
                .buttonStyle(.plain)
                .help("切换配色：\(item.rawValue)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlassCapsule(interactive: true)
    }

    private var scaleModeSwitcher: some View {
        HStack(spacing: 2) {
            scaleModeChip(mode: .logarithmic, title: "均衡")
            scaleModeChip(mode: .linear, title: "线性")
        }
        .padding(3)
        .liquidGlassCapsule(interactive: true)
    }

    private func scaleModeChip(mode: HeatmapScaleMode, title: String) -> some View {
        let active = scaleMode == mode
        return Button {
            scaleMode = mode
        } label: {
            Text(title)
                .font(.caption.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? .primary : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background {
                    if active {
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.92))
                    }
                }
        }
        .buttonStyle(.plain)
        .help(mode.rawValue)
    }

    // MARK: - 底部连续渐变图例

    private func footerLegend(maxEffective: Int) -> some View {
        HStack(spacing: 10) {
            Text("热度阶梯")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("0")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            Capsule()
                .fill(
                    LinearGradient(
                        colors: [
                            colorScheme == .dark ? Color(white: 0.24) : Color(white: 0.90),
                            palette.heatColor(for: 0.08),
                            palette.heatColor(for: 0.38),
                            palette.heatColor(for: 0.70),
                            palette.heatColor(for: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 148, height: 8)
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.65), lineWidth: 0.6)
                )

            Text(maxEffective > 0 ? "\(maxEffective.formatted()) 次" : "峰值")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption2)
                    .foregroundStyle(palette.accentColor)
                Text("已点亮 \(litCountInCurrentLayout) / \(layout.keyCount) 键")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(layout.name)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - 底层全量静态绘制层（隔离 hoveredKeyCode，悬停移动时不触发任何重绘）

private struct KeyboardHeatmapCanvas: View, Equatable {
    let layout: KeyboardLayoutDefinition
    let keyCounts: [String: Int]
    let maxKeyCount: Int
    let scaleMode: HeatmapScaleMode
    let palette: HeatmapPalette
    let selectedKeyCode: String?
    let colorScheme: ColorScheme

    nonisolated static func == (lhs: KeyboardHeatmapCanvas, rhs: KeyboardHeatmapCanvas) -> Bool {
        lhs.layout.id == rhs.layout.id &&
        lhs.keyCounts == rhs.keyCounts &&
        lhs.maxKeyCount == rhs.maxKeyCount &&
        lhs.scaleMode == rhs.scaleMode &&
        lhs.palette == rhs.palette &&
        lhs.selectedKeyCode == rhs.selectedKeyCode &&
        lhs.colorScheme == rhs.colorScheme
    }

    var body: some View {
        Canvas { context, size in
            drawDeck(context: &context, size: size)

            let keyRects = KeyboardHeatmapLayoutEngine.computeKeyRects(for: layout, in: size)
            for item in keyRects {
                drawKeyCap(item, context: &context)
            }
        }
    }

    private func drawDeck(context: inout GraphicsContext, size: CGSize) {
        let deckRect = CGRect(origin: .zero, size: size)
        let deckPath = Path(roundedRect: deckRect, cornerRadius: 16, style: .continuous)

        let bgGradient = Gradient(colors: colorScheme == .dark
            ? [Color(white: 0.07), Color(white: 0.11)]
            : [Color.black.opacity(0.065), Color.black.opacity(0.035)]
        )
        context.fill(
            deckPath,
            with: .linearGradient(
                bgGradient,
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )

        let strokeGradient = Gradient(colors: colorScheme == .dark
            ? [Color.black.opacity(0.65), Color.white.opacity(0.14)]
            : [Color.black.opacity(0.14), Color.white.opacity(0.85)]
        )
        context.stroke(
            Path(roundedRect: deckRect.insetBy(dx: 0.6, dy: 0.6), cornerRadius: 15.4, style: .continuous),
            with: .linearGradient(
                strokeGradient,
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            ),
            lineWidth: 1.2
        )
    }

    private func drawKeyCap(_ item: KeyCapLayoutRect, context: inout GraphicsContext) {
        let count = EventKey.effectiveCount(in: keyCounts, for: item.spec.keyCode)
        let intensity = HeatmapIntensityHelper.normalizedIntensity(
            for: count,
            maxKeyCount: maxKeyCount,
            scaleMode: scaleMode
        )
        let isSelected = selectedKeyCode == item.spec.keyCode
            || (selectedKeyCode != nil && EventKey.crossPlatformAlias(for: item.spec.keyCode) == selectedKeyCode)
        let rect = item.rect
        let path = Path(roundedRect: rect, cornerRadius: item.cornerRadius, style: .continuous)

        let fillGradient = keyCapFillGradient(intensity: intensity)
        context.fill(
            path,
            with: .linearGradient(
                fillGradient,
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            )
        )

        let strokeWidth: CGFloat = isSelected ? 2.0 : 0.8
        let strokeRect = rect.insetBy(dx: strokeWidth * 0.5, dy: strokeWidth * 0.5)
        let strokePath = Path(
            roundedRect: strokeRect,
            cornerRadius: max(1, item.cornerRadius - strokeWidth * 0.5),
            style: .continuous
        )
        let borderColors = keyCapBorderColors(intensity: intensity, isSelected: isSelected)
        context.stroke(
            strokePath,
            with: .linearGradient(
                Gradient(colors: borderColors),
                startPoint: CGPoint(x: rect.minX, y: rect.minY),
                endPoint: CGPoint(x: isSelected ? rect.maxX : rect.minX, y: rect.maxY)
            ),
            lineWidth: strokeWidth
        )

        let textColor = labelColor(intensity: intensity)
        drawKeyCapLabels(item, count: count, textColor: textColor, context: &context)
    }

    private func drawKeyCapLabels(
        _ item: KeyCapLayoutRect,
        count: Int,
        textColor: Color,
        context: inout GraphicsContext
    ) {
        let rect = item.rect
        let glyph = item.glyph
        let smallKey = rect.width < 34 || rect.height < 30

        if item.compact || smallKey {
            let mainFontSize: CGFloat = glyph.count > 3 ? 7.8 : (rect.width < 32 ? 8.5 : 9.5)
            let mainText = Text(glyph)
                .font(.system(size: mainFontSize, weight: .medium, design: .rounded))
                .foregroundColor(textColor)
            let resolvedMain = context.resolve(mainText)

            if count > 0 && rect.height >= 26 {
                context.draw(resolvedMain, at: CGPoint(x: rect.midX, y: rect.midY - 4.5), anchor: .center)
                let countResolved = context.resolve(
                    Text(HeatmapIntensityHelper.shortCount(count))
                        .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(textColor.opacity(0.84))
                )
                context.draw(countResolved, at: CGPoint(x: rect.midX, y: rect.maxY - 2.5), anchor: .bottom)
            } else if count > 0 && rect.width >= 44 {
                let mainSize = resolvedMain.measure(in: rect.size)
                let countResolved = context.resolve(
                    Text(HeatmapIntensityHelper.shortCount(count))
                        .font(.system(size: 7.8, weight: .semibold, design: .monospaced))
                        .foregroundColor(textColor.opacity(0.84))
                )
                let countSize = countResolved.measure(in: rect.size)
                let totalW = mainSize.width + 3 + countSize.width
                let startX = rect.midX - totalW * 0.5
                context.draw(resolvedMain, at: CGPoint(x: startX + mainSize.width * 0.5, y: rect.midY), anchor: .center)
                context.draw(countResolved, at: CGPoint(x: startX + mainSize.width + 3 + countSize.width * 0.5, y: rect.midY), anchor: .center)
            } else {
                context.draw(resolvedMain, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            }
            return
        }

        switch item.spec.alignment {
        case .center:
            let yOffset: CGFloat = count > 0 ? -4.5 : 0
            if let sub = item.spec.subLabel, !glyph.isEmpty, rect.height >= 36 {
                let subResolved = context.resolve(
                    Text(sub)
                        .font(.system(size: 8.0, weight: .regular))
                        .foregroundColor(textColor.opacity(0.62))
                )
                let mainResolved = context.resolve(
                    Text(glyph)
                        .font(.system(size: glyph.count > 2 ? 10 : 12.5, weight: .semibold, design: .rounded))
                        .foregroundColor(textColor)
                )
                let subSize = subResolved.measure(in: rect.size)
                let mainSize = mainResolved.measure(in: rect.size)
                let totalH = subSize.height + 1 + mainSize.height
                let topY = rect.midY + yOffset - totalH * 0.5
                context.draw(subResolved, at: CGPoint(x: rect.midX, y: topY + subSize.height * 0.5), anchor: .center)
                context.draw(mainResolved, at: CGPoint(x: rect.midX, y: topY + subSize.height + 1 + mainSize.height * 0.5), anchor: .center)
            } else if !glyph.isEmpty {
                let mainResolved = context.resolve(
                    Text(glyph)
                        .font(.system(size: glyph.count > 2 ? 10 : 12.5, weight: .semibold, design: .rounded))
                        .foregroundColor(textColor)
                )
                context.draw(mainResolved, at: CGPoint(x: rect.midX, y: rect.midY + yOffset), anchor: .center)
            }

            if count > 0 {
                let countResolved = context.resolve(
                    Text(HeatmapIntensityHelper.shortCount(count))
                        .font(.system(size: 8.2, weight: .semibold, design: .monospaced))
                        .foregroundColor(textColor.opacity(0.86))
                )
                context.draw(countResolved, at: CGPoint(x: rect.midX, y: rect.maxY - 3.0), anchor: .bottom)
            }

        case .bottomLeading:
            let mainResolved = context.resolve(
                Text(glyph)
                    .font(.system(size: glyph.count == 1 ? 12.5 : 9.8, weight: .medium, design: .rounded))
                    .foregroundColor(textColor)
            )
            context.draw(mainResolved, at: CGPoint(x: rect.minX + 6, y: rect.maxY - 4.5), anchor: .bottomLeading)

            if count > 0 {
                let countResolved = context.resolve(
                    Text(HeatmapIntensityHelper.shortCount(count))
                        .font(.system(size: 8.2, weight: .semibold, design: .monospaced))
                        .foregroundColor(textColor.opacity(0.86))
                )
                context.draw(countResolved, at: CGPoint(x: rect.maxX - 5.5, y: rect.minY + 4), anchor: .topTrailing)
            }

        case .bottomTrailing:
            let mainResolved = context.resolve(
                Text(glyph)
                    .font(.system(size: glyph.count == 1 ? 12.5 : 9.8, weight: .medium, design: .rounded))
                    .foregroundColor(textColor)
            )
            context.draw(mainResolved, at: CGPoint(x: rect.maxX - 6, y: rect.maxY - 4.5), anchor: .bottomTrailing)

            if count > 0 {
                let countResolved = context.resolve(
                    Text(HeatmapIntensityHelper.shortCount(count))
                        .font(.system(size: 8.2, weight: .semibold, design: .monospaced))
                        .foregroundColor(textColor.opacity(0.86))
                )
                context.draw(countResolved, at: CGPoint(x: rect.minX + 5.5, y: rect.minY + 4), anchor: .topLeading)
            }
        }
    }

    private func keyCapFillGradient(intensity: Double) -> Gradient {
        if intensity <= 0.001 {
            if colorScheme == .dark {
                return Gradient(colors: [
                    Color(white: 0.27, opacity: 0.90),
                    Color(white: 0.17, opacity: 0.94)
                ])
            } else {
                return Gradient(colors: [
                    Color.white.opacity(0.98),
                    Color(white: 0.91, opacity: 0.95)
                ])
            }
        }

        let c = palette.heatComponents(for: intensity)
        let top = Color(
            red: min(1.0, c.r * 1.18 + 0.08),
            green: min(1.0, c.g * 1.18 + 0.08),
            blue: min(1.0, c.b * 1.18 + 0.08),
            opacity: colorScheme == .dark ? 0.95 : 0.92
        )
        let bottom = Color(
            red: min(1.0, c.r * 0.82),
            green: min(1.0, c.g * 0.82),
            blue: min(1.0, c.b * 0.82),
            opacity: colorScheme == .dark ? 0.98 : 0.95
        )
        return Gradient(colors: [top, bottom])
    }

    private func keyCapBorderColors(intensity: Double, isSelected: Bool) -> [Color] {
        if isSelected {
            return [Color.white, palette.accentColor]
        }
        if intensity > 0.001 {
            return [Color.white.opacity(0.55), Color.white.opacity(0.12)]
        }
        return colorScheme == .dark
            ? [Color.white.opacity(0.22), Color.white.opacity(0.04)]
            : [Color.white.opacity(0.92), Color.black.opacity(0.10)]
    }

    private func labelColor(intensity: Double) -> Color {
        if intensity <= 0.001 {
            return colorScheme == .dark ? Color.white.opacity(0.84) : Color.black.opacity(0.78)
        }
        let c = palette.heatComponents(for: intensity)
        let luminance = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        return luminance > 0.60 ? Color.black.opacity(0.84) : Color.white.opacity(0.96)
    }
}

// MARK: - 独立轻量悬停高亮覆盖层（仅重绘单个悬停键帽）

private struct KeyboardHoverCanvas: View {
    let layout: KeyboardLayoutDefinition
    let hoveredKeyCode: String
    let colorScheme: ColorScheme

    var body: some View {
        Canvas { context, size in
            let rects = KeyboardHeatmapLayoutEngine.computeKeyRects(for: layout, in: size)
            guard let target = rects.first(where: { $0.spec.keyCode == hoveredKeyCode }) else { return }

            let path = Path(roundedRect: target.rect, cornerRadius: target.cornerRadius, style: .continuous)
            context.fill(path, with: .color(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.22)))

            let strokeRect = target.rect.insetBy(dx: 0.75, dy: 0.75)
            let strokePath = Path(
                roundedRect: strokeRect,
                cornerRadius: max(1, target.cornerRadius - 0.75),
                style: .continuous
            )
            context.stroke(
                strokePath,
                with: .color(Color.white.opacity(colorScheme == .dark ? 0.90 : 0.95)),
                lineWidth: 1.5
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 色阶计算与短数字格式共用工具

private enum HeatmapIntensityHelper {
    static func normalizedIntensity(for count: Int, maxKeyCount: Int, scaleMode: HeatmapScaleMode) -> Double {
        guard count > 0, maxKeyCount > 0 else { return 0 }
        switch scaleMode {
        case .logarithmic:
            let num = log1p(Double(count))
            let den = log1p(Double(maxKeyCount))
            return den > 0 ? min(1.0, max(0.08, num / den)) : 0
        case .linear:
            return min(1.0, max(0.08, Double(count) / Double(maxKeyCount)))
        }
    }

    static func shortCount(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000)
        } else if count >= 10_000 {
            return String(format: "%.0fk", Double(count) / 1_000)
        } else if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000)
        }
        return "\(count)"
    }
}
