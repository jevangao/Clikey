import SwiftUI

/// MacBook 78 键 ANSI 物理背光液态玻璃热力图
struct KeyboardHeatmapView: View {
    let summary: UsageSummary
    @Binding var scaleMode: HeatmapScaleMode
    @Binding var palette: HeatmapPalette
    @Binding var selectedKeyCode: String?

    @State private var hoveredKeyCode: String? = nil
    @Namespace private var scaleNamespace
    @Environment(\.colorScheme) private var colorScheme

    private let keySpacing: CGFloat = 6
    private let rowSpacing: CGFloat = 6

    private var activeInspectKey: String? {
        hoveredKeyCode ?? selectedKeyCode
    }

    private var triggeredKeyCount: Int {
        summary.triggeredKeyCount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar

            // 实体金属凹槽键盘托盘（与外层 22pt 卡片同心，采用 16pt 圆角）
            GeometryReader { geo in
                let deckPadding: CGFloat = 14
                let innerWidth = max(geo.size.width - deckPadding * 2, 320)
                let unitSize = computeUnitSize(availableWidth: innerWidth)

                VStack(spacing: rowSpacing) {
                    ForEach(MacBookKeyboardLayout.rows) { row in
                        let rowHeight = unitSize * row.heightScale
                        HStack(spacing: keySpacing) {
                            ForEach(row.items) { item in
                                switch item {
                                case .single(let spec):
                                    let width = keyWidth(units: spec.widthUnits, unitSize: unitSize, row: row)
                                    keyCapButton(spec: spec, width: width, height: rowHeight, compact: row.heightScale < 0.8)

                                case .stackedArrows(let top, let bottom):
                                    let width = keyWidth(units: top.widthUnits, unitSize: unitSize, row: row)
                                    let halfHeight = max((rowHeight - 4) / 2, 13)
                                    VStack(spacing: 4) {
                                        keyCapButton(spec: top, width: width, height: halfHeight, compact: true)
                                        keyCapButton(spec: bottom, width: width, height: halfHeight, compact: true)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(deckPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .background {
                    keyboardDeckBackground
                }
            }
            .aspectRatio(2.62, contentMode: .fit)
            .frame(minHeight: 256, maxHeight: 350)

            footerLegend
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }

    // MARK: - 顶部控制与实时详情浮岛

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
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
                    Text("悬停查看详情 · 点击键帽可筛选其 24 小时节奏")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            // 悬停/选中键帽的液态玻璃浮岛
            if let keyCode = activeInspectKey {
                inspectKeyPill(keyCode: keyCode)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            // 配色主题 + 色阶切换（原生液态玻璃容器分组）
            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    paletteSwitcher
                    scaleModeSwitcher
                }
            }
        }
    }

    private func inspectKeyPill(keyCode: String) -> some View {
        let count = summary.keyCounts[keyCode] ?? 0
        let total = max(summary.totalKeystrokes, 1)
        let percent = Double(count) / Double(total) * 100.0
        let intensity = normalizedIntensity(for: count)
        let dotColor = intensity > 0 ? palette.heatColor(for: intensity) : Color.secondary.opacity(0.5)

        return HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .shadow(color: dotColor.opacity(0.65), radius: 3)

            Text(EventKey.displayName(for: keyCode))
                .font(.subheadline.weight(.semibold))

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
        .padding(.vertical, 6)
        .liquidGlassCapsule(tint: intensity > 0 ? palette.accentColor.opacity(0.25) : nil)
    }

    private var paletteSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(HeatmapPalette.allCases) { item in
                let isCurrent = palette == item
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        palette = item
                    }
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
                        .scaleEffect(isCurrent ? 1.15 : 0.95)
                        .shadow(color: isCurrent ? item.accentColor.opacity(0.6) : .clear, radius: 4)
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
            withAnimation(.snappy(duration: 0.2)) {
                scaleMode = mode
            }
        } label: {
            Text(title)
                .font(.caption.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? .primary : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background {
                    if active {
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.88))
                            .matchedGeometryEffect(id: "scalePill", in: scaleNamespace)
                    }
                }
        }
        .buttonStyle(.plain)
        .help(mode.rawValue)
    }

    // MARK: - 键盘凹槽底座（金属质感内嵌托盘）

    private var keyboardDeckBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack {
            // 金属凹槽底色
            shape.fill(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(white: 0.06, opacity: 0.72), Color(white: 0.11, opacity: 0.62)]
                        : [Color.black.opacity(0.065), Color.black.opacity(0.035)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            // 模拟金属凹槽的内阴影（上深下亮）
            shape.strokeBorder(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.black.opacity(0.65), Color.white.opacity(0.14)]
                        : [Color.black.opacity(0.14), Color.white.opacity(0.85)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1.2
            )
        }
    }

    // MARK: - 立体玻璃背光键帽

    private func keyCapButton(spec: KeyCapSpec, width: CGFloat, height: CGFloat, compact: Bool) -> some View {
        let count = summary.keyCounts[spec.keyCode] ?? 0
        let intensity = normalizedIntensity(for: count)
        let isHovered = hoveredKeyCode == spec.keyCode
        let isSelected = selectedKeyCode == spec.keyCode
        let cornerRadius: CGFloat = compact ? 6 : 8.5
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let textColor = labelColor(intensity: intensity)

        return Button {
            selectedKeyCode = (selectedKeyCode == spec.keyCode) ? nil : spec.keyCode
        } label: {
            ZStack {
                // 单层高效渐变键帽（顶部亮面受光 + 底部物理厚度暗阶，零 78x 高斯阴影开销）
                shape
                    .fill(keyCapFillGradient(intensity: intensity, isHovered: isHovered))
                    .overlay {
                        shape.strokeBorder(
                            keyCapBorderStyle(intensity: intensity, isHovered: isHovered, isSelected: isSelected),
                            lineWidth: isSelected ? 2.0 : (isHovered ? 1.4 : 0.8)
                        )
                    }

                keyCapContent(spec: spec, count: count, compact: compact, textColor: textColor, width: width)
            }
            .frame(width: width, height: height)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredKeyCode = spec.keyCode
            } else if hoveredKeyCode == spec.keyCode {
                hoveredKeyCode = nil
            }
        }
        .help("\(EventKey.displayName(for: spec.keyCode))：\(count.formatted()) 次")
    }

