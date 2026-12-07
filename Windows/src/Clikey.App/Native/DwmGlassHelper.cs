using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using Microsoft.Win32;

namespace Clikey.App.Native;

/// <summary>
/// Windows 10/11 原生沉浸式深浅色标题栏与圆角辅助（清爽实底 Fluent 风格，不依赖透明毛玻璃）
/// </summary>
internal static class DwmGlassHelper
{
    private const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
    private const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
    private const int DWMWA_CAPTION_COLOR = 35;

    private const int DWMWCP_ROUND = 2;

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(nint hwnd, int attr, ref int attrValue, int attrSize);

    public static bool IsSystemDarkTheme()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
            if (key?.GetValue("AppsUseLightTheme") is int value)
            {
                return value == 0;
            }
        }
        catch
        {
            // 回退默认深色
        }
        return true;
    }

    public static void ApplyWindowChromeTheme(Window window, bool isDark)
    {
        var helper = new WindowInteropHelper(window);
        if (helper.Handle == nint.Zero) return;

        var hwnd = helper.Handle;

        var darkVal = isDark ? 1 : 0;
        _ = DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, ref darkVal, sizeof(int));

        var corner = DWMWCP_ROUND;
        _ = DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, ref corner, sizeof(int));

        // 标题栏与主背景融为一体（COLORREF = 0x00BBGGRR）
        if (Environment.OSVersion.Version.Build >= 22000)
        {
            // Dark: #0F1218 -> 0x0018120F, Light: #F3F5F9 -> 0x00F9F5F3
            var captionColor = isDark ? 0x0018120F : 0x00F9F5F3;
            _ = DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, ref captionColor, sizeof(int));
        }
    }
}
