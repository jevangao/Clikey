import SwiftUI

/// 24 小时 / 48 半小时活跃时段分布图（双层原生 Canvas，零 Swift Charts 重排开销）
struct HourlyChartView: View {
    let summary: UsageSummary
    @Binding var granularity: TimeGranularity
    let palette: HeatmapPalette
    @Binding var selectedKeyCode: String?

    @State private var hoveredBucketIndex: Int? = nil
    @Environment(\.colorScheme) private var colorScheme

    private var isHourlyMode: Bool {
        selectedKeyCode != nil || granularity == .hourly
    }

    private var activeBuckets: [TimeBucketStat] {
        if let keyCode = selectedKeyCode {
            return summary.hourlyDistribution(for: keyCode)
        }
        switch granularity {
        case .hourly:
            return summary.hourlyBuckets
        case .halfHourly:
            return summary.halfHourBuckets
        }
    }

    var body: some View {
        let buckets = activeBuckets
        let showMouse = (selectedKeyCode == nil)
        let isHourly = isHourlyMode

        VStack(alignment: .leading, spacing: 14) {
            headerBar(buckets: buckets)

            if buckets.allSatisfy({ $0.totalCount == 0 }) {
                emptyPlaceholder
            } else {
                chartBody(buckets: buckets, showMouse: showMouse, isHourly: isHourly)
            }
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }

    // MARK: - 顶栏与固定占位悬停详情气泡

    private func headerBar(buckets: [TimeBucketStat]) -> some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [palette.secondaryColor.opacity(0.24), palette.accentColor.opacity(0.14)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 34, height: 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(palette.secondaryColor.opacity(0.32), lineWidth: 0.8)
                        )
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.secondaryColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    if let keyCode = selectedKeyCode {
                        Text("「\(EventKey.displayName(for: keyCode))」24 小时敲击节奏")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    } else {
                        Text("活跃时段分布")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    }

                    if let peak = summary.peakHourBucket, selectedKeyCode == nil {
                        Text("峰值时段 \(peak.label) · 合计 \(peak.totalCount.formatted()) 次交互")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("移动鼠标至柱体上方可查看精确时段数据")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            hoverDetailSlot(buckets: buckets)
                .frame(height: 30)

            if selectedKeyCode != nil {
                Button {
                    selectedKeyCode = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.caption2.weight(.semibold))
                        Text("返回全部")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .liquidGlassCapsule(interactive: true)
            } else {
                granularitySwitcher
            }
        }
    }

    @ViewBuilder
    private func hoverDetailSlot(buckets: [TimeBucketStat]) -> some View {
        if let idx = hoveredBucketIndex, idx >= 0, idx < buckets.count {
            let bucket = buckets[idx]
            HStack(spacing: 10) {
                Text(bucket.label)
                    .font(.caption.monospacedDigit().weight(.semibold))
                HStack(spacing: 4) {
                    Circle().fill(palette.accentColor).frame(width: 6, height: 6)
                    Text("键盘 \(bucket.keyboardCount.formatted())")
                        .font(.caption.monospacedDigit().weight(.medium))
                }
                if selectedKeyCode == nil {
                    HStack(spacing: 4) {
                        Circle().fill(palette.secondaryColor).frame(width: 6, height: 6)
                        Text("鼠标 \(bucket.mouseCount.formatted())")
                            .font(.caption.monospacedDigit().weight(.medium))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .liquidGlassCapsule(tint: palette.secondaryColor.opacity(0.18))
        } else {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Circle().fill(palette.accentColor).frame(width: 6, height: 6)
                    Text("键盘")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if selectedKeyCode == nil {
                    HStack(spacing: 4) {
                        Circle().fill(palette.secondaryColor).frame(width: 6, height: 6)
                        Text("鼠标")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.04))
            )
        }
    }

    private var granularitySwitcher: some View {
        HStack(spacing: 2) {
            ForEach(TimeGranularity.allCases) { item in
                let active = granularity == item
                Button {
                    granularity = item
                } label: {
                    Text(item.rawValue)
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
            }
        }
        .padding(3)
        .liquidGlassCapsule(interactive: true)
    }

    // MARK: - 双层原生 Canvas 图表区

    private func chartBody(buckets: [TimeBucketStat], showMouse: Bool, isHourly: Bool) -> some View {
        let bucketCount = buckets.count
        return GeometryReader { geo in
            let plotRect = ChartLayoutHelper.plotRect(in: geo.size)

            ZStack {
                HourlyBarsCanvas(
                    buckets: buckets,
                    showMouse: showMouse,
                    isHourly: isHourly,
                    palette: palette,
                    colorScheme: colorScheme
                )
                .equatable()

                if let hoveredBucketIndex {
                    HourlyHoverCanvas(
                        hoveredBucketIndex: hoveredBucketIndex,
                        bucketCount: bucketCount,
                        palette: palette,
                        colorScheme: colorScheme
                    )
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    let newIdx = ChartLayoutHelper.bucketIndex(at: location, plotRect: plotRect, bucketCount: bucketCount)
                    if hoveredBucketIndex != newIdx {
                        hoveredBucketIndex = newIdx
                    }
                case .ended:
                    if hoveredBucketIndex != nil {
                        hoveredBucketIndex = nil
                    }
                }
            }
        }
        .frame(height: 215)
    }

    private var emptyPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text("该范围暂无时段统计数据")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("授权输入监控后，敲击键盘或点击鼠标将自动累计并实时呈现")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 185)
    }
}

// MARK: - 底层静态柱状图 Canvas（hover 时完全不重绘）

private struct HourlyBarsCanvas: View, Equatable {
    let buckets: [TimeBucketStat]
    let showMouse: Bool
    let isHourly: Bool
    let palette: HeatmapPalette
    let colorScheme: ColorScheme

