import Foundation

/// 键盘配列标识（与 Windows 版 6 套主流物理配列 1:1 保持一致）
enum KeyboardLayoutId: String, CaseIterable, Identifiable, Codable, Sendable {
    case macBook78 = "macBook78"
    case compact68 = "compact68"
    case laptop75 = "laptop75"
    case tkl87 = "tkl87"
    case compact98 = "compact98"
    case fullSize104 = "fullSize104"

    var id: String { rawValue }
}

/// 单个键帽的布局定义（支持基于标准 1U 的精确网格坐标，适配任意 65%/75%/80%/98%/100%/MacBook 配列）
struct KeyCapSpec: Identifiable, Hashable, Sendable {
    let id: String
    /// 对应统计表中的 key_code
    let keyCode: String
    /// 主显示标签
    let label: String
    /// 副显示标签（如数字键上方的符号）
    let subLabel: String?
    /// 左上角 X 坐标（单位：1U）
    let x: Double
    /// 左上角 Y 坐标（单位：1U）
    let y: Double
    /// 相对标准键帽 (1.0U) 的宽度倍数
    let widthUnits: Double
    /// 相对标准键帽 (1.0U) 的高度倍数
    let heightUnits: Double
    /// 对齐样式
    let alignment: KeyLabelAlignment
    /// 是否紧凑小键帽（功能区 / 导航区 / 半高方向键）
    let isCompact: Bool

    init(
        _ keyCode: String,
        label: String,
        subLabel: String? = nil,
        x: Double = 0,
        y: Double = 0,
        width: Double = 1.0,
        height: Double = 1.0,
        alignment: KeyLabelAlignment = .center,
        isCompact: Bool = false
    ) {
        self.id = keyCode
        self.keyCode = keyCode
        self.label = label
        self.subLabel = subLabel
        self.x = x
        self.y = y
        self.widthUnits = width
        self.heightUnits = height
        self.alignment = alignment
        self.isCompact = isCompact
    }
}

enum KeyLabelAlignment: Hashable, Sendable {
    case center
    case bottomLeading
    case bottomTrailing
}

/// 完整物理键盘布局定义
struct KeyboardLayoutDefinition: Identifiable, Hashable, Sendable {
    let id: KeyboardLayoutId
    let name: String
    let shortName: String
    let description: String
    let totalWidthUnits: Double
    let totalHeightUnits: Double
    let keys: [KeyCapSpec]

    var keyCount: Int { keys.count }
    var aspectRatio: Double { totalWidthUnits / max(totalHeightUnits, 1.0) }
}

/// 覆盖市面主流电脑与机械键盘尺寸的 6 套标准物理配列（与 Windows 版保持 1:1 坐标一致）
enum KeyboardLayoutCatalog {
    static let all: [KeyboardLayoutDefinition] = [
        macBook78,
        compact68,
        laptop75,
        tkl87,
        compact98,
        fullSize104
    ]

    static func definition(for id: KeyboardLayoutId) -> KeyboardLayoutDefinition {
        switch id {
        case .macBook78:   return macBook78
        case .compact68:   return compact68
        case .laptop75:    return laptop75
        case .tkl87:       return tkl87
        case .compact98:   return compact98
        case .fullSize104: return fullSize104
        }
    }

    // MARK: - 公共标准 ANSI 主字母区构建辅助

    private static func add(
        _ keys: inout [KeyCapSpec],
        _ keyCode: String,
        _ label: String,
        x: inout Double,
        y: Double,
        width: Double = 1.0,
        height: Double = 1.0,
        subLabel: String? = nil,
        alignment: KeyLabelAlignment = .center,
        isCompact: Bool = false
    ) {
        keys.append(KeyCapSpec(
            keyCode,
            label: label,
            subLabel: subLabel,
            x: x,
            y: y,
            width: width,
            height: height,
            alignment: alignment,
            isCompact: isCompact
        ))
        x += width
    }

