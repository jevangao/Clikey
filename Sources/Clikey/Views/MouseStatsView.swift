import SwiftUI

/// 鼠标点击、滚轮与可选移动距离毛玻璃统计卡片
struct MouseStatsView: View {
    let summary: UsageSummary
    let palette: HeatmapPalette
    @Binding var trackMouseDistance: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var clickItems: [(title: String, icon: String, count: Int, color: Color)] {
        [
            ("左键点击", "computermouse.fill", summary.mouseLeftClicks, palette.secondaryColor),
            ("右键点击", "contextualmenu.and.cursorarrow", summary.mouseRightClicks, .blue),
            ("滚轮 / 滚动", "arrow.up.arrow.down", summary.mouseScrolls, .indigo),
            ("中键 / 侧键", "circle.grid.2x1", summary.mouseMiddleClicks + summary.mouseOtherClicks, .purple)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.secondaryColor.opacity(0.18))
                        .frame(width: 32, height: 32)
                    Image(systemName: "computermouse.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("鼠标使用统计")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text("点击与滚动频次占比")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("合计 \(summary.totalMouseActions.formatted())")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }

            let total = max(summary.totalMouseActions, 1)
            VStack(spacing: 12) {
                ForEach(clickItems, id: \.title) { item in
                    let ratio = Double(item.count) / Double(total)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Label(item.title, systemImage: item.icon)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text(item.count.formatted())
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                            Text(String(format: "%.0f%%", ratio * 100))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 34, alignment: .trailing)
                        }
                        CapsuleProgressBar(
                            ratio: item.count > 0 ? max(0.03, ratio) : 0,
                            color: item.color,
                            trackOpacity: colorScheme == .dark ? 0.10 : 0.07
                        )
                        .frame(height: 7)
                    }
                }
            }

            // 鼠标移动距离内嵌磨砂胶囊区块（默认关闭以省电）
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                            .foregroundStyle(trackMouseDistance ? palette.secondaryColor : .secondary)
                        Text("鼠标移动距离")
                            .font(.subheadline.weight(.medium))
                        if !trackMouseDistance {
                            Text("已关闭 · 省电")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if trackMouseDistance || summary.mouseDistancePixels > 0 {
                        Text(String(format: "约 %.1f 米（%.0f pt）", summary.estimatedMouseMeters, summary.mouseDistancePixels))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("高频移动事件较耗电，默认不监听，按需开启")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer()

                Toggle("", isOn: $trackMouseDistance)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                    .help("开启后会额外监听鼠标移动轨迹以估算移动距离（略增能耗）")
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.60), lineWidth: 0.8)
                    )
            )
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }
}
