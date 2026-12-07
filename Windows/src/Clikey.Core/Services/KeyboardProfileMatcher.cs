using System.Text.RegularExpressions;
using Clikey.Core.Models;

namespace Clikey.Core.Services;

/// <summary>
/// 根据本机厂商/型号、机身形态与已连接键盘列表，智能推荐最贴合的物理键盘配列。
/// 当检测到外接键盘时，除给出默认推荐外，还会显式标记 HasExternalKeyboard 以提示用户自由切换。
/// </summary>
public static partial class KeyboardProfileMatcher
{
    // 带独立小键盘的主流 15.6"-18" 笔记本/游戏本/工作站关键词
    private static readonly string[] NumpadLaptopKeywords =
    [
        "legion", "拯救者", "loq", "geekpro",
        "thinkpad t16", "thinkpad p16", "thinkpad p15", "thinkpad p17", "thinkpad e16", "thinkpad e15",
        "thinkpad l15", "thinkpad l16", "thinkpad w5", "thinkbook 16", "thinkbook 15",
        "ideapad 15", "ideapad 16", "ideapad 5 15", "ideapad 5 16", "ideapad pro 16", "xiaoxin pro 16", "xiaoxin 16", "小新 16", "小新pro 16", "y9000", "r9000", "y7000", "r7000",
        "rog strix", "rog scar", "rog g16", "rog g18", "tuf gaming", "天选", "枪神", "魔霸", "vivobook 15", "vivobook 16", "zenbook pro 16", "proart p16", "fx50", "fx60", "fa50", "fa60",
        "omen", "暗影精灵", "victus", "光影精灵", "pavilion 15", "pavilion 16", "probook 450", "probook 455", "probook 460", "elitebook 860", "elitebook 865", "zbook fury", "zbook power", "zbook studio 16",
        "dell g15", "dell g16", "alienware m16", "alienware m18", "alienware x17", "inspiron 15", "inspiron 16", "vostro 15", "vostro 16", "latitude 55", "latitude 35", "precision 7", "precision 35",
        "predator", "掠夺者", "nitro", "暗影骑士", "aspire 15", "aspire 16", "swift x 16",
        "raider", "titan", "stealth 16", "vector", "katana", "sword", "pulse", "cyborg", "crosshair", "creator z16", "creator z17", "prestige 16",
        "mechrevo", "机械革命", "极光", "蛟龙", "旷世", "翼龙",
        "thunderobot", "雷神", "machenike", "机械师", "hasee", "神舟", "战神", "colorful", "七彩虹", "将星",
        "matebook d 16", "matebook d16", "magicbook 16", "magicbook pro 16", "redmibook 16", "redmi g", "gram 16", "gram 17"
    ];

    // 13"-14" 无小键盘主流轻薄本/便携本关键词
    private static readonly string[] CompactLaptopKeywords =
    [
        "thinkpad x1", "thinkpad x13", "thinkpad t14", "thinkpad p14", "thinkpad e14", "thinkpad l14", "thinkpad z13",
        "thinkbook 14", "thinkbook 13", "yoga", "xiaoxin 14", "xiaoxin pro 14", "xiaoxin air 14", "小新 14", "小新pro 14", "小新air",
        "surface", "xps 13", "xps 14", "xps 15", "latitude 73", "latitude 74", "latitude 53", "latitude 54", "inspiron 13", "inspiron 14",
        "matebook x", "matebook 13", "matebook 14", "matebook d 14", "matebook d14", "matebook e",
        "magicbook 14", "magicbook x 14", "magicbook art",
        "zenbook 13", "zenbook 14", "zenbook s", "rog zephyrus g14", "rog flow", "幻13", "幻14", "幻16", "灵耀", "无畏14",
        "spectre", "envy 13", "envy 14", "elitebook 830", "elitebook 840", "elitebook 845", "elitebook 1040", "dragonfly", "星book 14",
        "blade 14", "blade 15", "blade 16", "swift 14", "swift 3", "swift go 14", "gram 14", "framework", "redmibook 14", "xiaomi book 14", "mi notebook"
    ];

