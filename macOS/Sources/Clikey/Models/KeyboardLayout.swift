import Foundation

/// 单个键帽的布局定义
struct KeyCapSpec: Identifiable, Hashable, Sendable {
    let id: String
    /// 对应统计表中的 key_code
    let keyCode: String
    /// 主显示标签
    let label: String
    /// 副显示标签（如数字键上方的符号，或修饰键图标）
    let subLabel: String?
    /// 相对标准键帽 (1.0U) 的宽度倍数
    let widthUnits: Double
    /// 对齐样式
    let alignment: KeyLabelAlignment

    init(
        _ keyCode: String,
        label: String,
        subLabel: String? = nil,
        width: Double = 1.0,
        alignment: KeyLabelAlignment = .center
    ) {
        self.id = keyCode
        self.keyCode = keyCode
        self.label = label
        self.subLabel = subLabel
        self.widthUnits = width
        self.alignment = alignment
    }
}

enum KeyLabelAlignment: Hashable, Sendable {
    case center
    case bottomLeading
    case bottomTrailing
}

/// 键盘行中的元素：普通全高键帽，或上下叠放的半高方向键组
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

/// MacBook ANSI 78 键实体键盘布局（每行总宽精确为 14.5 U）
enum MacBookKeyboardLayout {
    static let totalWidthUnits: Double = 14.5