    nonisolated static func == (lhs: HourlyBarsCanvas, rhs: HourlyBarsCanvas) -> Bool {
        lhs.buckets == rhs.buckets &&
        lhs.showMouse == rhs.showMouse &&
        lhs.isHourly == rhs.isHourly &&
        lhs.palette == rhs.palette &&
        lhs.colorScheme == rhs.colorScheme
    }

    var body: some View {
        Canvas { context, size in
            let plotRect = ChartLayoutHelper.plotRect(in: size)
            guard plotRect.width > 20, plotRect.height > 20, !buckets.isEmpty else { return }

            let maxRaw = buckets.reduce(0) { partial, item in
                let val = showMouse ? (item.keyboardCount + item.mouseCount) : item.keyboardCount
                return max(partial, val)
            }
            let ceiling = ChartLayoutHelper.niceCeiling(max(maxRaw, 4))

            // 1. 水平网格与 Y 轴刻度（4 档）
            let tickCount = 4
            let gridColor = colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
            let axisTextColor = colorScheme == .dark ? Color.white.opacity(0.55) : Color.black.opacity(0.52)

            for step in 0...tickCount {
                let ratio = CGFloat(step) / CGFloat(tickCount)
                let y = plotRect.maxY - ratio * plotRect.height
                var line = Path()
                line.move(to: CGPoint(x: plotRect.minX, y: y))
                line.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                context.stroke(
                    line,
                    with: .color(gridColor),
                    style: StrokeStyle(lineWidth: step == 0 ? 0.8 : 0.6, dash: step == 0 ? [] : [3, 4])
                )

                let tickVal = Int((Double(ceiling) * Double(ratio)).rounded())
                let label = context.resolve(
                    Text(tickVal.formatted())
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(axisTextColor)
                )
                context.draw(label, at: CGPoint(x: plotRect.minX - 8, y: y), anchor: .trailing)
            }

            // 2. X 轴等距刻度
            let strideStep = isHourly ? 3 : 6
            let slotWidth = plotRect.width / CGFloat(buckets.count)
            for idx in stride(from: 0, to: buckets.count, by: strideStep) {
                let centerX = plotRect.minX + (CGFloat(idx) + 0.5) * slotWidth
                let title = isHourly
                    ? String(format: "%02d时", idx)
                    : DateSlotHelper.halfHourLabel(idx)
                let resolved = context.resolve(
                    Text(title)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(axisTextColor)
                )
                context.draw(resolved, at: CGPoint(x: centerX, y: plotRect.maxY + 8), anchor: .top)
            }

            // 3. 柱体绘制（键盘在底，鼠标堆叠在上）
            let barGap = max(1.5, min(6.0, slotWidth * 0.28))
            let barWidth = max(2.0, slotWidth - barGap)
            let corner = min(4.0, barWidth * 0.35)

            let keyGradient = Gradient(colors: [palette.accentColor, palette.accentColor.opacity(0.70)])
            let mouseGradient = Gradient(colors: [palette.secondaryColor, palette.secondaryColor.opacity(0.65)])

            for (idx, bucket) in buckets.enumerated() {
                let x = plotRect.minX + CGFloat(idx) * slotWidth + (slotWidth - barWidth) * 0.5
                let kbCount = bucket.keyboardCount
                let msCount = showMouse ? bucket.mouseCount : 0
                guard kbCount > 0 || msCount > 0 else { continue }

                let kbHeight = CGFloat(kbCount) / CGFloat(ceiling) * plotRect.height
                let msHeight = CGFloat(msCount) / CGFloat(ceiling) * plotRect.height

                if kbCount > 0 {
                    let kbRect = CGRect(
                        x: x,
                        y: plotRect.maxY - kbHeight,
                        width: barWidth,
                        height: max(1.5, kbHeight)
                    )
                    let kbPath = ChartLayoutHelper.topRoundedRect(kbRect, radius: msCount > 0 ? 1.5 : corner)
                    context.fill(
                        kbPath,
                        with: .linearGradient(
                            keyGradient,
                            startPoint: CGPoint(x: kbRect.midX, y: kbRect.minY),
                            endPoint: CGPoint(x: kbRect.midX, y: kbRect.maxY)
                        )
                    )
                }

                if msCount > 0 {
                    let msRect = CGRect(
                        x: x,
                        y: plotRect.maxY - kbHeight - msHeight,
                        width: barWidth,
                        height: max(1.5, msHeight)
                    )
                    let msPath = ChartLayoutHelper.topRoundedRect(msRect, radius: corner)
                    context.fill(
                        msPath,
                        with: .linearGradient(
                            mouseGradient,
                            startPoint: CGPoint(x: msRect.midX, y: msRect.minY),
                            endPoint: CGPoint(x: msRect.midX, y: msRect.maxY)
                        )
                    )
                }
            }
        }
    }
}

// MARK: - 独立悬停高亮层（仅绘制当前柱槽竖线与高亮背景）

private struct HourlyHoverCanvas: View {
    let hoveredBucketIndex: Int
    let bucketCount: Int
    let palette: HeatmapPalette
    let colorScheme: ColorScheme

