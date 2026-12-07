import Foundation
import CoreGraphics

/// 事件类别
enum InputCategory: String, Codable, Sendable {
    case keyboard
    case mouse
}

/// 统一的键鼠事件标识（只标识物理键位或鼠标动作，绝不记录输入文本或顺序）
enum EventKey {
    // MARK: - 鼠标事件标识
    static let leftClick = "MouseLeft"
    static let rightClick = "MouseRight"
    static let middleClick = "MouseMiddle"
    static let otherClick = "MouseOther"
    static let scroll = "MouseScroll"

    static let mouseKeys: Set<String> = [
        leftClick, rightClick, middleClick, otherClick, scroll
    ]

    static func isMouseKey(_ keyCode: String) -> Bool {
        mouseKeys.contains(keyCode)
    }

    static func category(for keyCode: String) -> InputCategory {
        isMouseKey(keyCode) ? .mouse : .keyboard
    }

    /// 鼠标事件的可读中文名称
    static func displayName(for keyCode: String) -> String {
        switch keyCode {
        case leftClick: return "鼠标左键"
        case rightClick: return "鼠标右键"
        case middleClick: return "鼠标中键"
        case otherClick: return "鼠标侧键"
        case scroll: return "滚轮 / 滚动"
        default:
            return keyboardDisplayNames[keyCode] ?? keyCode
        }
    }

    /// 将 macOS 硬件虚拟键码 (CGKeyCode / kVK_*) 映射为跨会话稳定的标准 key_code 字符串
    static func from(cgKeyCode: UInt16) -> String {
        if let mapped = cgKeyCodeMap[cgKeyCode] {
            return mapped
        }
        return "KeyCode_\(cgKeyCode)"
    }

    /// 修饰键对应的 CGEventFlags 掩码，用于通过 flagsChanged 准确识别“按下”瞬间
    static func modifierFlagMask(for cgKeyCode: UInt16) -> CGEventFlags? {
        switch cgKeyCode {
        case 56, 60: return .maskShift          // Left / Right Shift
        case 59, 62: return .maskControl        // Left / Right Control
        case 58, 61: return .maskAlternate      // Left / Right Option
        case 55, 54: return .maskCommand        // Left / Right Command
        case 57:     return .maskAlphaShift     // Caps Lock
        case 63:     return .maskSecondaryFn    // Fn / Globe
        default:     return nil
        }
    }

    // MARK: - macOS ANSI 硬件键码映射表 (Carbon HIToolbox Events.h)
    private static let cgKeyCodeMap: [UInt16: String] = [
        // 字母区
        0: "KeyA", 11: "KeyB", 8: "KeyC", 2: "KeyD", 14: "KeyE",
        3: "KeyF", 5: "KeyG", 4: "KeyH", 34: "KeyI", 38: "KeyJ",
        40: "KeyK", 37: "KeyL", 46: "KeyM", 45: "KeyN", 31: "KeyO",
        35: "KeyP", 12: "KeyQ", 15: "KeyR", 1: "KeyS", 17: "KeyT",
        32: "KeyU", 9: "KeyV", 13: "KeyW", 7: "KeyX", 16: "KeyY",
        6: "KeyZ",

        // 数字行
        50: "Backquote",
        18: "Digit1", 19: "Digit2", 20: "Digit3", 21: "Digit4", 23: "Digit5",
        22: "Digit6", 26: "Digit7", 28: "Digit8", 25: "Digit9", 29: "Digit0",
        27: "Minus", 24: "Equal", 51: "Backspace",

        // 符号与控制键
        48: "Tab", 33: "BracketLeft", 30: "BracketRight", 42: "Backslash",
        57: "CapsLock", 41: "Semicolon", 39: "Quote", 36: "Enter",
        43: "Comma", 47: "Period", 44: "Slash",
        49: "Space", 53: "Escape", 117: "ForwardDelete",

        // 修饰键
        56: "ShiftLeft", 60: "ShiftRight",
        59: "ControlLeft", 62: "ControlRight",
        58: "OptionLeft", 61: "OptionRight",
        55: "CommandLeft", 54: "CommandRight",
        63: "Fn",

        // 方向键
        123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp",

        // 功能键 F1 - F12
        122: "F1", 120: "F2", 99: "F3", 118: "F4",
        96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",

        // 常见外接键盘扩展键
        115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
        76: "NumpadEnter", 65: "NumpadDecimal", 67: "NumpadMultiply",
        69: "NumpadAdd", 71: "NumpadClear", 75: "NumpadDivide",
        78: "NumpadSubtract", 81: "NumpadEqual",
        82: "Numpad0", 83: "Numpad1", 84: "Numpad2", 85: "Numpad3",
        86: "Numpad4", 87: "Numpad5", 88: "Numpad6", 89: "Numpad7",
        91: "Numpad8", 92: "Numpad9"
    ]

    private static let keyboardDisplayNames: [String: String] = [
        "KeyA": "A", "KeyB": "B", "KeyC": "C", "KeyD": "D", "KeyE": "E",
        "KeyF": "F", "KeyG": "G", "KeyH": "H", "KeyI": "I", "KeyJ": "J",
        "KeyK": "K", "KeyL": "L", "KeyM": "M", "KeyN": "N", "KeyO": "O",
        "KeyP": "P", "KeyQ": "Q", "KeyR": "R", "KeyS": "S", "KeyT": "T",
        "KeyU": "U", "KeyV": "V", "KeyW": "W", "KeyX": "X", "KeyY": "Y",
        "KeyZ": "Z",
        "Backquote": "` ~",
        "Digit1": "1", "Digit2": "2", "Digit3": "3", "Digit4": "4", "Digit5": "5",
        "Digit6": "6", "Digit7": "7", "Digit8": "8", "Digit9": "9", "Digit0": "0",
        "Minus": "- _", "Equal": "= +",
        "Backspace": "Delete (退格)",
        "ForwardDelete": "Del (前删)",
        "Tab": "Tab ⇥",
        "BracketLeft": "[ {", "BracketRight": "] }", "Backslash": "\\ |",
        "CapsLock": "Caps Lock ⇪",
        "Semicolon": "; :", "Quote": "' \"",
        "Enter": "Return ↩",
        "Comma": ", <", "Period": ". >", "Slash": "/ ?",
        "Space": "Space (空格)",
        "Escape": "Esc",
        "ShiftLeft": "左 Shift ⇧", "ShiftRight": "右 Shift ⇧",
        "ControlLeft": "Control ⌃", "ControlRight": "右 Control ⌃",
        "OptionLeft": "左 Option ⌥", "OptionRight": "右 Option ⌥",
        "CommandLeft": "左 Command ⌘", "CommandRight": "右 Command ⌘",
        "Fn": "Fn / 🌐",
        "ArrowLeft": "← 左方向", "ArrowRight": "→ 右方向",
        "ArrowUp": "↑ 上方向", "ArrowDown": "↓ 下方向",
        "F1": "F1", "F2": "F2", "F3": "F3", "F4": "F4",
        "F5": "F5", "F6": "F6", "F7": "F7", "F8": "F8",
        "F9": "F9", "F10": "F10", "F11": "F11", "F12": "F12"
    ]
}
