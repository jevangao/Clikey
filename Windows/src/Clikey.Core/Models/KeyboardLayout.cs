namespace Clikey.Core.Models;

public enum KeyLabelAlignment
{
    Center,
    BottomLeading,
    BottomTrailing
}

/// <summary>
/// 单个键帽的精确几何定义（基于标准键帽单位 1U 的绝对网格坐标，支持任意配列与 2U 竖键/半高方向键）
/// </summary>
public sealed record KeyCapSpec(
    string KeyCode,
    string Label,
    double X,
    double Y,
    double Width = 1.0,
    double Height = 1.0,
    string? SubLabel = null,
    KeyLabelAlignment Alignment = KeyLabelAlignment.Center,
    bool IsCompact = false);

/// <summary>
/// 完整物理键盘布局定义
/// </summary>
public sealed record KeyboardLayoutDefinition(
    KeyboardLayoutId Id,
    string Name,
    string ShortName,
    string Description,
    double TotalWidthUnits,
    double TotalHeightUnits,
    IReadOnlyList<KeyCapSpec> Keys)
{
    public int KeyCount => Keys.Count;
}

/// <summary>
/// 覆盖市面主流电脑与机械键盘尺寸的 6 套标准物理配列：
/// - 65% 紧凑 68 键（便携机械键盘）
/// - 75% 轻薄本 / 84 键（13"-14" 主流轻薄笔记本 & 84 键紧凑键盘）
/// - 80% 标准 TKL 87 键（无小键盘主流机械键盘）
/// - 98% 紧凑全尺寸 99 键（15.6"-16" 游戏本/大屏本自带小键盘 & 980 配列）
/// - 100% 标准全尺寸 104 键（台式机标准全键盘）
/// - MacBook 78 键 ANSI（苹果笔记本 / 妙控键盘 / 跨平台对比）
/// </summary>
public static class KeyboardLayoutCatalog
{
    private static readonly IReadOnlyDictionary<KeyboardLayoutId, KeyboardLayoutDefinition> Layouts =
        new Dictionary<KeyboardLayoutId, KeyboardLayoutDefinition>
        {
            [KeyboardLayoutId.Compact68] = BuildCompact68(),
            [KeyboardLayoutId.Laptop75] = BuildLaptop75(),
            [KeyboardLayoutId.Tkl87] = BuildTkl87(),
            [KeyboardLayoutId.Compact98] = BuildCompact98(),
            [KeyboardLayoutId.FullSize104] = BuildFullSize104(),
            [KeyboardLayoutId.MacBook78] = BuildMacBook78()
        };

    public static IReadOnlyList<KeyboardLayoutDefinition> All { get; } =
    [
        Layouts[KeyboardLayoutId.Compact68],
        Layouts[KeyboardLayoutId.Laptop75],
        Layouts[KeyboardLayoutId.Tkl87],
        Layouts[KeyboardLayoutId.Compact98],
        Layouts[KeyboardLayoutId.FullSize104],
        Layouts[KeyboardLayoutId.MacBook78]
    ];

    public static KeyboardLayoutDefinition Get(KeyboardLayoutId id) => Layouts[id];

    // ------------------------------------------------------------------
    // 公共标准 ANSI 主字母区构建辅助
    // ------------------------------------------------------------------

