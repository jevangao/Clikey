import SwiftUI
import AppKit

// MARK: - 热力图配色主题（精调高质感苹果玻璃色板）

enum HeatmapPalette: String, CaseIterable, Identifiable, Sendable {
    case ember = "熔岩琥珀"
    case aurora = "极光液态"
    case frost = "冰晶晴空"

    var id: String { rawValue }

    /// 主题主强调色
    var accentColor: Color {
        switch self {
        case .ember:  return Color(red: 1.00, green: 0.45, blue: 0.18)
        case .aurora: return Color(red: 0.18, green: 0.85, blue: 0.72)
        case .frost:  return Color(red: 0.24, green: 0.62, blue: 1.00)
        }
    }

    /// 主题辅色（用于图表鼠标柱体与环境氛围光）
    var secondaryColor: Color {
        switch self {
        case .ember:  return Color(red: 0.16, green: 0.78, blue: 0.72)
        case .aurora: return Color(red: 0.66, green: 0.42, blue: 1.00)
        case .frost:  return Color(red: 0.34, green: 0.84, blue: 0.88)
        }
    }

    /// 主题预览渐变色
    var previewColors: [Color] {
        switch self {
        case .ember:
            return [
                Color(red: 0.26, green: 0.76, blue: 0.86),
                Color(red: 0.98, green: 0.76, blue: 0.24),
                Color(red: 0.96, green: 0.26, blue: 0.28)
            ]
        case .aurora:
            return [
                Color(red: 0.20, green: 0.56, blue: 0.96),
                Color(red: 0.14, green: 0.86, blue: 0.68),
                Color(red: 0.82, green: 0.34, blue: 0.96)
            ]
        case .frost:
            return [
                Color(red: 0.46, green: 0.84, blue: 0.98),
                Color(red: 0.22, green: 0.54, blue: 0.98),
                Color(red: 0.44, green: 0.26, blue: 0.94)
            ]
        }
    }

    /// 根据归一化强度 [0, 1] 返回热力 RGB 分量（用于键帽顶面渐变与背光光晕）
    func heatComponents(for intensity: Double) -> (r: Double, g: Double, b: Double) {
        let stops: [(Double, Double, Double, Double)]
        switch self {
        case .ember:
            // 清透青蓝 -> 暖金琥珀 -> 珊瑚亮橙 -> 宝石炽红
            stops = [
                (0.00, 0.22, 0.74, 0.84),
                (0.32, 0.98, 0.77, 0.25),
                (0.68, 0.99, 0.44, 0.16),
                (1.00, 0.93, 0.19, 0.27)
            ]
        case .aurora:
            // 深海蓝 -> 极光薄荷青 -> 亮青绿 -> 霓虹紫粉
            stops = [
                (0.00, 0.18, 0.46, 0.92),
                (0.35, 0.12, 0.82, 0.74),
                (0.70, 0.46, 0.40, 0.98),
                (1.00, 0.94, 0.28, 0.68)
            ]
        case .frost:
            // 冰雾青 -> 晴空蓝 -> 钴蓝 -> 紫晶靛
            stops = [
                (0.00, 0.38, 0.84, 0.96),
                (0.38, 0.22, 0.62, 0.99),
                (0.72, 0.32, 0.38, 0.98),
                (1.00, 0.56, 0.24, 0.96)
            ]
        }

        let t = min(1.0, max(0.0, intensity))
        for i in 0..<(stops.count - 1) {
            let a = stops[i]
            let b = stops[i + 1]
            if t >= a.0 && t <= b.0 {
                let local = (t - a.0) / max(0.0001, b.0 - a.0)
                return (
                    a.1 + (b.1 - a.1) * local,
                    a.2 + (b.2 - a.2) * local,
                    a.3 + (b.3 - a.3) * local
                )
            }
        }
        let last = stops.last!
        return (last.1, last.2, last.3)
    }

    func heatColor(for intensity: Double) -> Color {
        let c = heatComponents(for: intensity)
        return Color(red: c.r, green: c.g, blue: c.b)
    }
}

// MARK: - 窗口底层通透毛玻璃 (NSVisualEffectView)

struct VisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// 窗口整体液态环境背景：底层透出桌面柔焦光影 + 极克制的主题环境氛围光斑
struct AmbientGlassBackdrop: View {
    let palette: HeatmapPalette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            VisualEffectBackdrop(material: .underWindowBackground, blendingMode: .behindWindow)

            // 极柔和的环境散射光，让上层玻璃与毛玻璃卡片产生自然折射层次
            GeometryReader { geo in
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    palette.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.11),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: max(geo.size.width * 0.45, 260)
                            )
                        )
                        .frame(width: geo.size.width * 0.75, height: geo.size.width * 0.75)
                        .offset(x: -geo.size.width * 0.25, y: -geo.size.height * 0.28)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    palette.secondaryColor.opacity(colorScheme == .dark ? 0.15 : 0.10),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: max(geo.size.width * 0.42, 240)
                            )
                        )
                        .frame(width: geo.size.width * 0.70, height: geo.size.width * 0.70)
                        .offset(x: geo.size.width * 0.30, y: geo.size.height * 0.26)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

// MARK: - 内容层毛玻璃卡片修饰符（带 45° 镜面高光描边与柔和深度阴影）

struct FrostedGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var padding: CGFloat = 18
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background {
                // 使用高性能半透明玻璃着色层承接底层 NSVisualEffectView 的桌面模糊，
                // 避免滚动内容内多层嵌套实时 Material 模糊导致的严重掉帧
                shape.fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.085), Color.white.opacity(0.045)]
                            : [Color.white.opacity(0.68), Color.white.opacity(0.46)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                // 45° 镜面玻璃高光边缘（Specular Rim Highlight）
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.88),
                            Color.white.opacity(colorScheme == .dark ? 0.08 : 0.30),
                            Color.white.opacity(colorScheme == .dark ? 0.03 : 0.16)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.055),
                radius: 10,
                x: 0,
                y: 4
            )
    }
}

// MARK: - 控制层原生 Liquid Glass 修饰符（macOS 26+ 使用原生 .glassEffect，低版本平滑降级）

struct LiquidGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(
                    {
                        var g = Glass.regular
                        if let tint { g = g.tint(tint) }
                        if interactive { g = g.interactive() }
                        return g
                    }(),
                    in: shape
                )
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(tint.opacity(colorScheme == .dark ? 0.22 : 0.14))
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.30 : 0.82),
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.22 : 0.07), radius: 8, y: 3)
        }
    }
}

/// 液态玻璃控件分组容器（macOS 26+ 自动启用原生 GlassEffectContainer 融合折射）
struct LiquidGlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    func frostedCard(cornerRadius: CGFloat = 22, padding: CGFloat = 18) -> some View {
        modifier(FrostedGlassCardModifier(cornerRadius: cornerRadius, padding: padding))
    }

    func liquidGlass<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(shape: shape, tint: tint, interactive: interactive))
    }

    func liquidGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        liquidGlass(in: Capsule(), tint: tint, interactive: interactive)
    }

    func liquidGlassCircle(tint: Color? = nil, interactive: Bool = false) -> some View {
        liquidGlass(in: Circle(), tint: tint, interactive: interactive)
    }
}