    public static KeyboardDetectionResult Detect(
        MachineHardwareInfo machineInfo,
        IReadOnlyList<ConnectedKeyboardDevice> devices)
    {
        var externalKeyboards = devices.Where(d => d.IsExternal).ToArray();
        var hasExternal = externalKeyboards.Length > 0;

        var combined = $"{machineInfo.Manufacturer} {machineInfo.ProductName} {machineInfo.SystemFamily}"
            .ToLowerInvariant();

        // 1. Apple 硬件（BootCamp / 虚拟机）
        if (combined.Contains("apple") || combined.Contains("macbook") || combined.Contains("macmini") || combined.Contains("imac"))
        {
            return new KeyboardDetectionResult(
                KeyboardLayoutId.MacBook78,
                $"识别到 Apple 设备（{machineInfo.DisplayModel}），匹配 MacBook 78 键布局",
                hasExternal,
                externalKeyboards,
                machineInfo);
        }

        // 2. 笔记本机型精确匹配
        if (machineInfo.FormFactor == ChassisFormFactor.Laptop)
        {
            if (ContainsAny(combined, NumpadLaptopKeywords) || MatchesLargeScreenLaptopRegex(combined))
            {
                return new KeyboardDetectionResult(
                    KeyboardLayoutId.Compact98,
                    $"识别到大屏/带小键盘笔记本（{machineInfo.DisplayModel}），匹配 98% 紧凑全尺寸布局",
                    hasExternal,
                    externalKeyboards,
                    machineInfo);
            }

            if (ContainsAny(combined, CompactLaptopKeywords) || MatchesSmallScreenLaptopRegex(combined))
            {
                return new KeyboardDetectionResult(
                    KeyboardLayoutId.Laptop75,
                    $"识别到轻薄笔记本（{machineInfo.DisplayModel}），匹配 75% 轻薄本 / 84 键布局",
                    hasExternal,
                    externalKeyboards,
                    machineInfo);
            }

            // 未命中具体型号的通用笔记本，默认 75% 轻薄本布局
            return new KeyboardDetectionResult(
                KeyboardLayoutId.Laptop75,
                $"识别为笔记本电脑（{machineInfo.DisplayModel}），默认采用 75% 轻薄本 / 84 键布局",
                hasExternal,
                externalKeyboards,
                machineInfo);
        }

        // 3. 若有外接键盘的键数特征可参考（例如典型 TKL/65% 外接键盘），否则台式机默认 104 全尺寸
        if (hasExternal)
        {
            var extNames = string.Join(" / ", externalKeyboards.Select(k => k.FriendlyName).Where(n => !string.IsNullOrWhiteSpace(n)).Distinct());
            var inferred = InferFromExternalKeyboardName(extNames);
            if (inferred is not null)
            {
                var def = KeyboardLayoutCatalog.Get(inferred.Value);
                return new KeyboardDetectionResult(
                    inferred.Value,
                    $"检测到外接键盘（{extNames}），推荐 {def.Name}",
                    true,
                    externalKeyboards,
                    machineInfo);
            }
        }

        // 4. 台式机或未知机型默认 104 键标准全尺寸
        var desktopReason = machineInfo.FormFactor == ChassisFormFactor.Desktop
            ? $"识别为台式机（{machineInfo.DisplayModel}），默认匹配 100% 标准全尺寸 104 键"
            : $"设备型号（{machineInfo.DisplayModel}），默认采用 100% 标准全尺寸 104 键";

        return new KeyboardDetectionResult(
            KeyboardLayoutId.FullSize104,
            desktopReason,
            hasExternal,
            externalKeyboards,
            machineInfo);
    }

    private static KeyboardLayoutId? InferFromExternalKeyboardName(string externalNames)
    {
        if (string.IsNullOrWhiteSpace(externalNames)) return null;
        var lower = externalNames.ToLowerInvariant();

        if (lower.Contains("magic keyboard") || lower.Contains("apple"))
            return KeyboardLayoutId.MacBook78;
        if (lower.Contains("65%") || lower.Contains("68") || lower.Contains("k6") || lower.Contains("anne") || lower.Contains("hhkb"))
            return KeyboardLayoutId.Compact68;
        if (lower.Contains("75%") || lower.Contains("84") || lower.Contains("k2") || lower.Contains("q1") || lower.Contains("rainy75") || lower.Contains("hi75"))
            return KeyboardLayoutId.Laptop75;
        if (lower.Contains("tkl") || lower.Contains("87") || lower.Contains("tenkeyless") || lower.Contains("k8") || lower.Contains("q3"))
            return KeyboardLayoutId.Tkl87;
        if (lower.Contains("98") || lower.Contains("96%") || lower.Contains("980") || lower.Contains("k4") || lower.Contains("q5") || lower.Contains("fc980"))
            return KeyboardLayoutId.Compact98;
        if (lower.Contains("104") || lower.Contains("108") || lower.Contains("full"))
            return KeyboardLayoutId.FullSize104;

        return null;
    }

    private static bool ContainsAny(string text, string[] keywords)
    {
        foreach (var kw in keywords)
        {
            if (text.Contains(kw, StringComparison.Ordinal))
            {
                return true;
            }
        }
        return false;
    }

    private static bool MatchesLargeScreenLaptopRegex(string text) =>
        LargeScreenRegex().IsMatch(text);

    private static bool MatchesSmallScreenLaptopRegex(string text) =>
        SmallScreenRegex().IsMatch(text);

    [GeneratedRegex(@"(?:^|[\s\-_])(15\.6|16|17|17\.3|18)(?:[\s""'英寸]|$)", RegexOptions.CultureInvariant)]
    private static partial Regex LargeScreenRegex();

    [GeneratedRegex(@"(?:^|[\s\-_])(12|13|13\.3|13\.5|14|14\.5)(?:[\s""'英寸]|$)", RegexOptions.CultureInvariant)]
    private static partial Regex SmallScreenRegex();
}
