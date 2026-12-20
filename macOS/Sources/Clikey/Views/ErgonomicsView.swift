import SwiftUI

/// 左右手均衡与十指人体工学负载洞察卡片（纯基于键位聚合计数，零额外隐私开销）
struct ErgonomicsView: View, Equatable {
    let ergonomics: ErgonomicsSummary
    let palette: HeatmapPalette
    @Environment(\.colorScheme) private var colorScheme

    nonisolated static func == (lhs: ErgonomicsView, rhs: ErgonomicsView) -> Bool {
        lhs.ergonomics == rhs.ergonomics && lhs.palette == rhs.palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.secondaryColor.opacity(0.18))
                        .frame(width: 32, height: 32)
                    Image(systemName: "hand.raised.fingers.spread.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("左右手与指法均衡")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text(ergonomics.insightNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if ergonomics.thumbCount > 0 {
                    Text("双拇指（空格/⌘）\(ergonomics.thumbCount.formatted()) 次")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
            }

            if ergonomics.totalClassified == 0 {
                HStack {
                    Spacer()
                    Text("敲击键盘后自动呈现左右手与十指负载分布")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 26)
            } else {
                // 1. 左右手比例条
                let leftPct = Int((ergonomics.leftHandRatio * 100).rounded())
                let rightPct = 100 - leftPct

                VStack(spacing: 6) {
                    HStack {
                        Label("左手 \(leftPct)%（\(ergonomics.leftHandCount.formatted())）", systemImage: "hand.point.left.fill")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(palette.accentColor)
                        Spacer()
                        Label("右手 \(rightPct)%（\(ergonomics.rightHandCount.formatted())）", systemImage: "hand.point.right.fill")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(palette.secondaryColor)
                    }

                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        let leftW = w * CGFloat(ergonomics.leftHandRatio)
                        HStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(palette.accentColor)
                                .frame(width: max(4, leftW - 1))
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(palette.secondaryColor)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 9)
                }

                // 2. 九区手指负载柱状分布（左小/无名/中/食 + 拇指 + 右食/中/无名/小）
                let maxFinger = max(ergonomics.fingerLoads.map(\.count).max() ?? 1, 1)
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(ergonomics.fingerLoads) { item in
                        let norm = Double(item.count) / Double(maxFinger)
                        let barColor: Color = item.zone == .thumbs
                            ? .indigo
                            : (item.zone.isLeftHand ? palette.accentColor : palette.secondaryColor)

                        VStack(spacing: 4) {
                            Text(item.count > 0 ? "\(Int((item.ratio * 100).rounded()))%" : "0%")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)

                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                                    .frame(height: 54)
                                if item.count > 0 {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(barColor.opacity(0.88))
                                        .frame(height: max(4, CGFloat(norm) * 54))
                                }
                            }

                            Text(item.zone.shortLabel)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .help("\(item.zone.rawValue)：\(item.count.formatted()) 次（占比 \(String(format: "%.1f%%", item.ratio * 100))）")
                    }
                }
            }
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }
}