    static let rows: [KeyboardRow] = [
        // Row 0: 功能键区 (1.5 + 12*1.0 + 1.0 = 14.5)
        KeyboardRow(id: 0, heightScale: 0.68, items: [
            .single(KeyCapSpec("Escape", label: "esc", width: 1.5, alignment: .bottomLeading)),
            .single(KeyCapSpec("F1", label: "F1")),
            .single(KeyCapSpec("F2", label: "F2")),
            .single(KeyCapSpec("F3", label: "F3")),
            .single(KeyCapSpec("F4", label: "F4")),
            .single(KeyCapSpec("F5", label: "F5")),
            .single(KeyCapSpec("F6", label: "F6")),
            .single(KeyCapSpec("F7", label: "F7")),
            .single(KeyCapSpec("F8", label: "F8")),
            .single(KeyCapSpec("F9", label: "F9")),
            .single(KeyCapSpec("F10", label: "F10")),
            .single(KeyCapSpec("F11", label: "F11")),
            .single(KeyCapSpec("F12", label: "F12")),
            .single(KeyCapSpec("ForwardDelete", label: "del"))
        ]),

        // Row 1: 数字行 (1 + 10 + 1 + 1 + 1.5 = 14.5)
        KeyboardRow(id: 1, heightScale: 1.0, items: [
            .single(KeyCapSpec("Backquote", label: "`", subLabel: "~")),
            .single(KeyCapSpec("Digit1", label: "1", subLabel: "!")),
            .single(KeyCapSpec("Digit2", label: "2", subLabel: "@")),
            .single(KeyCapSpec("Digit3", label: "3", subLabel: "#")),
            .single(KeyCapSpec("Digit4", label: "4", subLabel: "$")),
            .single(KeyCapSpec("Digit5", label: "5", subLabel: "%")),
            .single(KeyCapSpec("Digit6", label: "6", subLabel: "^")),
            .single(KeyCapSpec("Digit7", label: "7", subLabel: "&")),
            .single(KeyCapSpec("Digit8", label: "8", subLabel: "*")),
            .single(KeyCapSpec("Digit9", label: "9", subLabel: "(")),
            .single(KeyCapSpec("Digit0", label: "0", subLabel: ")")),
            .single(KeyCapSpec("Minus", label: "-", subLabel: "_")),
            .single(KeyCapSpec("Equal", label: "=", subLabel: "+")),
            .single(KeyCapSpec("Backspace", label: "delete", width: 1.5, alignment: .bottomTrailing))
        ]),

        // Row 2: QWERTY 行 (1.5 + 10 + 1 + 1 + 1 = 14.5)
        KeyboardRow(id: 2, heightScale: 1.0, items: [
            .single(KeyCapSpec("Tab", label: "tab", width: 1.5, alignment: .bottomLeading)),
            .single(KeyCapSpec("KeyQ", label: "Q")),
            .single(KeyCapSpec("KeyW", label: "W")),
            .single(KeyCapSpec("KeyE", label: "E")),
            .single(KeyCapSpec("KeyR", label: "R")),
            .single(KeyCapSpec("KeyT", label: "T")),
            .single(KeyCapSpec("KeyY", label: "Y")),
            .single(KeyCapSpec("KeyU", label: "U")),
            .single(KeyCapSpec("KeyI", label: "I")),
            .single(KeyCapSpec("KeyO", label: "O")),
            .single(KeyCapSpec("KeyP", label: "P")),
            .single(KeyCapSpec("BracketLeft", label: "[", subLabel: "{")),
            .single(KeyCapSpec("BracketRight", label: "]", subLabel: "}")),
            .single(KeyCapSpec("Backslash", label: "\\", subLabel: "|"))
        ]),

        // Row 3: ASDF 行 (1.75 + 9 + 1 + 1 + 1.75 = 14.5)
        KeyboardRow(id: 3, heightScale: 1.0, items: [
            .single(KeyCapSpec("CapsLock", label: "caps", width: 1.75, alignment: .bottomLeading)),
            .single(KeyCapSpec("KeyA", label: "A")),
            .single(KeyCapSpec("KeyS", label: "S")),
            .single(KeyCapSpec("KeyD", label: "D")),
            .single(KeyCapSpec("KeyF", label: "F")),
            .single(KeyCapSpec("KeyG", label: "G")),
            .single(KeyCapSpec("KeyH", label: "H")),
            .single(KeyCapSpec("KeyJ", label: "J")),
            .single(KeyCapSpec("KeyK", label: "K")),
            .single(KeyCapSpec("KeyL", label: "L")),
            .single(KeyCapSpec("Semicolon", label: ";", subLabel: ":")),
            .single(KeyCapSpec("Quote", label: "'", subLabel: "\"")),
            .single(KeyCapSpec("Enter", label: "return", width: 1.75, alignment: .bottomTrailing))
        ]),

        // Row 4: ZXCV 行 (2.25 + 7 + 1 + 1 + 1 + 2.25 = 14.5)
        KeyboardRow(id: 4, heightScale: 1.0, items: [
            .single(KeyCapSpec("ShiftLeft", label: "shift", width: 2.25, alignment: .bottomLeading)),
            .single(KeyCapSpec("KeyZ", label: "Z")),
            .single(KeyCapSpec("KeyX", label: "X")),
            .single(KeyCapSpec("KeyC", label: "C")),
            .single(KeyCapSpec("KeyV", label: "V")),
            .single(KeyCapSpec("KeyB", label: "B")),
            .single(KeyCapSpec("KeyN", label: "N")),
            .single(KeyCapSpec("KeyM", label: "M")),
            .single(KeyCapSpec("Comma", label: ",", subLabel: "<")),
            .single(KeyCapSpec("Period", label: ".", subLabel: ">")),
            .single(KeyCapSpec("Slash", label: "/", subLabel: "?")),
            .single(KeyCapSpec("ShiftRight", label: "shift", width: 2.25, alignment: .bottomTrailing))
        ]),

        // Row 5: 底行 (1 + 1 + 1 + 1.25 + 5.0 + 1.25 + 1 + 1 + 1 + 1 = 14.5)
        KeyboardRow(id: 5, heightScale: 1.0, items: [
            .single(KeyCapSpec("Fn", label: "fn", alignment: .bottomLeading)),
            .single(KeyCapSpec("ControlLeft", label: "⌃")),
            .single(KeyCapSpec("OptionLeft", label: "⌥")),
            .single(KeyCapSpec("CommandLeft", label: "⌘", width: 1.25)),
            .single(KeyCapSpec("Space", label: "", width: 5.0)),
            .single(KeyCapSpec("CommandRight", label: "⌘", width: 1.25)),
            .single(KeyCapSpec("OptionRight", label: "⌥")),
            .single(KeyCapSpec("ArrowLeft", label: "◀")),
            .stackedArrows(
                top: KeyCapSpec("ArrowUp", label: "▲"),
                bottom: KeyCapSpec("ArrowDown", label: "▼")
            ),
            .single(KeyCapSpec("ArrowRight", label: "▶"))
        ])
    ]
}
