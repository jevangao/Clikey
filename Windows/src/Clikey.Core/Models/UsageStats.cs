using System.Globalization;

namespace Clikey.Core.Models;

/// <summary>
/// 单个时间槽（0..47 半小时，或 0..23 小时）的统计点
/// </summary>
public sealed record TimeBucketStat(
    int Index,
    string Label,
    int KeyboardCount,
    int MouseCount,
    double MousePixels)
{
    public int TotalCount => KeyboardCount + MouseCount;
}

/// <summary>
/// Top 按键条目
/// </summary>
public sealed record KeyRankItem(
    string KeyCode,
    string DisplayName,
    int Count,
    double Ratio);

/// <summary>
/// 统计范围模式
/// </summary>
public enum StatsDateScope
{
    SingleDay,
    Last7Days,
    Last30Days,
    AllTime
}

public static class StatsDateScopeExtensions
{
    public static string DisplayLabel(this StatsDateScope scope) => scope switch
    {
        StatsDateScope.SingleDay => "单日",
        StatsDateScope.Last7Days => "近 7 天",
        StatsDateScope.Last30Days => "近 30 天",
        StatsDateScope.AllTime => "全部历史",
        _ => "单日"
    };
}

/// <summary>
/// 时段粒度
/// </summary>
public enum TimeGranularity
{
    Hourly,
    HalfHourly
}

/// <summary>
/// 热力图色阶缩放方式
/// </summary>
public enum HeatmapScaleMode
{
    Logarithmic,
    Linear
}

/// <summary>
/// 聚合后的统计快照（预计算派生字段，避免 UI 滚动/刷新时重复遍历排序）
/// </summary>
public sealed class UsageSummary
{
    public IReadOnlyDictionary<string, int> KeyCounts { get; }
    public int MouseLeftClicks { get; }
    public int MouseRightClicks { get; }
    public int MouseMiddleClicks { get; }
    public int MouseOtherClicks { get; }
    public int MouseScrolls { get; }
    public double MouseDistancePixels { get; }
    public IReadOnlyList<TimeBucketStat> HalfHourBuckets { get; }
    public IReadOnlyDictionary<string, IReadOnlyDictionary<int, int>> KeySlotCounts { get; }

    public int TotalKeystrokes { get; }
    public int MaxKeyCount { get; }
    public int TriggeredKeyCount { get; }
    public IReadOnlyList<TimeBucketStat> HourlyBuckets { get; }
    public TimeBucketStat? PeakHourBucket { get; }
    public IReadOnlyList<KeyRankItem> CachedTopKeys { get; }

    public int TotalMouseClicks => MouseLeftClicks + MouseRightClicks + MouseMiddleClicks + MouseOtherClicks;
    public int TotalMouseActions => TotalMouseClicks + MouseScrolls;
    public int TotalAllEvents => TotalKeystrokes + TotalMouseActions;

    /// <summary>
    /// 估算鼠标移动米数（与 macOS 版保持一致换算比例 ~4330 px/m）
    /// </summary>
    public double EstimatedMouseMeters => MouseDistancePixels / 4330.0;

    public static UsageSummary Empty { get; } = new(
        new Dictionary<string, int>(),
        0, 0, 0, 0, 0, 0,
        Enumerable.Range(0, 48)
            .Select(slot => new TimeBucketStat(slot, DateSlotHelper.HalfHourLabel(slot), 0, 0, 0))
            .ToArray(),
        new Dictionary<string, IReadOnlyDictionary<int, int>>());

