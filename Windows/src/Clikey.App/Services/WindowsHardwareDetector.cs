using System.Runtime.InteropServices;
using Clikey.Core.Models;
using Clikey.Core.Services;
using Microsoft.Win32;
using static Clikey.App.Native.RawInputInterop;

namespace Clikey.App.Services;

/// <summary>
/// 读取本机 BIOS 厂商/型号、机身形态与当前连接的物理键盘列表（区分内置键盘与外接 USB/蓝牙键盘）
/// </summary>
public static class WindowsHardwareDetector
{
    public static KeyboardDetectionResult DetectCurrentMachine()
    {
        var machineInfo = ReadMachineHardwareInfo();
        var keyboards = EnumerateConnectedKeyboards(machineInfo.FormFactor);
        return KeyboardProfileMatcher.Detect(machineInfo, keyboards);
    }

    private static MachineHardwareInfo ReadMachineHardwareInfo()
    {
        var manufacturer = string.Empty;
        var productName = string.Empty;
        var family = string.Empty;

        try
        {
            using var biosKey = Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\BIOS");
            if (biosKey is not null)
            {
                manufacturer = biosKey.GetValue("SystemManufacturer")?.ToString()?.Trim() ?? string.Empty;
                productName = biosKey.GetValue("SystemProductName")?.ToString()?.Trim() ?? string.Empty;
                family = biosKey.GetValue("SystemFamily")?.ToString()?.Trim() ?? string.Empty;
            }
        }
        catch
        {
            // 权限受限时安全回退
        }

        // 过滤主板默认占位字符
        if (IsPlaceholderString(productName)) productName = string.Empty;
        if (IsPlaceholderString(manufacturer)) manufacturer = string.Empty;
        if (IsPlaceholderString(family)) family = string.Empty;

        var formFactor = DetectFormFactor(manufacturer, productName, family);
        return new MachineHardwareInfo(manufacturer, productName, family, formFactor);
    }

    private static ChassisFormFactor DetectFormFactor(string manufacturer, string productName, string family)
    {
        // 1. 通过电源电池标志判断是否笔记本（BatteryFlag == 128 表示无内置电池）
        if (GetSystemPowerStatus(out var powerStatus))
        {
            if ((powerStatus.BatteryFlag & 128) == 0 && powerStatus.BatteryFlag != 255)
            {
                return ChassisFormFactor.Laptop;
            }
        }

        // 2. 辅助通过机型名称兜底判断
        var combined = $"{manufacturer} {productName} {family}".ToLowerInvariant();
        if (combined.Contains("laptop") || combined.Contains("notebook") || combined.Contains("book")
            || combined.Contains("thinkpad") || combined.Contains("surface") || combined.Contains("yoga")
            || combined.Contains("legion") || combined.Contains("拯救者") || combined.Contains("xps")
            || combined.Contains("omen") || combined.Contains("zephyrus") || combined.Contains("blade"))
        {
            return ChassisFormFactor.Laptop;
        }

        if (GetSystemPowerStatus(out var p2) && (p2.BatteryFlag & 128) != 0)
        {
            return ChassisFormFactor.Desktop;
        }

        return ChassisFormFactor.Unknown;
    }

