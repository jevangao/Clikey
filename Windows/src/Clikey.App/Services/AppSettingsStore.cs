using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using Clikey.Core.Models;
using Microsoft.Win32;

namespace Clikey.App.Services;

public enum ThemePreference
{
    System,
    Dark,
    Light
}

public sealed class AppSettings
{
    public bool TrackMouseDistance { get; set; } = false;
    public bool IgnoreAutoRepeat { get; set; } = true;
    public int FlushIntervalSeconds { get; set; } = 30;
    public HeatmapScaleMode HeatmapScaleMode { get; set; } = HeatmapScaleMode.Logarithmic;
    public HeatmapPalette HeatmapPalette { get; set; } = HeatmapPalette.Ember;
    public TimeGranularity TimeGranularity { get; set; } = TimeGranularity.Hourly;

    /// <summary>
    /// true 表示自动根据本机型号匹配布局；false 表示采用用户手动指定的 ManualLayoutId
    /// </summary>
    public bool AutoDetectKeyboardLayout { get; set; } = true;
    public KeyboardLayoutId ManualLayoutId { get; set; } = KeyboardLayoutId.FullSize104;
    public bool DismissedExternalKeyboardBanner { get; set; } = false;

    public ThemePreference ThemePreference { get; set; } = ThemePreference.System;
    public bool LaunchAtStartup { get; set; } = false;
    public string SyncDirectoryPath { get; set; } = string.Empty;
    public bool AutoSyncEnabled { get; set; } = true;
    public bool AutoCheckUpdates { get; set; } = true;
    public DateTime? LastUpdateCheckUtc { get; set; }
    public string SkippedUpdateVersion { get; set; } = string.Empty;
}

public static class AppSettingsStore
{
    private const string RunRegistryPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string RunValueName = "Clikey";

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() }
    };

    public static string SettingsPath
    {
        get
        {
            var dir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Clikey");
            Directory.CreateDirectory(dir);
            return Path.Combine(dir, "settings.json");
        }
    }

    public static AppSettings Load()
    {
        try
        {
            if (File.Exists(SettingsPath))
            {
                var json = File.ReadAllText(SettingsPath);
                var parsed = JsonSerializer.Deserialize<AppSettings>(json, JsonOptions);
                if (parsed is not null)
                {
                    if (parsed.FlushIntervalSeconds is not (15 or 30 or 60))
                        parsed.FlushIntervalSeconds = 30;
                    parsed.LaunchAtStartup = IsStartupEnabledInRegistry();
                    return parsed;
                }
            }
        }
        catch
        {
            // 使用默认配置
        }

        return new AppSettings { LaunchAtStartup = IsStartupEnabledInRegistry() };
    }

    public static void Save(AppSettings settings)
    {
        try
        {
            var json = JsonSerializer.Serialize(settings, JsonOptions);
            File.WriteAllText(SettingsPath, json);
        }
        catch
        {
            // 忽略写入异常
        }
    }

    public static bool IsStartupEnabledInRegistry()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunRegistryPath, writable: false);
            return key?.GetValue(RunValueName) is string s && !string.IsNullOrWhiteSpace(s);
        }
        catch
        {
            return false;
        }
    }

    public static bool SetLaunchAtStartup(bool enable)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunRegistryPath, writable: true)
                            ?? Registry.CurrentUser.CreateSubKey(RunRegistryPath);
            if (key is null) return false;

            if (enable)
            {
                var exePath = Environment.ProcessPath;
                if (string.IsNullOrWhiteSpace(exePath)) return false;
                key.SetValue(RunValueName, $"\"{exePath}\" --minimized");
            }
            else
            {
                key.DeleteValue(RunValueName, throwOnMissingValue: false);
            }
            return true;
        }
        catch
        {
            return false;
        }
    }
}
