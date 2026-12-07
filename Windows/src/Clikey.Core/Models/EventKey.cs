namespace Clikey.Core.Models;

/// <summary>
/// 事件类别（与 macOS 版保持一致）
/// </summary>
public enum InputCategory
{
    Keyboard,
    Mouse
}

/// <summary>
/// 统一的键鼠事件标识（仅记录物理键位或鼠标动作，绝不记录输入文本或顺序）。
/// 标准 key_code 命名与 macOS 版保持一致，以便跨平台 SQLite 数据库与导出文件互通。
/// </summary>
public static class EventKey
{
    // 鼠标事件标识（与 macOS 版完全一致）
    public const string LeftClick = "MouseLeft";
    public const string RightClick = "MouseRight";
    public const string MiddleClick = "MouseMiddle";
    public const string OtherClick = "MouseOther";
    public const string Scroll = "MouseScroll";

    public static readonly IReadOnlySet<string> MouseKeys = new HashSet<string>(StringComparer.Ordinal)
    {
        LeftClick, RightClick, MiddleClick, OtherClick, Scroll
    };

    public static bool IsMouseKey(string keyCode) => MouseKeys.Contains(keyCode);

    public static InputCategory CategoryFor(string keyCode) =>
        IsMouseKey(keyCode) ? InputCategory.Mouse : InputCategory.Keyboard;

    public static string CategoryRawValue(string keyCode) =>
        IsMouseKey(keyCode) ? "mouse" : "keyboard";

    /// <summary>
    /// 跨平台等价键位映射（使 Windows 的 Alt/Win 与 macOS 的 Option/Command 在切换布局或读取跨平台数据库时无缝联动）
    /// </summary>
    public static string? CrossPlatformAlias(string keyCode) => keyCode switch
    {
        "AltLeft" => "OptionLeft",
        "OptionLeft" => "AltLeft",
        "AltRight" => "OptionRight",
        "OptionRight" => "AltRight",
        "MetaLeft" => "CommandLeft",
        "CommandLeft" => "MetaLeft",
        "MetaRight" => "CommandRight",
        "CommandRight" => "MetaRight",
        _ => null
    };

    /// <summary>
    /// 获取某键位（含跨平台等价别名）在统计表中的总次数
    /// </summary>
    public static int GetEffectiveCount(IReadOnlyDictionary<string, int> keyCounts, string keyCode)
    {
        keyCounts.TryGetValue(keyCode, out var primary);
        var alias = CrossPlatformAlias(keyCode);
        if (alias is not null && keyCounts.TryGetValue(alias, out var secondary))
        {
            return primary + secondary;
        }
        return primary;
    }

    /// <summary>
    /// 将 Windows Raw Input 硬件键码 (VKey + MakeCode + E0/E1 标志) 映射为稳定的跨平台 key_code。
    /// 返回 null 表示系统合成前缀（如 PrintScreen/Pause 的 0xFF 伪键码），应忽略。
    /// </summary>
    public static string? FromWindowsRawKey(ushort vKey, ushort makeCode, bool isE0, bool isE1)
    {
        // Windows 在 Pause / PrintScreen 等扩展序列前会发送 VKey == 0xFF 的伪事件，需忽略
        if (vKey == 0xFF)
        {
            return null;
        }

        // Pause 键特殊序列 (E1 1D 45)
        if (isE1 && makeCode == 0x1D)
        {
            return "Pause";
        }

        // 精确区分左右修饰键
        switch (vKey)
        {
            case 0x10: // VK_SHIFT
                return makeCode == 0x36 ? "ShiftRight" : "ShiftLeft";
            case 0xA0: // VK_LSHIFT
                return "ShiftLeft";
            case 0xA1: // VK_RSHIFT
                return "ShiftRight";

            case 0x11: // VK_CONTROL
                return isE0 ? "ControlRight" : "ControlLeft";
            case 0xA2: // VK_LCONTROL
                return "ControlLeft";
            case 0xA3: // VK_RCONTROL
                return "ControlRight";

            case 0x12: // VK_MENU (Alt)
                return isE0 ? "AltRight" : "AltLeft";
            case 0xA4: // VK_LMENU
                return "AltLeft";
            case 0xA5: // VK_RMENU
                return "AltRight";

            case 0x0D: // VK_RETURN
                return isE0 ? "NumpadEnter" : "Enter";

            // 区分独立导航区与小键盘（NumLock 关闭时小键盘发送同款 VKey 但不含 E0）
            case 0x2D: // VK_INSERT
                return isE0 ? "Insert" : "Numpad0";
            case 0x2E: // VK_DELETE
                return isE0 ? "ForwardDelete" : "NumpadDecimal";
            case 0x24: // VK_HOME
                return isE0 ? "Home" : "Numpad7";
            case 0x23: // VK_END
                return isE0 ? "End" : "Numpad1";
            case 0x21: // VK_PRIOR (PageUp)
                return isE0 ? "PageUp" : "Numpad9";
            case 0x22: // VK_NEXT (PageDown)
                return isE0 ? "PageDown" : "Numpad3";
            case 0x25: // VK_LEFT
                return isE0 ? "ArrowLeft" : "Numpad4";
            case 0x26: // VK_UP
                return isE0 ? "ArrowUp" : "Numpad8";
            case 0x27: // VK_RIGHT
                return isE0 ? "ArrowRight" : "Numpad6";
            case 0x28: // VK_DOWN
                return isE0 ? "ArrowDown" : "Numpad2";
            case 0x0C: // VK_CLEAR (NumLock off + Numpad 5)
                return "Numpad5";
        }

        if (WindowsVKeyMap.TryGetValue(vKey, out var mapped))
        {
            return mapped;
        }

        return $"KeyCode_{vKey:X2}";
    }

