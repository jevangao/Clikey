import Foundation
import CoreGraphics

/// 事件类别
enum InputCategory: String, Codable, Sendable {
    case keyboard
    case mouse
}

/// 统一的键鼠事件标识（只标识物理键位或鼠标动作，绝不记录输入文本或顺序）
/// 标准 key_code 命名与 Windows 版 100% 一致，支持跨平台数据库与同步快照无缝互通。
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

    /// 跨平台等价键位映射（使 macOS 的 Option/Command 与 Windows 的 Alt/Win 在切换配列或跨设备整合时无缝联动）
    static func crossPlatformAlias(for keyCode: String) -> String? {
        switch keyCode {
        case "OptionLeft":   return "AltLeft"
        case "AltLeft":      return "OptionLeft"
        case "OptionRight":  return "AltRight"
        case "AltRight":     return "OptionRight"
        case "CommandLeft":  return "MetaLeft"
        case "MetaLeft":     return "CommandLeft"
        case "CommandRight": return "MetaRight"
        case "MetaRight":    return "CommandRight"
        default:             return nil
        }
    }

    /// 获取某键位（含跨平台等价别名）在统计表中的有效总次数
    static func effectiveCount(in keyCounts: [String: Int], for keyCode: String) -> Int {
        let primary = keyCounts[keyCode] ?? 0
        if let alias = crossPlatformAlias(for: keyCode), let secondary = keyCounts[alias] {
            return primary + secondary
        }
        return primary
    }

    /// 鼠标与键盘事件的可读中文名称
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

        // 功能键 F1 - F19
        122: "F1", 120: "F2", 99: "F3", 118: "F4",
        96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16",
        64: "F17", 79: "F18", 80: "F19",

        // 常见外接键盘扩展键
        114: "Insert",
        115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
        76: "NumpadEnter", 65: "NumpadDecimal", 67: "NumpadMultiply",
        69: "NumpadAdd", 71: "NumLock", 75: "NumpadDivide",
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
        "Insert": "Insert",
        "Tab": "Tab ⇥",
        "BracketLeft": "[ {", "BracketRight": "] }", "Backslash": "\\ |",
        "CapsLock": "Caps Lock ⇪",
        "Semicolon": "; :", "Quote": "' \"",
        "Enter": "Return ↩",
        "Comma": ", <", "Period": ". >", "Slash": "/ ?",
        "Space": "Space (空格)",
        "Escape": "Esc",
        "ShiftLeft": "左 Shift ⇧", "ShiftRight": "右 Shift ⇧",
        "ControlLeft": "左 Control ⌃", "ControlRight": "右 Control ⌃",
        "OptionLeft": "左 Option ⌥", "OptionRight": "右 Option ⌥",
        "CommandLeft": "左 Command ⌘", "CommandRight": "右 Command ⌘",
        "AltLeft": "左 Alt (Windows)", "AltRight": "右 Alt (Windows)",
        "MetaLeft": "左 Win (Windows)", "MetaRight": "右 Win (Windows)",
        "ContextMenu": "菜单键",
        "Fn": "Fn / 🌐",
        "PrintScreen": "PrtSc",
        "ScrollLock": "ScrLk",
        "Pause": "Pause",
        "Home": "Home", "End": "End", "PageUp": "PgUp", "PageDown": "PgDn",
        "ArrowLeft": "← 左方向", "ArrowRight": "→ 右方向",
        "ArrowUp": "↑ 上方向", "ArrowDown": "↓ 下方向",
        "F1": "F1", "F2": "F2", "F3": "F3", "F4": "F4",
        "F5": "F5", "F6": "F6", "F7": "F7", "F8": "F8",
        "F9": "F9", "F10": "F10", "F11": "F11", "F12": "F12",
        "F13": "F13", "F14": "F14", "F15": "F15", "F16": "F16",
        "F17": "F17", "F18": "F18", "F19": "F19",
        "NumLock": "Num Lock / Clear",
        "NumpadClear": "小键盘 Clear",
        "NumpadDivide": "小键盘 /",
        "NumpadMultiply": "小键盘 *",
        "NumpadSubtract": "小键盘 -",
        "NumpadAdd": "小键盘 +",
        "NumpadEnter": "小键盘 Enter",
        "NumpadEqual": "小键盘 =",
        "NumpadDecimal": "小键盘 .",
        "Numpad0": "小键盘 0", "Numpad1": "小键盘 1", "Numpad2": "小键盘 2",
        "Numpad3": "小键盘 3", "Numpad4": "小键盘 4", "Numpad5": "小键盘 5",
        "Numpad6": "小键盘 6", "Numpad7": "小键盘 7", "Numpad8": "小键盘 8",
        "Numpad9": "小键盘 9"
    ]
}