    private static void AddStandardNumberRow(List<KeyCapSpec> keys, double y, string firstKeyCode = "Backquote", string firstLabel = "`", string? firstSub = "~")
    {
        double x = 0;
        Add(keys, firstKeyCode, firstLabel, ref x, y, subLabel: firstSub);
        Add(keys, "Digit1", "1", ref x, y, subLabel: "!");
        Add(keys, "Digit2", "2", ref x, y, subLabel: "@");
        Add(keys, "Digit3", "3", ref x, y, subLabel: "#");
        Add(keys, "Digit4", "4", ref x, y, subLabel: "$");
        Add(keys, "Digit5", "5", ref x, y, subLabel: "%");
        Add(keys, "Digit6", "6", ref x, y, subLabel: "^");
        Add(keys, "Digit7", "7", ref x, y, subLabel: "&");
        Add(keys, "Digit8", "8", ref x, y, subLabel: "*");
        Add(keys, "Digit9", "9", ref x, y, subLabel: "(");
        Add(keys, "Digit0", "0", ref x, y, subLabel: ")");
        Add(keys, "Minus", "-", ref x, y, subLabel: "_");
        Add(keys, "Equal", "=", ref x, y, subLabel: "+");
        Add(keys, "Backspace", "⌫", ref x, y, width: 2.0, alignment: KeyLabelAlignment.BottomTrailing);
    }

    private static void AddStandardQwertyRow(List<KeyCapSpec> keys, double y)
    {
        double x = 0;
        Add(keys, "Tab", "Tab", ref x, y, width: 1.5, alignment: KeyLabelAlignment.BottomLeading);
        foreach (var ch in "QWERTYUIOP")
        {
            Add(keys, $"Key{ch}", ch.ToString(), ref x, y);
        }
        Add(keys, "BracketLeft", "[", ref x, y, subLabel: "{");
        Add(keys, "BracketRight", "]", ref x, y, subLabel: "}");
        Add(keys, "Backslash", "\\", ref x, y, width: 1.5, subLabel: "|");
    }

    private static void AddStandardAsdfRow(List<KeyCapSpec> keys, double y)
    {
        double x = 0;
        Add(keys, "CapsLock", "Caps", ref x, y, width: 1.75, alignment: KeyLabelAlignment.BottomLeading);
        foreach (var ch in "ASDFGHJKL")
        {
            Add(keys, $"Key{ch}", ch.ToString(), ref x, y);
        }
        Add(keys, "Semicolon", ";", ref x, y, subLabel: ":");
        Add(keys, "Quote", "'", ref x, y, subLabel: "\"");
        Add(keys, "Enter", "Enter", ref x, y, width: 2.25, alignment: KeyLabelAlignment.BottomTrailing);
    }

    private static void AddStandardZxcvRow(List<KeyCapSpec> keys, double y, double rightShiftWidth = 2.75)
    {
        double x = 0;
        Add(keys, "ShiftLeft", "Shift", ref x, y, width: 2.25, alignment: KeyLabelAlignment.BottomLeading);
        foreach (var ch in "ZXCVBNM")
        {
            Add(keys, $"Key{ch}", ch.ToString(), ref x, y);
        }
        Add(keys, "Comma", ",", ref x, y, subLabel: "<");
        Add(keys, "Period", ".", ref x, y, subLabel: ">");
        Add(keys, "Slash", "/", ref x, y, subLabel: "?");
        Add(keys, "ShiftRight", "Shift", ref x, y, width: rightShiftWidth, alignment: KeyLabelAlignment.BottomTrailing);
    }

    private static void Add(
        List<KeyCapSpec> keys,
        string keyCode,
        string label,
        ref double x,
        double y,
        double width = 1.0,
        double height = 1.0,
        string? subLabel = null,
        KeyLabelAlignment alignment = KeyLabelAlignment.Center,
        bool isCompact = false)
    {
        keys.Add(new KeyCapSpec(keyCode, label, x, y, width, height, subLabel, alignment, isCompact));
        x += width;
    }

    // ------------------------------------------------------------------
    // 1. 65% 紧凑 68 键（便携机械键盘）
    // ------------------------------------------------------------------

