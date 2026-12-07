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