    private func keyCapFillGradient(intensity: Double, isHovered: Bool) -> LinearGradient {
        let hoverBoost: Double = isHovered ? 0.08 : 0.0
        if intensity <= 0.001 {
            if colorScheme == .dark {
                return LinearGradient(
                    colors: [
                        Color(white: 0.27 + hoverBoost, opacity: 0.84),
                        Color(white: 0.16 + hoverBoost * 0.6, opacity: 0.88)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                return LinearGradient(
                    colors: [
                        Color.white.opacity(isHovered ? 1.0 : 0.96),
                        Color(white: isHovered ? 0.95 : 0.90, opacity: 0.92)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }

        let c = palette.heatComponents(for: intensity)
        let top = Color(
            red: min(1.0, c.r * 1.18 + 0.08 + hoverBoost),
            green: min(1.0, c.g * 1.18 + 0.08 + hoverBoost),
            blue: min(1.0, c.b * 1.18 + 0.08 + hoverBoost),
            opacity: colorScheme == .dark ? 0.94 : 0.90
        )
        let bottom = Color(
            red: min(1.0, c.r * 0.82 + hoverBoost * 0.5),
            green: min(1.0, c.g * 0.82 + hoverBoost * 0.5),
            blue: min(1.0, c.b * 0.82 + hoverBoost * 0.5),
            opacity: colorScheme == .dark ? 0.98 : 0.94
        )
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    private func keyCapBorderStyle(intensity: Double, isHovered: Bool, isSelected: Bool) -> LinearGradient {
        if isSelected {
            return LinearGradient(
                colors: [Color.white, palette.accentColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if isHovered {
            return LinearGradient(
                colors: [Color.white.opacity(0.95), Color.white.opacity(0.45)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        if intensity > 0.001 {
            return LinearGradient(
                colors: [Color.white.opacity(0.55), Color.white.opacity(0.12)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.22), Color.white.opacity(0.04)]
                : [Color.white.opacity(0.92), Color.black.opacity(0.10)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func displayGlyph(for spec: KeyCapSpec) -> String {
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

    @ViewBuilder
    private func keyCapContent(
        spec: KeyCapSpec,
        count: Int,
        compact: Bool,
        textColor: Color,
        width: CGFloat
    ) -> some View {
        let glyph = displayGlyph(for: spec)

        if compact {
            HStack(spacing: 3) {
                Text(glyph)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                if count > 0 && width >= 46 {
                    Text(shortCount(count))
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(textColor.opacity(0.84))
                }
            }
            .padding(.horizontal, 4)
        } else {
            ZStack {
                switch spec.alignment {
                case .center:
                    VStack(spacing: 1) {
                        if let sub = spec.subLabel {
                            Text(sub)
                                .font(.system(size: 8.5, weight: .regular))
                                .foregroundStyle(textColor.opacity(0.62))
                        }
                        if !glyph.isEmpty {
                            Text(glyph)
                                .font(.system(size: glyph.count > 2 ? 10.5 : 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(textColor)
                                .lineLimit(1)
                        }
                    }
                    .offset(y: count > 0 ? -4 : 0)

                case .bottomLeading:
                    VStack {
                        Spacer(minLength: 0)
                        HStack {
                            Text(glyph)
                                .font(.system(size: glyph.count == 1 ? 13 : 10, weight: .medium, design: .rounded))
                                .foregroundStyle(textColor)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)

                case .bottomTrailing:
                    VStack {
                        Spacer(minLength: 0)
                        HStack {
                            Spacer(minLength: 0)
                            Text(glyph)
                                .font(.system(size: glyph.count == 1 ? 13 : 10, weight: .medium, design: .rounded))
                                .foregroundStyle(textColor)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                }

                // 精致等宽次数角标
                if count > 0 {
                    VStack {
                        if spec.alignment == .center {
                            Spacer(minLength: 0)
                            Text(shortCount(count))
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(textColor.opacity(0.86))
                                .padding(.bottom, 3.5)
                        } else {
                            HStack {
                                if spec.alignment == .bottomLeading {
                                    Spacer(minLength: 0)
                                }
                                Text(shortCount(count))
                                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(textColor.opacity(0.86))
                                if spec.alignment == .bottomTrailing {
                                    Spacer(minLength: 0)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.top, 4.5)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 底部丝滑连续渐变图例

    private var footerLegend: some View {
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

            Text(summary.maxKeyCount > 0 ? "\(summary.maxKeyCount.formatted()) 次" : "峰值")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption2)
                    .foregroundStyle(palette.accentColor)
                Text("已点亮 \(triggeredKeyCount) / 78 键")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(palette.rawValue)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - 几何与色阶计算

    private func computeUnitSize(availableWidth: CGFloat) -> CGFloat {
        let maxGaps = CGFloat(13) * keySpacing
        return max(20, (availableWidth - maxGaps) / CGFloat(MacBookKeyboardLayout.totalWidthUnits))
    }

    private func keyWidth(units: Double, unitSize: CGFloat, row: KeyboardRow) -> CGFloat {
        let referenceItems = 14
        let extraGapPool = CGFloat(referenceItems - row.items.count) * keySpacing
        let extraPerUnit = extraGapPool / CGFloat(MacBookKeyboardLayout.totalWidthUnits)
        return CGFloat(units) * (unitSize + extraPerUnit)
    }

    private func normalizedIntensity(for count: Int) -> Double {
        guard count > 0, summary.maxKeyCount > 0 else { return 0 }
        switch scaleMode {
        case .logarithmic:
            let num = log1p(Double(count))
            let den = log1p(Double(summary.maxKeyCount))
            return den > 0 ? min(1.0, max(0.08, num / den)) : 0
        case .linear:
            return min(1.0, max(0.08, Double(count) / Double(summary.maxKeyCount)))
        }
    }

    private func labelColor(intensity: Double) -> Color {
        if intensity <= 0.001 {
            return colorScheme == .dark ? Color.white.opacity(0.84) : Color.black.opacity(0.78)
        }
        // 根据热力底色感知亮度（ITU-R BT.709）自动选择高对比度文字颜色
        let c = palette.heatComponents(for: intensity)
        let luminance = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        return luminance > 0.60 ? Color.black.opacity(0.84) : Color.white.opacity(0.96)
    }

    private func shortCount(_ count: Int) -> String {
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