    private static IReadOnlyList<ConnectedKeyboardDevice> EnumerateConnectedKeyboards(ChassisFormFactor formFactor)
    {
        var results = new List<ConnectedKeyboardDevice>();
        uint deviceCount = 0;
        var entrySize = (uint)Marshal.SizeOf<RAWINPUTDEVICELIST>();

        if (GetRawInputDeviceList(null, ref deviceCount, entrySize) != 0 || deviceCount == 0)
        {
            return results;
        }

        var list = new RAWINPUTDEVICELIST[deviceCount];
        if (GetRawInputDeviceList(list, ref deviceCount, entrySize) == uint.MaxValue)
        {
            return results;
        }

        var seenPaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        foreach (var entry in list)
        {
            if (entry.dwType != RIM_TYPEKEYBOARD) continue;

            var devicePath = ReadDeviceName(entry.hDevice);
            if (string.IsNullOrWhiteSpace(devicePath)) continue;

            // 过滤虚拟 RDP / 终端服务键盘
            if (devicePath.Contains("RDP_KBD", StringComparison.OrdinalIgnoreCase) ||
                devicePath.Contains("ROOT#RDP", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            if (!seenPaths.Add(devicePath)) continue;

            var info = ReadKeyboardInfo(entry.hDevice);
            var friendlyName = ResolveFriendlyName(devicePath);
            var isExternal = IsExternalKeyboard(devicePath, friendlyName, formFactor);

            results.Add(new ConnectedKeyboardDevice(
                devicePath,
                friendlyName,
                isExternal,
                (int)info.dwNumberOfKeysTotal,
                (int)info.dwNumberOfFunctionKeys));
        }

        // 若是笔记本且只枚举出 1 个 HID 键盘（部分轻薄本内置键盘走内部 USB/I2C HID），
        // 避免把它误判为外接键盘；仅当存在非内置标识或检测到多把键盘时标为外接。
        if (formFactor == ChassisFormFactor.Laptop && results.Count == 1 && results[0].IsExternal)
        {
            var only = results[0];
            var pathUpper = only.DevicePath.ToUpperInvariant();
            if (pathUpper.Contains("ACPI") || pathUpper.Contains("I2C") ||
                only.FriendlyName.Contains("HID Keyboard Device", StringComparison.OrdinalIgnoreCase))
            {
                results[0] = only with { IsExternal = false };
            }
        }

        return results;
    }

    private static string ReadDeviceName(nint hDevice)
    {
        uint charCount = 0;
        GetRawInputDeviceInfo(hDevice, RIDI_DEVICENAME, nint.Zero, ref charCount);
        if (charCount == 0 || charCount > 1024) return string.Empty;

        var buf = Marshal.AllocHGlobal((int)charCount * sizeof(char));
        try
        {
            var res = GetRawInputDeviceInfo(hDevice, RIDI_DEVICENAME, buf, ref charCount);
            if (res == uint.MaxValue) return string.Empty;
            return Marshal.PtrToStringUni(buf)?.TrimEnd('\0') ?? string.Empty;
        }
        finally
        {
            Marshal.FreeHGlobal(buf);
        }
    }

    private static RID_DEVICE_INFO_KEYBOARD ReadKeyboardInfo(nint hDevice)
    {
        var size = (uint)Marshal.SizeOf<RID_DEVICE_INFO>();
        var buf = Marshal.AllocHGlobal((int)size);
        try
        {
            Marshal.WriteInt32(buf, (int)size);
            var res = GetRawInputDeviceInfo(hDevice, RIDI_DEVICEINFO, buf, ref size);
            if (res == uint.MaxValue) return default;
            var info = Marshal.PtrToStructure<RID_DEVICE_INFO>(buf);
            return info.keyboard;
        }
        finally
        {
            Marshal.FreeHGlobal(buf);
        }
    }

    private static string ResolveFriendlyName(string rawDevicePath)
    {
        // 设备路径形如 \\?\HID#VID_046D&PID_C52B&MI_00#7&1234&0&0000#{884b96c3-...}
        try
        {
            var trimmed = rawDevicePath.StartsWith(@"\\?\") ? rawDevicePath[4..] : rawDevicePath;
            var parts = trimmed.Split('#');
            if (parts.Length >= 3)
            {
                var regPath = $@"SYSTEM\CurrentControlSet\Enum\{parts[0]}\{parts[1]}\{parts[2]}";
                using var key = Registry.LocalMachine.OpenSubKey(regPath);
                if (key is not null)
                {
                    var friendly = key.GetValue("FriendlyName")?.ToString();
                    if (!string.IsNullOrWhiteSpace(friendly)) return CleanDeviceDescription(friendly);

                    var desc = key.GetValue("DeviceDesc")?.ToString();
                    if (!string.IsNullOrWhiteSpace(desc)) return CleanDeviceDescription(desc);
                }
            }
        }
        catch
        {
            // 忽略注册表读取异常
        }

        return rawDevicePath.Contains("ACPI", StringComparison.OrdinalIgnoreCase)
            ? "内置标准键盘"
            : "外接 HID 键盘";
    }

    private static string CleanDeviceDescription(string raw)
    {
        var idx = raw.LastIndexOf(';');
        var cleaned = idx >= 0 && idx + 1 < raw.Length ? raw[(idx + 1)..] : raw;
        return cleaned.Trim();
    }

    private static bool IsExternalKeyboard(string devicePath, string friendlyName, ChassisFormFactor formFactor)
    {
        var upper = devicePath.ToUpperInvariant();
        if (upper.Contains("ACPI#") || upper.Contains("PNP0303") || upper.Contains("I8042") ||
            friendlyName.Contains("PS/2", StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }

        // 台式机上的任何实体 HID / 蓝牙键盘均为外接键盘
        if (formFactor == ChassisFormFactor.Desktop)
        {
            return upper.Contains("HID#") || upper.Contains("USB#") || upper.Contains("BTHENUM");
        }

        // 笔记本上的 USB / 蓝牙外接键盘
        return upper.Contains("HID#VID_") || upper.Contains("BTHENUM") || upper.Contains("USB#");
    }

    private static bool IsPlaceholderString(string value)
    {
        if (string.IsNullOrWhiteSpace(value)) return true;
        var lower = value.Trim().ToLowerInvariant();
        return lower is "to be filled by o.e.m." or "default string" or "system product name"
            or "system manufacturer" or "none" or "not applicable" or "o.e.m.";
    }
}
