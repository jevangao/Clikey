using Clikey.Core.Models;

namespace Clikey.Core.Services;

/// <summary>
/// 将已落盘的 UsageSummary 基线与内存未落盘增量无闪烁合并
/// </summary>
public static class SummaryMerger
{
    public static UsageSummary Merge(
        UsageSummary baseline,
        MonitorDeltaSnapshot delta,
        IReadOnlySet<string>? allowedDates)
    {
        if (delta.IsEmpty) return baseline;

        var keyCounts = new Dictionary<string, int>(baseline.KeyCounts, StringComparer.Ordinal);
        var mouseLeft = baseline.MouseLeftClicks;
        var mouseRight = baseline.MouseRightClicks;
        var mouseMiddle = baseline.MouseMiddleClicks;
        var mouseOther = baseline.MouseOtherClicks;
        var mouseScroll = baseline.MouseScrolls;
        var totalPixels = baseline.MouseDistancePixels;

        var keySlotCounts = new Dictionary<string, Dictionary<int, int>>(StringComparer.Ordinal);
        foreach (var (k, slots) in baseline.KeySlotCounts)
        {
            keySlotCounts[k] = new Dictionary<int, int>(slots);
        }

        var slotKeyboard = baseline.HalfHourBuckets.Select(b => b.KeyboardCount).ToArray();
        var slotMouse = baseline.HalfHourBuckets.Select(b => b.MouseCount).ToArray();
        var slotPixels = baseline.HalfHourBuckets.Select(b => b.MousePixels).ToArray();

        var changed = false;

        foreach (var (bucket, count) in delta.KeyDeltas)
        {
            if (count <= 0) continue;
            if (allowedDates is not null && !allowedDates.Contains(bucket.Date)) continue;
            if (bucket.Slot < 0 || bucket.Slot >= 48) continue;

            changed = true;
            if (EventKey.IsMouseKey(bucket.KeyCode))
            {
                slotMouse[bucket.Slot] += count;
                switch (bucket.KeyCode)
                {
                    case EventKey.LeftClick: mouseLeft += count; break;
                    case EventKey.RightClick: mouseRight += count; break;
                    case EventKey.MiddleClick: mouseMiddle += count; break;
                    case EventKey.OtherClick: mouseOther += count; break;
                    case EventKey.Scroll: mouseScroll += count; break;
                }
            }
            else
            {
                slotKeyboard[bucket.Slot] += count;
                keyCounts[bucket.KeyCode] = keyCounts.TryGetValue(bucket.KeyCode, out var c) ? c + count : count;

                if (!keySlotCounts.TryGetValue(bucket.KeyCode, out var slotsMap))
                {
                    slotsMap = new Dictionary<int, int>();
                    keySlotCounts[bucket.KeyCode] = slotsMap;
                }
                slotsMap[bucket.Slot] = slotsMap.TryGetValue(bucket.Slot, out var sc) ? sc + count : count;
            }
        }

        foreach (var (bucket, pixels) in delta.DistanceDeltas)
        {
            if (pixels <= 0) continue;
            if (allowedDates is not null && !allowedDates.Contains(bucket.Date)) continue;
            if (bucket.Slot < 0 || bucket.Slot >= 48) continue;

            changed = true;
            slotPixels[bucket.Slot] += pixels;
            totalPixels += pixels;
        }

        if (!changed) return baseline;

        var buckets = new TimeBucketStat[48];
        for (var slot = 0; slot < 48; slot++)
        {
            buckets[slot] = new TimeBucketStat(
                slot,
                DateSlotHelper.HalfHourLabel(slot),
                slotKeyboard[slot],
                slotMouse[slot],
                slotPixels[slot]);
        }

        var readonlySlotMap = keySlotCounts.ToDictionary(
            kv => kv.Key,
            kv => (IReadOnlyDictionary<int, int>)kv.Value,
            StringComparer.Ordinal);

        return new UsageSummary(
            keyCounts,
            mouseLeft,
            mouseRight,
            mouseMiddle,
            mouseOther,
            mouseScroll,
            totalPixels,
            buckets,
            readonlySlotMap);
    }
}