    private static KeyboardLayoutDefinition BuildCompact68()
    {
        var keys = new List<KeyCapSpec>(68);

        // Row 0: Esc + 1..0 + - = + Backspace + Del
        AddStandardNumberRow(keys, y: 0, firstKeyCode: "Escape", firstLabel: "Esc", firstSub: "~");
        keys.Add(new KeyCapSpec("ForwardDelete", "Del", 15.0, 0, 1.0, 1.0));

        // Row 1: Tab .. \ + PgUp
        AddStandardQwertyRow(keys, y: 1);
        keys.Add(new KeyCapSpec("PageUp", "PgUp", 15.0, 1, 1.0, 1.0));

        // Row 2: Caps .. Enter + PgDn
        AddStandardAsdfRow(keys, y: 2);
        keys.Add(new KeyCapSpec("PageDown", "PgDn", 15.0, 2, 1.0, 1.0));

        // Row 3: ShiftLeft .. ShiftRight(1.75) + Up + End
        AddStandardZxcvRow(keys, y: 3, rightShiftWidth: 1.75);
        keys.Add(new KeyCapSpec("ArrowUp", "▲", 14.0, 3, 1.0, 1.0));
        keys.Add(new KeyCapSpec("End", "End", 15.0, 3, 1.0, 1.0));

        // Row 4: Ctrl Win Alt Space(6.25) Alt Fn Ctrl + Left Down Right
        double x = 0;
        Add(keys, "ControlLeft", "Ctrl", ref x, 4, 1.25, alignment: KeyLabelAlignment.BottomLeading);
        Add(keys, "MetaLeft", "Win", ref x, 4, 1.25);
        Add(keys, "AltLeft", "Alt", ref x, 4, 1.25);
        Add(keys, "Space", "", ref x, 4, 6.25);
        Add(keys, "AltRight", "Alt", ref x, 4, 1.0);
        Add(keys, "Fn", "Fn", ref x, 4, 1.0);
        Add(keys, "ControlRight", "Ctrl", ref x, 4, 1.0);
        Add(keys, "ArrowLeft", "◀", ref x, 4, 1.0);
        Add(keys, "ArrowDown", "▼", ref x, 4, 1.0);
        Add(keys, "ArrowRight", "▶", ref x, 4, 1.0);

        return new KeyboardLayoutDefinition(
            KeyboardLayoutId.Compact68,
            "65% 紧凑 68 键",
            "65% 68键",
            "便携 65% 机械键盘（无 F 区与小键盘，带独立方向键）",
            TotalWidthUnits: 16.0,
            TotalHeightUnits: 5.0,
            Keys: keys);
    }

    // ------------------------------------------------------------------
    // 2. 75% 轻薄本 / 84 键（13"-14" 笔记本 & 84 键机械键盘）
    // ------------------------------------------------------------------

    private static KeyboardLayoutDefinition BuildLaptop75()
    {
        var keys = new List<KeyCapSpec>(84);

        // Row 0 (h=0.75): Esc + F1..F12 + PrtSc + Ins + Del
        double x = 0;
        Add(keys, "Escape", "Esc", ref x, 0, 1.0, 0.75, alignment: KeyLabelAlignment.BottomLeading, isCompact: true);
        for (var i = 1; i <= 12; i++)
        {
            Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.75, isCompact: true);
        }
        Add(keys, "PrintScreen", "PrtSc", ref x, 0, 1.0, 0.75, isCompact: true);
        Add(keys, "Insert", "Ins", ref x, 0, 1.0, 0.75, isCompact: true);
        Add(keys, "ForwardDelete", "Del", ref x, 0, 1.0, 0.75, isCompact: true);

        // Row 1..4
        AddStandardNumberRow(keys, y: 0.75);
        keys.Add(new KeyCapSpec("Home", "Home", 15.0, 0.75, 1.0, 1.0));

        AddStandardQwertyRow(keys, y: 1.75);
        keys.Add(new KeyCapSpec("PageUp", "PgUp", 15.0, 1.75, 1.0, 1.0));

        AddStandardAsdfRow(keys, y: 2.75);
        keys.Add(new KeyCapSpec("PageDown", "PgDn", 15.0, 2.75, 1.0, 1.0));

