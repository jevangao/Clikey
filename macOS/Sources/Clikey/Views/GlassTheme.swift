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

// MARK: - 窗口轻量背景（零实时模糊与桌面采样开销，保障高刷屏 120fps）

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

/// 窗口整体纯色背景：彻底避免实时桌面模糊与全屏径向渐变光栅化开销
struct AmbientGlassBackdrop: View {
    let palette: HeatmapPalette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        (colorScheme == .dark
            ? Color(red: 0.105, green: 0.11, blue: 0.125)
            : Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
    }
}

// MARK: - 内容层高性能实体卡片修饰符（零离屏阴影与实时材质）

struct FrostedGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var padding: CGFloat = 18
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fillColor = colorScheme == .dark
            ? Color(red: 0.155, green: 0.16, blue: 0.18)
            : Color(nsColor: .controlBackgroundColor)
        let borderColor = colorScheme == .dark
            ? Color.white.opacity(0.09)
            : Color.black.opacity(0.08)

        content
            .padding(padding)
            .background {
                shape.fill(fillColor)
            }
            .overlay {
                shape.strokeBorder(borderColor, lineWidth: 1)
            }
    }
}

// MARK: - 控制层轻量胶囊与圆形表面修饰符（禁用实时 Liquid Glass 折射与阴影以消除掉帧）

struct LiquidGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let baseFill = colorScheme == .dark
            ? Color.white.opacity(0.09)
            : Color(nsColor: .controlBackgroundColor)
        let borderColor = colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.black.opacity(0.09)

        content
            .background {
                if let tint {
                    ZStack {
                        shape.fill(baseFill)
                        shape.fill(tint.opacity(colorScheme == .dark ? 0.24 : 0.15))
                    }
                } else {
                    shape.fill(baseFill)
                }
            }
            .overlay {
                shape.strokeBorder(borderColor, lineWidth: 1)
            }
    }
}

/// 控件分组容器（保持接口兼容，直接透传子视图以零开销布局）
struct LiquidGlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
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
