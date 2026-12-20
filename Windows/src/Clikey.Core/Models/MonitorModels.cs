using System.Text.Json.Serialization;

namespace Clikey.Core.Models;

/// <summary>
/// 按「本地日期 + 半小时槽位 + 键位」索引的聚合键
/// </summary>
public readonly record struct BucketKey(string Date, int Slot, string KeyCode);

/// <summary>
/// 按「本地日期 + 半小时槽位」索引的鼠标距离聚合键
/// </summary>
public readonly record struct DistanceBucketKey(string Date, int Slot);

/// <summary>
/// 内存聚合增量快照（只含计数与距离，绝不含顺序或明文）
/// </summary>
public sealed class MonitorDeltaSnapshot
{
    public Dictionary<BucketKey, int> KeyDeltas { get; } = new();
    public Dictionary<DistanceBucketKey, double> DistanceDeltas { get; } = new();

    public bool IsEmpty => KeyDeltas.Count == 0 && DistanceDeltas.Count == 0;

    public void AddKey(string date, int slot, string keyCode, int count = 1)
    {
        if (count <= 0) return;
        var key = new BucketKey(date, slot, keyCode);
        KeyDeltas[key] = KeyDeltas.TryGetValue(key, out var existing) ? existing + count : count;
    }

    public void AddDistance(string date, int slot, double pixels)
    {
        if (pixels <= 0) return;
        var key = new DistanceBucketKey(date, slot);
        DistanceDeltas[key] = DistanceDeltas.TryGetValue(key, out var existing) ? existing + pixels : pixels;
    }

    public void Merge(MonitorDeltaSnapshot other)
    {
        foreach (var (k, v) in other.KeyDeltas)
        {
            if (v <= 0) continue;
            KeyDeltas[k] = KeyDeltas.TryGetValue(k, out var existing) ? existing + v : v;
        }

        foreach (var (k, v) in other.DistanceDeltas)
        {
            if (v <= 0) continue;
            DistanceDeltas[k] = DistanceDeltas.TryGetValue(k, out var existing) ? existing + v : v;
        }
    }

    public MonitorDeltaSnapshot Clone()
    {
        var copy = new MonitorDeltaSnapshot();
        copy.Merge(this);
        return copy;
    }
}

/// <summary>
/// 监听配置项
/// </summary>
public readonly record struct InputMonitorConfig(
    bool TrackMouseDistance = false,
    bool IgnoreAutoRepeat = true
);

/// <summary>
/// 底层监听状态
/// </summary>
public enum MonitorState
{
    Stopped,
    Running,
    Error
}

/// <summary>
/// 单日统计汇总（用于年度热力图与按日趋势）
/// </summary>
public sealed record DailyTotalStat(
    string Date,
    int KeyboardCount,
    int MouseCount,
    double MousePixels)
{
    public int TotalCount => KeyboardCount + MouseCount;
}

/// <summary>
/// 已整合设备元信息（与 macOS 版 SyncedDeviceInfo 对齐）
/// </summary>
public sealed record SyncedDeviceInfo(
    string DeviceId,
    string DeviceName,
    string Platform,
    string LastSyncedAt)
{
    public string PlatformDisplayName => Platform.ToLowerInvariant() switch
    {
        "macos" => "macOS",
        "windows" => "Windows",
        "linux" => "Linux",
        _ => Platform
    };
}

/// <summary>
/// 跨设备同步 / 合并结果摘要
/// </summary>
public sealed record CrossDeviceSyncReport(
    int ImportedDevices,
    int MergedKeyRows,
    int MergedDistanceRows,
    bool ExportedOwnSnapshot);

/// <summary>
/// 跨设备单机同步快照（clikey-device-<deviceId>.json，与 macOS 端字段 100% 一致）
/// </summary>
public sealed class DeviceSyncSnapshot
{
    [JsonPropertyName("format_version")]
    public int FormatVersion { get; set; } = 1;

    [JsonPropertyName("device_id")]
    public string DeviceId { get; set; } = string.Empty;

    [JsonPropertyName("device_name")]
    public string DeviceName { get; set; } = string.Empty;

    [JsonPropertyName("platform")]
    public string Platform { get; set; } = "windows";

    [JsonPropertyName("exported_at")]
    public string ExportedAt { get; set; } = string.Empty;

    [JsonPropertyName("key_stats")]
    public List<DeviceKeyRecord> KeyStats { get; set; } = [];

    [JsonPropertyName("mouse_distance")]
    public List<DeviceDistanceRecord> MouseDistance { get; set; } = [];
}

public sealed class DeviceKeyRecord
{
    [JsonPropertyName("date")]
    public string Date { get; set; } = string.Empty;

    [JsonPropertyName("slot")]
    public int Slot { get; set; }

    [JsonPropertyName("key_code")]
    public string KeyCode { get; set; } = string.Empty;

    [JsonPropertyName("count")]
    public int Count { get; set; }
}

public sealed class DeviceDistanceRecord
{
    [JsonPropertyName("date")]
    public string Date { get; set; } = string.Empty;

    [JsonPropertyName("slot")]
    public int Slot { get; set; }

    [JsonPropertyName("pixels")]
    public double Pixels { get; set; }
}