    public static string DisplayName(string keyCode) => keyCode switch
    {
        LeftClick => "鼠标左键",
        RightClick => "鼠标右键",
        MiddleClick => "鼠标中键",
        OtherClick => "鼠标侧键",
        Scroll => "滚轮 / 滚动",
        _ => KeyboardDisplayNames.TryGetValue(keyCode, out var name) ? name : keyCode
    };

    private static readonly Dictionary<ushort, string> WindowsVKeyMap = new()
    {
        // 字母区 A-Z (0x41 - 0x5A)
        [0x41] = "KeyA", [0x42] = "KeyB", [0x43] = "KeyC", [0x44] = "KeyD", [0x45] = "KeyE",
        [0x46] = "KeyF", [0x47] = "KeyG", [0x48] = "KeyH", [0x49] = "KeyI", [0x4A] = "KeyJ",
        [0x4B] = "KeyK", [0x4C] = "KeyL", [0x4D] = "KeyM", [0x4E] = "KeyN", [0x4F] = "KeyO",
        [0x50] = "KeyP", [0x51] = "KeyQ", [0x52] = "KeyR", [0x53] = "KeyS", [0x54] = "KeyT",
        [0x55] = "KeyU", [0x56] = "KeyV", [0x57] = "KeyW", [0x58] = "KeyX", [0x59] = "KeyY",
        [0x5A] = "KeyZ",

        // 数字行 0-9 (0x30 - 0x39)
        [0xC0] = "Backquote",
        [0x31] = "Digit1", [0x32] = "Digit2", [0x33] = "Digit3", [0x34] = "Digit4", [0x35] = "Digit5",
        [0x36] = "Digit6", [0x37] = "Digit7", [0x38] = "Digit8", [0x39] = "Digit9", [0x30] = "Digit0",
        [0xBD] = "Minus", [0xBB] = "Equal", [0x08] = "Backspace",

        // 符号与控制键
        [0x09] = "Tab", [0xDB] = "BracketLeft", [0xDD] = "BracketRight", [0xDC] = "Backslash",
        [0x14] = "CapsLock", [0xBA] = "Semicolon", [0xDE] = "Quote",
        [0xBC] = "Comma", [0xBE] = "Period", [0xBF] = "Slash",
        [0x20] = "Space", [0x1B] = "Escape",

        // Windows 键与菜单键
        [0x5B] = "MetaLeft", [0x5C] = "MetaRight", [0x5D] = "ContextMenu",

        // 系统控制键
        [0x2C] = "PrintScreen", [0x91] = "ScrollLock", [0x13] = "Pause", [0x90] = "NumLock",

        // 功能键 F1 - F12
        [0x70] = "F1", [0x71] = "F2", [0x72] = "F3", [0x73] = "F4",
        [0x74] = "F5", [0x75] = "F6", [0x76] = "F7", [0x77] = "F8",
        [0x78] = "F9", [0x79] = "F10", [0x7A] = "F11", [0x7B] = "F12",

        // 小键盘
        [0x60] = "Numpad0", [0x61] = "Numpad1", [0x62] = "Numpad2", [0x63] = "Numpad3",
        [0x64] = "Numpad4", [0x65] = "Numpad5", [0x66] = "Numpad6", [0x67] = "Numpad7",
        [0x68] = "Numpad8", [0x69] = "Numpad9",
        [0x6A] = "NumpadMultiply", [0x6B] = "NumpadAdd", [0x6D] = "NumpadSubtract",
        [0x6E] = "NumpadDecimal", [0x6F] = "NumpadDivide"
    };

