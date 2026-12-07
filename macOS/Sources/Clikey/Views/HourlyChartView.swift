import SwiftUI
import Charts

/// 24 小时 / 48 半小时活跃时段分布图（毛玻璃卡片 + 液态玻璃悬停浮岛）
struct HourlyChartView: View {
    let summary: UsageSummary
    @Binding var granularity: TimeGranularity
    let palette: HeatmapPalette
    @Binding var selectedKeyCode: String?

    @State private var hoveredBucketIndex: Int? = nil
    @Namespace private var granularityNamespace
    @Environment(\.colorScheme) private var colorScheme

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

    private var chartRows: [ChartSeriesPoint] {
        var rows: [ChartSeriesPoint] = []
        for bucket in activeBuckets {
            rows.append(ChartSeriesPoint(
                bucketIndex: bucket.index,
                label: bucket.label,
                series: "键盘",
                count: bucket.keyboardCount
            ))
            if selectedKeyCode == nil {
                rows.append(ChartSeriesPoint(
                    bucketIndex: bucket.index,
                    label: bucket.label,
                    series: "鼠标",
                    count: bucket.mouseCount
                ))
            }
        }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar

            if activeBuckets.allSatisfy({ $0.totalCount == 0 }) {
                emptyPlaceholder
            } else {
                chartBody
            }
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }

    private var headerBar: some View {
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

            // 悬停实时液态玻璃详情气泡
            if let idx = hoveredBucketIndex,
               let bucket = activeBuckets.first(where: { $0.index == idx }) {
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
                .padding(.vertical, 6)
                .liquidGlassCapsule(tint: palette.secondaryColor.opacity(0.18))
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }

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

    private var granularitySwitcher: some View {
        HStack(spacing: 2) {
            ForEach(TimeGranularity.allCases) { item in
                let active = granularity == item
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        granularity = item
                    }
                } label: {
                    Text(item.rawValue)
                        .font(.caption.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? .primary : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background {
                            if active {
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.88))
                                    .matchedGeometryEffect(id: "granularityPill", in: granularityNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .liquidGlassCapsule(interactive: true)
    }

    private var chartBody: some View {
        let isHourly = (selectedKeyCode != nil) || (granularity == .hourly)
        let strideStep = isHourly ? 3 : 6
        let maxIdx = isHourly ? 23 : 47

        return Chart {
            if let hoveredIdx = hoveredBucketIndex {
                RuleMark(x: .value("当前时段", hoveredIdx))
                    .foregroundStyle(Color.primary.opacity(0.16))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }

            ForEach(chartRows) { point in
                BarMark(
                    x: .value("时段", point.bucketIndex),
                    y: .value("次数", point.count),
                    width: .automatic
                )
                .foregroundStyle(by: .value("类型", point.series))
                .cornerRadius(4)
                .opacity(hoveredBucketIndex == nil || hoveredBucketIndex == point.bucketIndex ? 1.0 : 0.38)
            }
        }
        .chartForegroundStyleScale([
            "键盘": LinearGradient(
                colors: [palette.accentColor, palette.accentColor.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            ),
            "鼠标": LinearGradient(
                colors: [palette.secondaryColor, palette.secondaryColor.opacity(0.62)],
                startPoint: .top,
                endPoint: .bottom
            )
        ])
        .chartXScale(domain: -0.5...(Double(maxIdx) + 0.5))
        .chartXAxis {
            AxisMarks(values: Array(stride(from: 0, through: maxIdx, by: strideStep))) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisTick()
                AxisValueLabel {
                    if let idx = value.as(Int.self) {
                        let label = isHourly
                            ? String(format: "%02d时", idx)
                            : DateSlotHelper.halfHourLabel(idx)
                        Text(label)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel {
                    if let intVal = value.as(Int.self) {
                        Text(intVal.formatted())
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartLegend(position: .top, alignment: .trailing)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard let plotFrame = proxy.plotFrame else { return }
                            let origin = geo[plotFrame].origin
                            let xPos = location.x - origin.x
                            if let rawVal: Double = proxy.value(atX: xPos) {
                                let rounded = Int(rawVal.rounded())
                                hoveredBucketIndex = (0...maxIdx).contains(rounded) ? rounded : nil
                            }
                        case .ended:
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

private struct ChartSeriesPoint: Identifiable {
    let bucketIndex: Int
    let label: String
    let series: String
    let count: Int

    var id: String { "\(bucketIndex)_\(series)" }
}