        AddStandardZxcvRow(keys, y: 3.75, rightShiftWidth: 1.75);
        keys.Add(new KeyCapSpec("ArrowUp", "▲", 14.0, 3.75, 1.0, 1.0));
        keys.Add(new KeyCapSpec("End", "End", 15.0, 3.75, 1.0, 1.0));

        // Row 5
        x = 0;
        Add(keys, "ControlLeft", "Ctrl", ref x, 4.75, 1.25, alignment: KeyLabelAlignment.BottomLeading);
        Add(keys, "MetaLeft", "Win", ref x, 4.75, 1.25);
        Add(keys, "AltLeft", "Alt", ref x, 4.75, 1.25);
        Add(keys, "Space", "", ref x, 4.75, 6.25);
        Add(keys, "AltRight", "Alt", ref x, 4.75, 1.0);
        Add(keys, "Fn", "Fn", ref x, 4.75, 1.0);
        Add(keys, "ControlRight", "Ctrl", ref x, 4.75, 1.0);
        Add(keys, "ArrowLeft", "◀", ref x, 4.75, 1.0);
        Add(keys, "ArrowDown", "▼", ref x, 4.75, 1.0);
        Add(keys, "ArrowRight", "▶", ref x, 4.75, 1.0);

        return new KeyboardLayoutDefinition(
            KeyboardLayoutId.Laptop75,
            "75% 轻薄本 / 84 键",
            "75% 84键",
            "13\"–14\" 主流轻薄笔记本（ThinkPad/MateBook/XPS/Yoga）与 84 键紧凑键盘",
            TotalWidthUnits: 16.0,
            TotalHeightUnits: 5.75,
            Keys: keys);
    }

    // ------------------------------------------------------------------
    // 3. 80% 标准 TKL 87 键（无小键盘标准配列）
    // ------------------------------------------------------------------

    private static List<KeyCapSpec> BuildTklBaseKeys()
    {
        var keys = new List<KeyCapSpec>(87);

        // Row 0: Esc + F1-F4 + F5-F8 + F9-F12 + PrtSc/ScrLk/Pause
        double x = 0;
        Add(keys, "Escape", "Esc", ref x, 0, 1.0, 0.9, isCompact: true);
        x = 2.0;
        for (var i = 1; i <= 4; i++) Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.9, isCompact: true);
        x = 6.5;
        for (var i = 5; i <= 8; i++) Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.9, isCompact: true);
        x = 11.0;
        for (var i = 9; i <= 12; i++) Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.9, isCompact: true);

        x = 15.25;
        Add(keys, "PrintScreen", "PrtSc", ref x, 0, 1.0, 0.9, isCompact: true);
        Add(keys, "ScrollLock", "ScrLk", ref x, 0, 1.0, 0.9, isCompact: true);
        Add(keys, "Pause", "Pause", ref x, 0, 1.0, 0.9, isCompact: true);

        const double mainY = 1.2;

        // Row 1 + Nav top
        AddStandardNumberRow(keys, y: mainY);
        x = 15.25;
        Add(keys, "Insert", "Ins", ref x, mainY, isCompact: true);
        Add(keys, "Home", "Home", ref x, mainY, isCompact: true);
        Add(keys, "PageUp", "PgUp", ref x, mainY, isCompact: true);

        // Row 2 + Nav bottom
        AddStandardQwertyRow(keys, y: mainY + 1.0);
        x = 15.25;
        Add(keys, "ForwardDelete", "Del", ref x, mainY + 1.0, isCompact: true);
        Add(keys, "End", "End", ref x, mainY + 1.0, isCompact: true);
        Add(keys, "PageDown", "PgDn", ref x, mainY + 1.0, isCompact: true);

        // Row 3
        AddStandardAsdfRow(keys, y: mainY + 2.0);

        // Row 4 + ArrowUp
        AddStandardZxcvRow(keys, y: mainY + 3.0, rightShiftWidth: 2.75);
        keys.Add(new KeyCapSpec("ArrowUp", "▲", 16.25, mainY + 3.0, 1.0, 1.0));

        // Row 5 + Arrows
        x = 0;
        Add(keys, "ControlLeft", "Ctrl", ref x, mainY + 4.0, 1.25, alignment: KeyLabelAlignment.BottomLeading);
        Add(keys, "MetaLeft", "Win", ref x, mainY + 4.0, 1.25);
        Add(keys, "AltLeft", "Alt", ref x, mainY + 4.0, 1.25);
        Add(keys, "Space", "", ref x, mainY + 4.0, 6.25);
        Add(keys, "AltRight", "Alt", ref x, mainY + 4.0, 1.25);
        Add(keys, "MetaRight", "Win", ref x, mainY + 4.0, 1.25);
        Add(keys, "ContextMenu", "Menu", ref x, mainY + 4.0, 1.25);
        Add(keys, "ControlRight", "Ctrl", ref x, mainY + 4.0, 1.25, alignment: KeyLabelAlignment.BottomTrailing);

        x = 15.25;
        Add(keys, "ArrowLeft", "◀", ref x, mainY + 4.0);
        Add(keys, "ArrowDown", "▼", ref x, mainY + 4.0);
        Add(keys, "ArrowRight", "▶", ref x, mainY + 4.0);

        return keys;
    }

    private static KeyboardLayoutDefinition BuildTkl87()
    {
        var keys = BuildTklBaseKeys();
        return new KeyboardLayoutDefinition(
            KeyboardLayoutId.Tkl87,
            "80% 标准 TKL 87 键",
            "80% 87键",
            "标准无小键盘 87 键布局，保留完整独立功能区与方向键簇",
            TotalWidthUnits: 18.25,
            TotalHeightUnits: 6.2,
            Keys: keys);
    }

    // ------------------------------------------------------------------
    // 4. 98% 紧凑全尺寸 99 键（15.6"-16" 大屏/游戏本 & 980 机械键盘）
    // ------------------------------------------------------------------

    private static KeyboardLayoutDefinition BuildCompact98()
    {
        var keys = new List<KeyCapSpec>(99);

        // Row 0 (h=0.9): Esc + F1..F12 + Del/Home/End/PgUp/PgDn
        double x = 0;
        Add(keys, "Escape", "Esc", ref x, 0, 1.0, 0.9, isCompact: true);
        x = 1.5;
        for (var i = 1; i <= 4; i++) Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.9, isCompact: true);
        x = 5.75;
        for (var i = 5; i <= 8; i++) Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.9, isCompact: true);
        x = 10.0;
        for (var i = 9; i <= 12; i++) Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.9, isCompact: true);

        x = 14.25;
        Add(keys, "ForwardDelete", "Del", ref x, 0, 1.0, 0.9, isCompact: true);
        Add(keys, "Home", "Home", ref x, 0, 1.0, 0.9, isCompact: true);
        Add(keys, "End", "End", ref x, 0, 1.0, 0.9, isCompact: true);
        Add(keys, "PageUp", "PgUp", ref x, 0, 1.0, 0.9, isCompact: true);
        Add(keys, "PageDown", "PgDn", ref x, 0, 1.0, 0.9, isCompact: true);

        const double mainY = 1.15;
        const double numX = 15.25;

        // Row 1
        AddStandardNumberRow(keys, y: mainY);
        x = numX;
        Add(keys, "NumLock", "Num", ref x, mainY, isCompact: true);
        Add(keys, "NumpadDivide", "/", ref x, mainY);
        Add(keys, "NumpadMultiply", "*", ref x, mainY);
        Add(keys, "NumpadSubtract", "-", ref x, mainY);

        // Row 2
        AddStandardQwertyRow(keys, y: mainY + 1.0);
        x = numX;
        Add(keys, "Numpad7", "7", ref x, mainY + 1.0);
        Add(keys, "Numpad8", "8", ref x, mainY + 1.0);
        Add(keys, "Numpad9", "9", ref x, mainY + 1.0);
        keys.Add(new KeyCapSpec("NumpadAdd", "+", numX + 3.0, mainY + 1.0, 1.0, 2.0));

        // Row 3
        AddStandardAsdfRow(keys, y: mainY + 2.0);
        x = numX;
        Add(keys, "Numpad4", "4", ref x, mainY + 2.0);
        Add(keys, "Numpad5", "5", ref x, mainY + 2.0);
        Add(keys, "Numpad6", "6", ref x, mainY + 2.0);

        // Row 4
        AddStandardZxcvRow(keys, y: mainY + 3.0, rightShiftWidth: 1.75);
        keys.Add(new KeyCapSpec("ArrowUp", "▲", 14.0, mainY + 3.0, 1.0, 1.0));
        x = numX;
        Add(keys, "Numpad1", "1", ref x, mainY + 3.0);
        Add(keys, "Numpad2", "2", ref x, mainY + 3.0);
        Add(keys, "Numpad3", "3", ref x, mainY + 3.0);
        keys.Add(new KeyCapSpec("NumpadEnter", "↵", numX + 3.0, mainY + 3.0, 1.0, 2.0));

        // Row 5
        x = 0;
        Add(keys, "ControlLeft", "Ctrl", ref x, mainY + 4.0, 1.25, alignment: KeyLabelAlignment.BottomLeading);
        Add(keys, "MetaLeft", "Win", ref x, mainY + 4.0, 1.25);
        Add(keys, "AltLeft", "Alt", ref x, mainY + 4.0, 1.25);
        Add(keys, "Space", "", ref x, mainY + 4.0, 6.25);
        Add(keys, "AltRight", "Alt", ref x, mainY + 4.0, 1.0);
        Add(keys, "Fn", "Fn", ref x, mainY + 4.0, 1.0);
        Add(keys, "ControlRight", "Ctrl", ref x, mainY + 4.0, 1.0);
        Add(keys, "ArrowLeft", "◀", ref x, mainY + 4.0, 1.0);
        Add(keys, "ArrowDown", "▼", ref x, mainY + 4.0, 1.0);
        Add(keys, "ArrowRight", "▶", ref x, mainY + 4.0, 1.0);

        // 紧凑数字区底行：0 + . (与 NumpadEnter 并排)
        keys.Add(new KeyCapSpec("Numpad0", "0", numX + 1.0, mainY + 4.0, 1.0, 1.0));
        keys.Add(new KeyCapSpec("NumpadDecimal", ".", numX + 2.0, mainY + 4.0, 1.0, 1.0));

        return new KeyboardLayoutDefinition(
            KeyboardLayoutId.Compact98,
            "98% 紧凑全尺寸（大屏本 / 980）",
            "98% 99键",
            "15.6\"–16\" 游戏本/大屏本（拯救者/ROG/暗影精灵/ThinkPad T16）与 98 配列机械键盘",
            TotalWidthUnits: 19.25,
            TotalHeightUnits: 6.15,
            Keys: keys);
    }

    // ------------------------------------------------------------------
    // 5. 100% 标准全尺寸 104 键（台式机全键盘）
    // ------------------------------------------------------------------

    private static KeyboardLayoutDefinition BuildFullSize104()
    {
        var keys = BuildTklBaseKeys();
        const double mainY = 1.2;
        const double numX = 18.5;

        double x = numX;
        Add(keys, "NumLock", "Num", ref x, mainY, isCompact: true);
        Add(keys, "NumpadDivide", "/", ref x, mainY);
        Add(keys, "NumpadMultiply", "*", ref x, mainY);
        Add(keys, "NumpadSubtract", "-", ref x, mainY);

        x = numX;
        Add(keys, "Numpad7", "7", ref x, mainY + 1.0);
        Add(keys, "Numpad8", "8", ref x, mainY + 1.0);
        Add(keys, "Numpad9", "9", ref x, mainY + 1.0);
        keys.Add(new KeyCapSpec("NumpadAdd", "+", numX + 3.0, mainY + 1.0, 1.0, 2.0));

        x = numX;
        Add(keys, "Numpad4", "4", ref x, mainY + 2.0);
        Add(keys, "Numpad5", "5", ref x, mainY + 2.0);
        Add(keys, "Numpad6", "6", ref x, mainY + 2.0);

        x = numX;
        Add(keys, "Numpad1", "1", ref x, mainY + 3.0);
        Add(keys, "Numpad2", "2", ref x, mainY + 3.0);
        Add(keys, "Numpad3", "3", ref x, mainY + 3.0);
        keys.Add(new KeyCapSpec("NumpadEnter", "↵", numX + 3.0, mainY + 3.0, 1.0, 2.0));

        keys.Add(new KeyCapSpec("Numpad0", "0", numX, mainY + 4.0, 2.0, 1.0));
        keys.Add(new KeyCapSpec("NumpadDecimal", ".", numX + 2.0, mainY + 4.0, 1.0, 1.0));

        return new KeyboardLayoutDefinition(
            KeyboardLayoutId.FullSize104,
            "100% 标准全尺寸 104 键",
            "100% 104键",
            "标准台式机全尺寸键盘（含完整编辑区与独立数字小键盘）",
            TotalWidthUnits: 22.5,
            TotalHeightUnits: 6.2,
            Keys: keys);
    }

    // ------------------------------------------------------------------
    // 6. MacBook 78 键 ANSI（与 macOS 版 1:1 比例一致）
    // ------------------------------------------------------------------

    private static KeyboardLayoutDefinition BuildMacBook78()
    {
        var keys = new List<KeyCapSpec>(78);

        // Row 0 (h=0.68): esc(1.5) + F1..F12 + del(1.0) = 14.5
        double x = 0;
        Add(keys, "Escape", "esc", ref x, 0, 1.5, 0.68, alignment: KeyLabelAlignment.BottomLeading, isCompact: true);
        for (var i = 1; i <= 12; i++) Add(keys, $"F{i}", $"F{i}", ref x, 0, 1.0, 0.68, isCompact: true);
        Add(keys, "ForwardDelete", "⌦", ref x, 0, 1.0, 0.68, isCompact: true);

        // Row 1 (y=0.68): ` 1..0 - = delete(1.5) = 14.5
        x = 0;
        Add(keys, "Backquote", "`", ref x, 0.68, subLabel: "~");
        Add(keys, "Digit1", "1", ref x, 0.68, subLabel: "!");
        Add(keys, "Digit2", "2", ref x, 0.68, subLabel: "@");
        Add(keys, "Digit3", "3", ref x, 0.68, subLabel: "#");
        Add(keys, "Digit4", "4", ref x, 0.68, subLabel: "$");
        Add(keys, "Digit5", "5", ref x, 0.68, subLabel: "%");
        Add(keys, "Digit6", "6", ref x, 0.68, subLabel: "^");
        Add(keys, "Digit7", "7", ref x, 0.68, subLabel: "&");
        Add(keys, "Digit8", "8", ref x, 0.68, subLabel: "*");
        Add(keys, "Digit9", "9", ref x, 0.68, subLabel: "(");
        Add(keys, "Digit0", "0", ref x, 0.68, subLabel: ")");
        Add(keys, "Minus", "-", ref x, 0.68, subLabel: "_");
        Add(keys, "Equal", "=", ref x, 0.68, subLabel: "+");
        Add(keys, "Backspace", "⌫", ref x, 0.68, 1.5, alignment: KeyLabelAlignment.BottomTrailing);

        // Row 2 (y=1.68): tab(1.5) Q..P [ ] \(1.0) = 14.5
        x = 0;
        Add(keys, "Tab", "⇥", ref x, 1.68, 1.5, alignment: KeyLabelAlignment.BottomLeading);
        foreach (var ch in "QWERTYUIOP") Add(keys, $"Key{ch}", ch.ToString(), ref x, 1.68);
        Add(keys, "BracketLeft", "[", ref x, 1.68, subLabel: "{");
        Add(keys, "BracketRight", "]", ref x, 1.68, subLabel: "}");
        Add(keys, "Backslash", "\\", ref x, 1.68, 1.0, subLabel: "|");

        // Row 3 (y=2.68): caps(1.75) A..L ; ' return(1.75) = 14.5
        x = 0;
        Add(keys, "CapsLock", "⇪", ref x, 2.68, 1.75, alignment: KeyLabelAlignment.BottomLeading);
        foreach (var ch in "ASDFGHJKL") Add(keys, $"Key{ch}", ch.ToString(), ref x, 2.68);
        Add(keys, "Semicolon", ";", ref x, 2.68, subLabel: ":");
        Add(keys, "Quote", "'", ref x, 2.68, subLabel: "\"");
        Add(keys, "Enter", "↩", ref x, 2.68, 1.75, alignment: KeyLabelAlignment.BottomTrailing);

        // Row 4 (y=3.68): shift(2.25) Z../ shift(2.25) = 14.5
        x = 0;
        Add(keys, "ShiftLeft", "⇧", ref x, 3.68, 2.25, alignment: KeyLabelAlignment.BottomLeading);
        foreach (var ch in "ZXCVBNM") Add(keys, $"Key{ch}", ch.ToString(), ref x, 3.68);
        Add(keys, "Comma", ",", ref x, 3.68, subLabel: "<");
        Add(keys, "Period", ".", ref x, 3.68, subLabel: ">");
        Add(keys, "Slash", "/", ref x, 3.68, subLabel: "?");
        Add(keys, "ShiftRight", "⇧", ref x, 3.68, 2.25, alignment: KeyLabelAlignment.BottomTrailing);

        // Row 5 (y=4.68): fn ctrl opt cmd(1.25) space(5.0) cmd(1.25) opt left up/down right = 14.5
        x = 0;
        Add(keys, "Fn", "fn", ref x, 4.68, 1.0, alignment: KeyLabelAlignment.BottomLeading);
        Add(keys, "ControlLeft", "⌃", ref x, 4.68, 1.0);
        Add(keys, "OptionLeft", "⌥", ref x, 4.68, 1.0);
        Add(keys, "CommandLeft", "⌘", ref x, 4.68, 1.25);
        Add(keys, "Space", "", ref x, 4.68, 5.0);
        Add(keys, "CommandRight", "⌘", ref x, 4.68, 1.25);
        Add(keys, "OptionRight", "⌥", ref x, 4.68, 1.0);
        Add(keys, "ArrowLeft", "◀", ref x, 4.68, 1.0);
        keys.Add(new KeyCapSpec("ArrowUp", "▲", x, 4.68, 1.0, 0.5, IsCompact: true));
        keys.Add(new KeyCapSpec("ArrowDown", "▼", x, 5.18, 1.0, 0.5, IsCompact: true));
        x += 1.0;
        Add(keys, "ArrowRight", "▶", ref x, 4.68, 1.0);

        return new KeyboardLayoutDefinition(
            KeyboardLayoutId.MacBook78,
            "MacBook 78 键 ANSI",
            "Mac 78键",
            "MacBook / Apple 妙控键盘配列（与 macOS 版 1:1 一致，兼容查看 macOS 数据）",
            TotalWidthUnits: 14.5,
            TotalHeightUnits: 5.68,
            Keys: keys);
    }
}