    var body: some View {
        Canvas { context, size in
            let plotRect = ChartLayoutHelper.plotRect(in: size)
            guard bucketCount > 0, hoveredBucketIndex >= 0, hoveredBucketIndex < bucketCount else { return }

            let slotWidth = plotRect.width / CGFloat(bucketCount)
            let slotRect = CGRect(
                x: plotRect.minX + CGFloat(hoveredBucketIndex) * slotWidth,
                y: plotRect.minY,
                width: slotWidth,
                height: plotRect.height
            )
            context.fill(
                Path(roundedRect: slotRect, cornerRadius: 4, style: .continuous),
                with: .color(palette.secondaryColor.opacity(colorScheme == .dark ? 0.12 : 0.08))
            )

            var rule = Path()
            rule.move(to: CGPoint(x: slotRect.midX, y: plotRect.minY))
            rule.addLine(to: CGPoint(x: slotRect.midX, y: plotRect.maxY))
            context.stroke(
                rule,
                with: .color(colorScheme == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.20)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 图表几何与刻度辅助

private enum ChartLayoutHelper {
    static func plotRect(in size: CGSize) -> CGRect {
        let leftInset: CGFloat = 50
        let rightInset: CGFloat = 12
        let topInset: CGFloat = 10
        let bottomInset: CGFloat = 26
        return CGRect(
            x: leftInset,
            y: topInset,
            width: max(1, size.width - leftInset - rightInset),
            height: max(1, size.height - topInset - bottomInset)
        )
    }

    static func bucketIndex(at location: CGPoint, plotRect: CGRect, bucketCount: Int) -> Int? {
        guard bucketCount > 0, plotRect.contains(location) else { return nil }
        let slotWidth = plotRect.width / CGFloat(bucketCount)
        let idx = Int((location.x - plotRect.minX) / slotWidth)
        return (0..<bucketCount).contains(idx) ? idx : nil
    }

    static func niceCeiling(_ value: Int) -> Int {
        guard value > 4 else { return 4 }
        let raw = Double(value)
        let exp = floor(log10(raw))
        let base = pow(10.0, exp)
        let fraction = raw / base
        let niceFraction: Double
        if fraction <= 1.0 {
            niceFraction = 1.0
        } else if fraction <= 1.2 {
            niceFraction = 1.2
        } else if fraction <= 1.5 {
            niceFraction = 1.5
        } else if fraction <= 2.0 {
            niceFraction = 2.0
        } else if fraction <= 2.5 {
            niceFraction = 2.5
        } else if fraction <= 3.0 {
            niceFraction = 3.0
        } else if fraction <= 4.0 {
            niceFraction = 4.0
        } else if fraction <= 5.0 {
            niceFraction = 5.0
        } else if fraction <= 6.0 {
            niceFraction = 6.0
        } else if fraction <= 8.0 {
            niceFraction = 8.0
        } else {
            niceFraction = 10.0
        }
        let result = Int(ceil(niceFraction * base))
        return max(4, result)
    }

    static func topRoundedRect(_ rect: CGRect, radius: CGFloat) -> Path {
        let r = min(radius, min(rect.width * 0.5, rect.height * 0.5))
        guard r > 0.5 else { return Path(rect) }
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