    private static func addStandardNumberRow(
        _ keys: inout [KeyCapSpec],
        y: Double,
        firstKeyCode: String = "Backquote",
        firstLabel: String = "`",
        firstSub: String? = "~"
    ) {
        var x = 0.0
        add(&keys, firstKeyCode, firstLabel, x: &x, y: y, subLabel: firstSub)
        add(&keys, "Digit1", "1", x: &x, y: y, subLabel: "!")
        add(&keys, "Digit2", "2", x: &x, y: y, subLabel: "@")
        add(&keys, "Digit3", "3", x: &x, y: y, subLabel: "#")
        add(&keys, "Digit4", "4", x: &x, y: y, subLabel: "$")
        add(&keys, "Digit5", "5", x: &x, y: y, subLabel: "%")
        add(&keys, "Digit6", "6", x: &x, y: y, subLabel: "^")
        add(&keys, "Digit7", "7", x: &x, y: y, subLabel: "&")
        add(&keys, "Digit8", "8", x: &x, y: y, subLabel: "*")
        add(&keys, "Digit9", "9", x: &x, y: y, subLabel: "(")
        add(&keys, "Digit0", "0", x: &x, y: y, subLabel: ")")
        add(&keys, "Minus", "-", x: &x, y: y, subLabel: "_")
        add(&keys, "Equal", "=", x: &x, y: y, subLabel: "+")
        add(&keys, "Backspace", "⌫", x: &x, y: y, width: 2.0, alignment: .bottomTrailing)
    }

    private static func addStandardQwertyRow(_ keys: inout [KeyCapSpec], y: Double) {
        var x = 0.0
        add(&keys, "Tab", "⇥", x: &x, y: y, width: 1.5, alignment: .bottomLeading)
        for ch in "QWERTYUIOP" {
            add(&keys, "Key\(ch)", String(ch), x: &x, y: y)
        }
        add(&keys, "BracketLeft", "[", x: &x, y: y, subLabel: "{")
        add(&keys, "BracketRight", "]", x: &x, y: y, subLabel: "}")
        add(&keys, "Backslash", "\\", x: &x, y: y, width: 1.5, subLabel: "|")
    }

    private static func addStandardAsdfRow(_ keys: inout [KeyCapSpec], y: Double) {
        var x = 0.0
        add(&keys, "CapsLock", "⇪", x: &x, y: y, width: 1.75, alignment: .bottomLeading)
        for ch in "ASDFGHJKL" {
            add(&keys, "Key\(ch)", String(ch), x: &x, y: y)
        }
        add(&keys, "Semicolon", ";", x: &x, y: y, subLabel: ":")
        add(&keys, "Quote", "'", x: &x, y: y, subLabel: "\"")
        add(&keys, "Enter", "↩", x: &x, y: y, width: 2.25, alignment: .bottomTrailing)
    }

    private static func addStandardZxcvRow(_ keys: inout [KeyCapSpec], y: Double, rightShiftWidth: Double = 2.75) {
        var x = 0.0
        add(&keys, "ShiftLeft", "⇧", x: &x, y: y, width: 2.25, alignment: .bottomLeading)
        for ch in "ZXCVBNM" {
            add(&keys, "Key\(ch)", String(ch), x: &x, y: y)
        }
        add(&keys, "Comma", ",", x: &x, y: y, subLabel: "<")
        add(&keys, "Period", ".", x: &x, y: y, subLabel: ">")
        add(&keys, "Slash", "/", x: &x, y: y, subLabel: "?")
        add(&keys, "ShiftRight", "⇧", x: &x, y: y, width: rightShiftWidth, alignment: .bottomTrailing)
    }

    // MARK: - 1. MacBook 78 键 ANSI