    private static readonly Dictionary<string, string> KeyboardDisplayNames = new(StringComparer.Ordinal)
    {
        ["KeyA"] = "A", ["KeyB"] = "B", ["KeyC"] = "C", ["KeyD"] = "D", ["KeyE"] = "E",
        ["KeyF"] = "F", ["KeyG"] = "G", ["KeyH"] = "H", ["KeyI"] = "I", ["KeyJ"] = "J",
        ["KeyK"] = "K", ["KeyL"] = "L", ["KeyM"] = "M", ["KeyN"] = "N", ["KeyO"] = "O",
        ["KeyP"] = "P", ["KeyQ"] = "Q", ["KeyR"] = "R", ["KeyS"] = "S", ["KeyT"] = "T",
        ["KeyU"] = "U", ["KeyV"] = "V", ["KeyW"] = "W", ["KeyX"] = "X", ["KeyY"] = "Y",
        ["KeyZ"] = "Z",
        ["Backquote"] = "` ~",
        ["Digit1"] = "1", ["Digit2"] = "2", ["Digit3"] = "3", ["Digit4"] = "4", ["Digit5"] = "5",
        ["Digit6"] = "6", ["Digit7"] = "7", ["Digit8"] = "8", ["Digit9"] = "9", ["Digit0"] = "0",
        ["Minus"] = "- _", ["Equal"] = "= +",
        ["Backspace"] = "Backspace (退格)",
        ["ForwardDelete"] = "Delete (前删)",
        ["Insert"] = "Insert",
        ["Tab"] = "Tab",
        ["BracketLeft"] = "[ {", ["BracketRight"] = "] }", ["Backslash"] = "\\ |",
        ["CapsLock"] = "Caps Lock",
        ["Semicolon"] = "; :", ["Quote"] = "' \"",
        ["Enter"] = "Enter (回车)",
        ["Comma"] = ", <", ["Period"] = ". >", ["Slash"] = "/ ?",
        ["Space"] = "Space (空格)",
        ["Escape"] = "Esc",
        ["ShiftLeft"] = "左 Shift", ["ShiftRight"] = "右 Shift",
        ["ControlLeft"] = "左 Ctrl", ["ControlRight"] = "右 Ctrl",
        ["AltLeft"] = "左 Alt", ["AltRight"] = "右 Alt",
        ["MetaLeft"] = "左 Win", ["MetaRight"] = "右 Win",
        ["OptionLeft"] = "左 Option", ["OptionRight"] = "右 Option",
        ["CommandLeft"] = "左 Command", ["CommandRight"] = "右 Command",
        ["ContextMenu"] = "菜单键",
        ["Fn"] = "Fn",
        ["PrintScreen"] = "PrtSc",
        ["ScrollLock"] = "ScrLk",
        ["Pause"] = "Pause",
        ["Home"] = "Home", ["End"] = "End", ["PageUp"] = "PgUp", ["PageDown"] = "PgDn",
        ["ArrowLeft"] = "← 左方向", ["ArrowRight"] = "→ 右方向",
        ["ArrowUp"] = "↑ 上方向", ["ArrowDown"] = "↓ 下方向",
        ["F1"] = "F1", ["F2"] = "F2", ["F3"] = "F3", ["F4"] = "F4",
        ["F5"] = "F5", ["F6"] = "F6", ["F7"] = "F7", ["F8"] = "F8",
        ["F9"] = "F9", ["F10"] = "F10", ["F11"] = "F11", ["F12"] = "F12",
        ["NumLock"] = "Num Lock",
        ["NumpadDivide"] = "小键盘 /",
        ["NumpadMultiply"] = "小键盘 *",
        ["NumpadSubtract"] = "小键盘 -",
        ["NumpadAdd"] = "小键盘 +",
        ["NumpadEnter"] = "小键盘 Enter",
        ["NumpadDecimal"] = "小键盘 .",
        ["Numpad0"] = "小键盘 0", ["Numpad1"] = "小键盘 1", ["Numpad2"] = "小键盘 2",
        ["Numpad3"] = "小键盘 3", ["Numpad4"] = "小键盘 4", ["Numpad5"] = "小键盘 5",
        ["Numpad6"] = "小键盘 6", ["Numpad7"] = "小键盘 7", ["Numpad8"] = "小键盘 8",
        ["Numpad9"] = "小键盘 9"
    };
}
