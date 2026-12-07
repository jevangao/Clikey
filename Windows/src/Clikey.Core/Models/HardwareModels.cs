namespace Clikey.Core.Models;

/// <summary>
/// 主流键盘物理配列标识
/// </summary>
public enum KeyboardLayoutId
{
    Compact68,
    Laptop75,
    Tkl87,
    Compact98,
    FullSize104,
    MacBook78
}

/// <summary>
/// 设备形态
/// </summary>
public enum ChassisFormFactor
{
    Unknown,
    Laptop,
    Desktop
}

/// <summary>
/// 从 Windows BIOS / 电源状态读取的本机硬件信息
/// </summary>
public sealed record MachineHardwareInfo(
    string Manufacturer,
    string ProductName,
    string SystemFamily,
    ChassisFormFactor FormFactor)
{
    public string DisplayModel
    {
        get
        {
            var parts = new[] { Manufacturer?.Trim(), ProductName?.Trim() }
                .Where(s => !string.IsNullOrWhiteSpace(s))
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .ToArray();
            return parts.Length > 0 ? string.Join(" ", parts) : "未知设备";
        }
    }
}

/// <summary>
/// 通过 Raw Input 枚举到的已连接键盘设备
/// </summary>
public sealed record ConnectedKeyboardDevice(
    string DevicePath,
    string FriendlyName,
    bool IsExternal,
    int NumberOfKeysTotal,
    int NumberOfFunctionKeys);

/// <summary>
/// 键盘布局自动识别结果
/// </summary>
public sealed record KeyboardDetectionResult(
    KeyboardLayoutId RecommendedLayout,
    string Reason,
    bool HasExternalKeyboard,
    IReadOnlyList<ConnectedKeyboardDevice> ExternalKeyboards,
    MachineHardwareInfo MachineInfo);