    public UsageSummary(
        IReadOnlyDictionary<string, int> keyCounts,
        int mouseLeftClicks,
        int mouseRightClicks,
        int mouseMiddleClicks,
        int mouseOtherClicks,
        int mouseScrolls,
        double mouseDistancePixels,
        IReadOnlyList<TimeBucketStat> halfHourBuckets,
        IReadOnlyDictionary<string, IReadOnlyDictionary<int, int>> keySlotCounts)
    {
        KeyCounts = keyCounts;
        MouseLeftClicks = mouseLeftClicks;
        MouseRightClicks = mouseRightClicks;
        MouseMiddleClicks = mouseMiddleClicks;
        MouseOtherClicks = mouseOtherClicks;
        MouseScrolls = mouseScrolls;
        MouseDistancePixels = mouseDistancePixels;
        HalfHourBuckets = halfHourBuckets;
        KeySlotCounts = keySlotCounts;

        var totalKeys = 0;
        var maxKey = 0;
        var triggered = 0;
        foreach (var count in keyCounts.Values)
        {
            if (count <= 0) continue;
            totalKeys += count;
            triggered++;
            if (count > maxKey) maxKey = count;
        }

        TotalKeystrokes = totalKeys;
        MaxKeyCount = maxKey;
        TriggeredKeyCount = triggered;

        var hourly = new TimeBucketStat[24];
        TimeBucketStat? peak = null;
        for (var hour = 0; hour < 24; hour++)
        {
            var s1 = halfHourBuckets[hour * 2];
            var s2 = halfHourBuckets[hour * 2 + 1];
            var bucket = new TimeBucketStat(
                hour,
                $"{hour:D2}:00",
                s1.KeyboardCount + s2.KeyboardCount,
                s1.MouseCount + s2.MouseCount,
                s1.MousePixels + s2.MousePixels);
            hourly[hour] = bucket;
            if (bucket.TotalCount > 0 && (peak is null || bucket.TotalCount > peak.TotalCount))
            {
                peak = bucket;
            }
        }

        HourlyBuckets = hourly;
        PeakHourBucket = peak;

        var denom = Math.Max(totalKeys, 1);
        CachedTopKeys = keyCounts
            .Where(kv => kv.Value > 0)
            .OrderByDescending(kv => kv.Value)
            .ThenBy(kv => kv.Key, StringComparer.Ordinal)
            .Take(12)
            .Select(kv => new KeyRankItem(
                kv.Key,
                EventKey.DisplayName(kv.Key),
                kv.Value,
                (double)kv.Value / denom))
            .ToArray();
    }

    /// <summary>
    /// 获取某个指定按键（含跨平台别名）按小时聚合的 24 小时分布
    /// </summary>
    public IReadOnlyList<TimeBucketStat> HourlyDistribution(string keyCode)
    {
        KeySlotCounts.TryGetValue(keyCode, out var primarySlots);
        IReadOnlyDictionary<int, int>? aliasSlots = null;
        var alias = EventKey.CrossPlatformAlias(keyCode);
        if (alias is not null)
        {
            KeySlotCounts.TryGetValue(alias, out aliasSlots);
        }

        var result = new TimeBucketStat[24];
        for (var hour = 0; hour < 24; hour++)
        {
            var s1 = hour * 2;
            var s2 = hour * 2 + 1;
            var count = 0;
            if (primarySlots is not null)
            {
                if (primarySlots.TryGetValue(s1, out var c1)) count += c1;
                if (primarySlots.TryGetValue(s2, out var c2)) count += c2;
            }
            if (aliasSlots is not null)
            {
                if (aliasSlots.TryGetValue(s1, out var a1)) count += a1;
                if (aliasSlots.TryGetValue(s2, out var a2)) count += a2;
            }

            result[hour] = new TimeBucketStat(hour, $"{hour:D2}:00", count, 0, 0);
        }

        return result;
    }

    public IReadOnlyList<KeyRankItem> TopKeys(int limit = 10) =>
        CachedTopKeys.Take(limit).ToArray();
}

/// <summary>
/// 日期与半小时槽位工具（与 macOS 版保持 yyyy-MM-dd 与 0..47 槽位完全一致）
/// </summary>
public static class DateSlotHelper
{
    public static string DayString(DateTime? date = null) =>
        (date ?? DateTime.Now).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    public static DateTime? ParseDay(string dayString) =>
        DateTime.TryParseExact(dayString, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var dt)
            ? dt
            : null;

    public static int HalfHourSlot(DateTime? date = null)
    {
        var dt = date ?? DateTime.Now;
        var slot = dt.Hour * 2 + (dt.Minute >= 30 ? 1 : 0);
        return Math.Clamp(slot, 0, 47);
    }

    public static string HalfHourLabel(int slot)
    {
        var hour = slot / 2;
        var minute = (slot % 2) * 30;
        return $"{hour:D2}:{minute:D2}";
    }

    public static IReadOnlyList<string> DateStrings(int lastDays, DateTime? endingAt = null)
    {
        var end = (endingAt ?? DateTime.Now).Date;
        var result = new List<string>(lastDays);
        for (var offset = 0; offset < lastDays; offset++)
        {
            result.Add(DayString(end.AddDays(-offset)));
        }
        return result;
    }
}