    static let macBook78: KeyboardLayoutDefinition = {
        var keys: [KeyCapSpec] = []
        keys.reserveCapacity(78)

        var x = 0.0
        add(&keys, "Escape", "esc", x: &x, y: 0, width: 1.5, height: 0.68, alignment: .bottomLeading, isCompact: true)
        for i in 1...12 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.68, isCompact: true) }
        add(&keys, "ForwardDelete", "⌦", x: &x, y: 0, width: 1.0, height: 0.68, isCompact: true)

        x = 0.0
        add(&keys, "Backquote", "`", x: &x, y: 0.68, subLabel: "~")
        add(&keys, "Digit1", "1", x: &x, y: 0.68, subLabel: "!")
        add(&keys, "Digit2", "2", x: &x, y: 0.68, subLabel: "@")
        add(&keys, "Digit3", "3", x: &x, y: 0.68, subLabel: "#")
        add(&keys, "Digit4", "4", x: &x, y: 0.68, subLabel: "$")
        add(&keys, "Digit5", "5", x: &x, y: 0.68, subLabel: "%")
        add(&keys, "Digit6", "6", x: &x, y: 0.68, subLabel: "^")
        add(&keys, "Digit7", "7", x: &x, y: 0.68, subLabel: "&")
        add(&keys, "Digit8", "8", x: &x, y: 0.68, subLabel: "*")
        add(&keys, "Digit9", "9", x: &x, y: 0.68, subLabel: "(")
        add(&keys, "Digit0", "0", x: &x, y: 0.68, subLabel: ")")
        add(&keys, "Minus", "-", x: &x, y: 0.68, subLabel: "_")
        add(&keys, "Equal", "=", x: &x, y: 0.68, subLabel: "+")
        add(&keys, "Backspace", "⌫", x: &x, y: 0.68, width: 1.5, alignment: .bottomTrailing)

        x = 0.0
        add(&keys, "Tab", "⇥", x: &x, y: 1.68, width: 1.5, alignment: .bottomLeading)
        for ch in "QWERTYUIOP" { add(&keys, "Key\(ch)", String(ch), x: &x, y: 1.68) }
        add(&keys, "BracketLeft", "[", x: &x, y: 1.68, subLabel: "{")
        add(&keys, "BracketRight", "]", x: &x, y: 1.68, subLabel: "}")
        add(&keys, "Backslash", "\\", x: &x, y: 1.68, width: 1.0, subLabel: "|")

        x = 0.0
        add(&keys, "CapsLock", "⇪", x: &x, y: 2.68, width: 1.75, alignment: .bottomLeading)
        for ch in "ASDFGHJKL" { add(&keys, "Key\(ch)", String(ch), x: &x, y: 2.68) }
        add(&keys, "Semicolon", ";", x: &x, y: 2.68, subLabel: ":")
        add(&keys, "Quote", "'", x: &x, y: 2.68, subLabel: "\"")
        add(&keys, "Enter", "↩", x: &x, y: 2.68, width: 1.75, alignment: .bottomTrailing)

        x = 0.0
        add(&keys, "ShiftLeft", "⇧", x: &x, y: 3.68, width: 2.25, alignment: .bottomLeading)
        for ch in "ZXCVBNM" { add(&keys, "Key\(ch)", String(ch), x: &x, y: 3.68) }
        add(&keys, "Comma", ",", x: &x, y: 3.68, subLabel: "<")
        add(&keys, "Period", ".", x: &x, y: 3.68, subLabel: ">")
        add(&keys, "Slash", "/", x: &x, y: 3.68, subLabel: "?")
        add(&keys, "ShiftRight", "⇧", x: &x, y: 3.68, width: 2.25, alignment: .bottomTrailing)

        x = 0.0
        add(&keys, "Fn", "fn", x: &x, y: 4.68, width: 1.0, alignment: .bottomLeading)
        add(&keys, "ControlLeft", "⌃", x: &x, y: 4.68, width: 1.0)
        add(&keys, "OptionLeft", "⌥", x: &x, y: 4.68, width: 1.0)
        add(&keys, "CommandLeft", "⌘", x: &x, y: 4.68, width: 1.25)
        add(&keys, "Space", "", x: &x, y: 4.68, width: 5.0)
        add(&keys, "CommandRight", "⌘", x: &x, y: 4.68, width: 1.25)
        add(&keys, "OptionRight", "⌥", x: &x, y: 4.68, width: 1.0)
        add(&keys, "ArrowLeft", "◀", x: &x, y: 4.68, width: 1.0)
        keys.append(KeyCapSpec("ArrowUp", label: "▲", x: x, y: 4.68, width: 1.0, height: 0.5, isCompact: true))
        keys.append(KeyCapSpec("ArrowDown", label: "▼", x: x, y: 5.18, width: 1.0, height: 0.5, isCompact: true))
        x += 1.0
        add(&keys, "ArrowRight", "▶", x: &x, y: 4.68, width: 1.0)

        return KeyboardLayoutDefinition(
            id: .macBook78,
            name: "MacBook 78 键 ANSI",
            shortName: "Mac 78键",
            description: "MacBook / Apple 妙控键盘标准 78 键比例",
            totalWidthUnits: 14.5,
            totalHeightUnits: 5.68,
            keys: keys
        )
    }()

    // MARK: - 2. 65% 紧凑 68 键

    static let compact68: KeyboardLayoutDefinition = {
        var keys: [KeyCapSpec] = []
        keys.reserveCapacity(68)

        addStandardNumberRow(&keys, y: 0, firstKeyCode: "Escape", firstLabel: "Esc", firstSub: "~")
        keys.append(KeyCapSpec("ForwardDelete", label: "Del", x: 15.0, y: 0, width: 1.0, height: 1.0))

        addStandardQwertyRow(&keys, y: 1)
        keys.append(KeyCapSpec("PageUp", label: "PgUp", x: 15.0, y: 1, width: 1.0, height: 1.0))

        addStandardAsdfRow(&keys, y: 2)
        keys.append(KeyCapSpec("PageDown", label: "PgDn", x: 15.0, y: 2, width: 1.0, height: 1.0))

        addStandardZxcvRow(&keys, y: 3, rightShiftWidth: 1.75)
        keys.append(KeyCapSpec("ArrowUp", label: "▲", x: 14.0, y: 3, width: 1.0, height: 1.0))
        keys.append(KeyCapSpec("End", label: "End", x: 15.0, y: 3, width: 1.0, height: 1.0))

        var x = 0.0
        add(&keys, "ControlLeft", "⌃", x: &x, y: 4, width: 1.25, alignment: .bottomLeading)
        add(&keys, "OptionLeft", "⌥", x: &x, y: 4, width: 1.25)
        add(&keys, "CommandLeft", "⌘", x: &x, y: 4, width: 1.25)
        add(&keys, "Space", "", x: &x, y: 4, width: 6.25)
        add(&keys, "CommandRight", "⌘", x: &x, y: 4, width: 1.0)
        add(&keys, "Fn", "Fn", x: &x, y: 4, width: 1.0)
        add(&keys, "ControlRight", "⌃", x: &x, y: 4, width: 1.0)
        add(&keys, "ArrowLeft", "◀", x: &x, y: 4, width: 1.0)
        add(&keys, "ArrowDown", "▼", x: &x, y: 4, width: 1.0)
        add(&keys, "ArrowRight", "▶", x: &x, y: 4, width: 1.0)

        return KeyboardLayoutDefinition(
            id: .compact68,
            name: "65% 紧凑 68 键",
            shortName: "65% 68键",
            description: "便携 65% 外接机械键盘（无 F 区与小键盘，带独立方向键）",
            totalWidthUnits: 16.0,
            totalHeightUnits: 5.0,
            keys: keys
        )
    }()

    // MARK: - 3. 75% 84 键

    static let laptop75: KeyboardLayoutDefinition = {
        var keys: [KeyCapSpec] = []
        keys.reserveCapacity(84)

        var x = 0.0
        add(&keys, "Escape", "Esc", x: &x, y: 0, width: 1.0, height: 0.75, alignment: .bottomLeading, isCompact: true)
        for i in 1...12 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.75, isCompact: true) }
        add(&keys, "PrintScreen", "PrtSc", x: &x, y: 0, width: 1.0, height: 0.75, isCompact: true)
        add(&keys, "Insert", "Ins", x: &x, y: 0, width: 1.0, height: 0.75, isCompact: true)
        add(&keys, "ForwardDelete", "Del", x: &x, y: 0, width: 1.0, height: 0.75, isCompact: true)

        addStandardNumberRow(&keys, y: 0.75)
        keys.append(KeyCapSpec("Home", label: "Home", x: 15.0, y: 0.75, width: 1.0, height: 1.0))

        addStandardQwertyRow(&keys, y: 1.75)
        keys.append(KeyCapSpec("PageUp", label: "PgUp", x: 15.0, y: 1.75, width: 1.0, height: 1.0))

        addStandardAsdfRow(&keys, y: 2.75)
        keys.append(KeyCapSpec("PageDown", label: "PgDn", x: 15.0, y: 2.75, width: 1.0, height: 1.0))

        addStandardZxcvRow(&keys, y: 3.75, rightShiftWidth: 1.75)
        keys.append(KeyCapSpec("ArrowUp", label: "▲", x: 14.0, y: 3.75, width: 1.0, height: 1.0))
        keys.append(KeyCapSpec("End", label: "End", x: 15.0, y: 3.75, width: 1.0, height: 1.0))

        x = 0.0
        add(&keys, "ControlLeft", "⌃", x: &x, y: 4.75, width: 1.25, alignment: .bottomLeading)
        add(&keys, "OptionLeft", "⌥", x: &x, y: 4.75, width: 1.25)
        add(&keys, "CommandLeft", "⌘", x: &x, y: 4.75, width: 1.25)
        add(&keys, "Space", "", x: &x, y: 4.75, width: 6.25)
        add(&keys, "CommandRight", "⌘", x: &x, y: 4.75, width: 1.0)
        add(&keys, "Fn", "Fn", x: &x, y: 4.75, width: 1.0)
        add(&keys, "ControlRight", "⌃", x: &x, y: 4.75, width: 1.0)
        add(&keys, "ArrowLeft", "◀", x: &x, y: 4.75, width: 1.0)
        add(&keys, "ArrowDown", "▼", x: &x, y: 4.75, width: 1.0)
        add(&keys, "ArrowRight", "▶", x: &x, y: 4.75, width: 1.0)

        return KeyboardLayoutDefinition(
            id: .laptop75,
            name: "75% 紧凑 / 84 键",
            shortName: "75% 84键",
            description: "75% 机械键盘与主流 13\"–14\" Windows 轻薄本配列",
            totalWidthUnits: 16.0,
            totalHeightUnits: 5.75,
            keys: keys
        )
    }()

    // MARK: - 4. 80% 标准 TKL 87 键

    private static func buildTklBaseKeys() -> [KeyCapSpec] {
        var keys: [KeyCapSpec] = []
        keys.reserveCapacity(87)

        var x = 0.0
        add(&keys, "Escape", "Esc", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        x = 2.0
        for i in 1...4 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true) }
        x = 6.5
        for i in 5...8 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true) }
        x = 11.0
        for i in 9...12 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true) }

        x = 15.25
        add(&keys, "PrintScreen", "PrtSc", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        add(&keys, "ScrollLock", "ScrLk", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        add(&keys, "Pause", "Pause", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)

        let mainY = 1.2

        addStandardNumberRow(&keys, y: mainY)
        x = 15.25
        add(&keys, "Insert", "Ins", x: &x, y: mainY, isCompact: true)
        add(&keys, "Home", "Home", x: &x, y: mainY, isCompact: true)
        add(&keys, "PageUp", "PgUp", x: &x, y: mainY, isCompact: true)

        addStandardQwertyRow(&keys, y: mainY + 1.0)
        x = 15.25
        add(&keys, "ForwardDelete", "Del", x: &x, y: mainY + 1.0, isCompact: true)
        add(&keys, "End", "End", x: &x, y: mainY + 1.0, isCompact: true)
        add(&keys, "PageDown", "PgDn", x: &x, y: mainY + 1.0, isCompact: true)

        addStandardAsdfRow(&keys, y: mainY + 2.0)

        addStandardZxcvRow(&keys, y: mainY + 3.0, rightShiftWidth: 2.75)
        keys.append(KeyCapSpec("ArrowUp", label: "▲", x: 16.25, y: mainY + 3.0, width: 1.0, height: 1.0))

        x = 0.0
        add(&keys, "ControlLeft", "⌃", x: &x, y: mainY + 4.0, width: 1.25, alignment: .bottomLeading)
        add(&keys, "OptionLeft", "⌥", x: &x, y: mainY + 4.0, width: 1.25)
        add(&keys, "CommandLeft", "⌘", x: &x, y: mainY + 4.0, width: 1.25)
        add(&keys, "Space", "", x: &x, y: mainY + 4.0, width: 6.25)
        add(&keys, "CommandRight", "⌘", x: &x, y: mainY + 4.0, width: 1.25)
        add(&keys, "OptionRight", "⌥", x: &x, y: mainY + 4.0, width: 1.25)
        add(&keys, "ContextMenu", "Menu", x: &x, y: mainY + 4.0, width: 1.25)
        add(&keys, "ControlRight", "⌃", x: &x, y: mainY + 4.0, width: 1.25, alignment: .bottomTrailing)

        x = 15.25
        add(&keys, "ArrowLeft", "◀", x: &x, y: mainY + 4.0)
        add(&keys, "ArrowDown", "▼", x: &x, y: mainY + 4.0)
        add(&keys, "ArrowRight", "▶", x: &x, y: mainY + 4.0)

        return keys
    }

    static let tkl87: KeyboardLayoutDefinition = KeyboardLayoutDefinition(
        id: .tkl87,
        name: "80% 标准 TKL 87 键",
        shortName: "80% 87键",
        description: "无小键盘标准 87 键布局，保留完整功能区与方向键簇",
        totalWidthUnits: 18.25,
        totalHeightUnits: 6.2,
        keys: buildTklBaseKeys()
    )

    // MARK: - 5. 98% 紧凑全尺寸 99 键

    static let compact98: KeyboardLayoutDefinition = {
        var keys: [KeyCapSpec] = []
        keys.reserveCapacity(99)

        var x = 0.0
        add(&keys, "Escape", "Esc", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        x = 1.5
        for i in 1...4 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true) }
        x = 5.75
        for i in 5...8 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true) }
        x = 10.0
        for i in 9...12 { add(&keys, "F\(i)", "F\(i)", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true) }

        x = 14.25
        add(&keys, "ForwardDelete", "Del", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        add(&keys, "Home", "Home", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        add(&keys, "End", "End", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        add(&keys, "PageUp", "PgUp", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)
        add(&keys, "PageDown", "PgDn", x: &x, y: 0, width: 1.0, height: 0.9, isCompact: true)

        let mainY = 1.15
        let numX = 15.25

        addStandardNumberRow(&keys, y: mainY)
        x = numX
        add(&keys, "NumLock", "Num", x: &x, y: mainY, isCompact: true)
        add(&keys, "NumpadDivide", "/", x: &x, y: mainY)
        add(&keys, "NumpadMultiply", "*", x: &x, y: mainY)
        add(&keys, "NumpadSubtract", "-", x: &x, y: mainY)

        addStandardQwertyRow(&keys, y: mainY + 1.0)
        x = numX
        add(&keys, "Numpad7", "7", x: &x, y: mainY + 1.0)
        add(&keys, "Numpad8", "8", x: &x, y: mainY + 1.0)
        add(&keys, "Numpad9", "9", x: &x, y: mainY + 1.0)
        keys.append(KeyCapSpec("NumpadAdd", label: "+", x: numX + 3.0, y: mainY + 1.0, width: 1.0, height: 2.0))

        addStandardAsdfRow(&keys, y: mainY + 2.0)
        x = numX
        add(&keys, "Numpad4", "4", x: &x, y: mainY + 2.0)
        add(&keys, "Numpad5", "5", x: &x, y: mainY + 2.0)
        add(&keys, "Numpad6", "6", x: &x, y: mainY + 2.0)

        addStandardZxcvRow(&keys, y: mainY + 3.0, rightShiftWidth: 1.75)
        keys.append(KeyCapSpec("ArrowUp", label: "▲", x: 14.0, y: mainY + 3.0, width: 1.0, height: 1.0))
        x = numX
        add(&keys, "Numpad1", "1", x: &x, y: mainY + 3.0)
        add(&keys, "Numpad2", "2", x: &x, y: mainY + 3.0)
        add(&keys, "Numpad3", "3", x: &x, y: mainY + 3.0)
        keys.append(KeyCapSpec("NumpadEnter", label: "↵", x: numX + 3.0, y: mainY + 3.0, width: 1.0, height: 2.0))

        x = 0.0
        add(&keys, "ControlLeft", "⌃", x: &x, y: mainY + 4.0, width: 1.25, alignment: .bottomLeading)
        add(&keys, "OptionLeft", "⌥", x: &x, y: mainY + 4.0, width: 1.25)
        add(&keys, "CommandLeft", "⌘", x: &x, y: mainY + 4.0, width: 1.25)
        add(&keys, "Space", "", x: &x, y: mainY + 4.0, width: 6.25)
        add(&keys, "CommandRight", "⌘", x: &x, y: mainY + 4.0, width: 1.0)
        add(&keys, "Fn", "Fn", x: &x, y: mainY + 4.0, width: 1.0)
        add(&keys, "ControlRight", "⌃", x: &x, y: mainY + 4.0, width: 1.0)
        add(&keys, "ArrowLeft", "◀", x: &x, y: mainY + 4.0, width: 1.0)
        add(&keys, "ArrowDown", "▼", x: &x, y: mainY + 4.0, width: 1.0)
        add(&keys, "ArrowRight", "▶", x: &x, y: mainY + 4.0, width: 1.0)

        keys.append(KeyCapSpec("Numpad0", label: "0", x: numX + 1.0, y: mainY + 4.0, width: 1.0, height: 1.0))
        keys.append(KeyCapSpec("NumpadDecimal", label: ".", x: numX + 2.0, y: mainY + 4.0, width: 1.0, height: 1.0))

        return KeyboardLayoutDefinition(
            id: .compact98,
            name: "98% 紧凑全尺寸 99 键",
            shortName: "98% 99键",
            description: "980 配列机械键盘与 15.6\"–16\" 带数字小键盘大屏笔记本",
            totalWidthUnits: 19.25,
            totalHeightUnits: 6.15,
            keys: keys
        )
    }()

    // MARK: - 6. 100% 标准全尺寸 104 键

    static let fullSize104: KeyboardLayoutDefinition = {
        var keys = buildTklBaseKeys()
        let mainY = 1.2
        let numX = 18.5

        var x = numX
        add(&keys, "NumLock", "Num", x: &x, y: mainY, isCompact: true)
        add(&keys, "NumpadDivide", "/", x: &x, y: mainY)
        add(&keys, "NumpadMultiply", "*", x: &x, y: mainY)
        add(&keys, "NumpadSubtract", "-", x: &x, y: mainY)

        x = numX
        add(&keys, "Numpad7", "7", x: &x, y: mainY + 1.0)
        add(&keys, "Numpad8", "8", x: &x, y: mainY + 1.0)
        add(&keys, "Numpad9", "9", x: &x, y: mainY + 1.0)
        keys.append(KeyCapSpec("NumpadAdd", label: "+", x: numX + 3.0, y: mainY + 1.0, width: 1.0, height: 2.0))

        x = numX
        add(&keys, "Numpad4", "4", x: &x, y: mainY + 2.0)
        add(&keys, "Numpad5", "5", x: &x, y: mainY + 2.0)
        add(&keys, "Numpad6", "6", x: &x, y: mainY + 2.0)

        x = numX
        add(&keys, "Numpad1", "1", x: &x, y: mainY + 3.0)
        add(&keys, "Numpad2", "2", x: &x, y: mainY + 3.0)
        add(&keys, "Numpad3", "3", x: &x, y: mainY + 3.0)
        keys.append(KeyCapSpec("NumpadEnter", label: "↵", x: numX + 3.0, y: mainY + 3.0, width: 1.0, height: 2.0))

        keys.append(KeyCapSpec("Numpad0", label: "0", x: numX, y: mainY + 4.0, width: 2.0, height: 1.0))
        keys.append(KeyCapSpec("NumpadDecimal", label: ".", x: numX + 2.0, y: mainY + 4.0, width: 1.0, height: 1.0))

        return KeyboardLayoutDefinition(
            id: .fullSize104,
            name: "100% 标准全尺寸 104 键",
            shortName: "100% 104键",
            description: "标准全尺寸外接键盘 / 带数字小键盘妙控键盘",
            totalWidthUnits: 22.5,
            totalHeightUnits: 6.2,
            keys: keys
        )
    }()
}

// MARK: - 兼容旧版行式引用（保持既有测试与调用平滑兼容）

enum KeyRowItem: Identifiable, Hashable, Sendable {
    case single(KeyCapSpec)
    case stackedArrows(top: KeyCapSpec, bottom: KeyCapSpec)

    var id: String {
        switch self {
        case .single(let spec): return spec.id
        case .stackedArrows(let top, let bottom): return "\(top.id)_\(bottom.id)"
        }
    }

    var widthUnits: Double {
        switch self {
        case .single(let spec): return spec.widthUnits
        case .stackedArrows(let top, _): return top.widthUnits
        }
    }
}

struct KeyboardRow: Identifiable, Sendable {
    let id: Int
    let heightScale: Double
    let items: [KeyRowItem]
}

enum MacBookKeyboardLayout {
    static let totalWidthUnits: Double = KeyboardLayoutCatalog.macBook78.totalWidthUnits

    static let rows: [KeyboardRow] = {
        let keys = KeyboardLayoutCatalog.macBook78.keys
        let rowYs: [(Int, Double, Double)] = [
            (0, 0.0, 0.68),
            (1, 0.68, 1.0),
            (2, 1.68, 1.0),
            (3, 2.68, 1.0),
            (4, 3.68, 1.0),
            (5, 4.68, 1.0)
        ]

        return rowYs.map { rowId, yVal, scale in
            if rowId < 5 {
                let items = keys
                    .filter { abs($0.y - yVal) < 0.01 }
                    .sorted { $0.x < $1.x }
                    .map { KeyRowItem.single($0) }
                return KeyboardRow(id: rowId, heightScale: scale, items: items)
            } else {
                let rowKeys = keys.filter { $0.y >= 4.67 }.sorted { $0.x < $1.x }
                var items: [KeyRowItem] = []
                var arrowUp: KeyCapSpec?
                var arrowDown: KeyCapSpec?
                for k in rowKeys {
                    if k.keyCode == "ArrowUp" {
                        arrowUp = k
                    } else if k.keyCode == "ArrowDown" {
                        arrowDown = k
                        if let up = arrowUp, let down = arrowDown {
                            items.append(.stackedArrows(top: up, bottom: down))
                        }
                    } else {
                        items.append(.single(k))
                    }
                }
                return KeyboardRow(id: rowId, heightScale: scale, items: items)
            }
        }
    }()
}
