import Foundation

/// 单个时间槽（0..47 半小时，或 0..23 小时）的统计点
struct TimeBucketStat: Identifiable, Hashable, Sendable {
    let id: Int
    /// 槽位序号：按小时模式为 0..23，按半小时模式为 0..47
    let index: Int
    let label: String
    let keyboardCount: Int
    let mouseCount: Int
    let mousePixels: Double

    var totalCount: Int { keyboardCount + mouseCount }
}

/// Top 按键条目
struct KeyRankItem: Identifiable, Hashable, Sendable {
    let id: String
    let keyCode: String
    let displayName: String
    let count: Int
    let ratio: Double
}

/// 统计范围模式
enum StatsDateScope: String, CaseIterable, Identifiable, Sendable {
    case singleDay = "单日"
    case last7Days = "近 7 天"
    case last30Days = "近 30 天"
    case allTime = "全部历史"

    var id: String { rawValue }
}

/// 时段粒度
enum TimeGranularity: String, CaseIterable, Identifiable, Sendable {
    case hourly = "按小时"
    case halfHourly = "按半小时"

    var id: String { rawValue }
}

/// 热力图色阶缩放方式
enum HeatmapScaleMode: String, CaseIterable, Identifiable, Sendable {
    case logarithmic = "对数（均衡）"
    case linear = "线性（突出最高）"

    var id: String { rawValue }
}

/// 聚合后的统计快照（预计算常用派生字段，避免 SwiftUI 滚动/刷新时重复排序遍历）
struct UsageSummary: Equatable, Sendable {
    /// 每个按键（仅键盘）的累计次数
    let keyCounts: [String: Int]
    /// 鼠标各事件累计次数
    let mouseLeftClicks: Int
    let mouseRightClicks: Int
    let mouseMiddleClicks: Int
    let mouseOtherClicks: Int
    let mouseScrolls: Int
    /// 鼠标累计移动像素（默认不开启监听）
    let mouseDistancePixels: Double
    /// 48 个半小时槽位原始统计（0..47）
    let halfHourBuckets: [TimeBucketStat]
    /// 按键在各半小时槽位的明细（支持点击某个键查看其时段分布）
    let keySlotCounts: [String: [Int: Int]]

    // 预计算缓存字段
    let totalKeystrokes: Int
    let maxKeyCount: Int
    let triggeredKeyCount: Int
    let hourlyBuckets: [TimeBucketStat]
    let peakHourBucket: TimeBucketStat?
    let cachedTopKeys: [KeyRankItem]

    init(
        keyCounts: [String: Int],
        mouseLeftClicks: Int,
        mouseRightClicks: Int,
        mouseMiddleClicks: Int,
        mouseOtherClicks: Int,
        mouseScrolls: Int,
        mouseDistancePixels: Double,
        halfHourBuckets: [TimeBucketStat],
        keySlotCounts: [String: [Int: Int]]
    ) {
        self.keyCounts = keyCounts
        self.mouseLeftClicks = mouseLeftClicks
        self.mouseRightClicks = mouseRightClicks
        self.mouseMiddleClicks = mouseMiddleClicks
        self.mouseOtherClicks = mouseOtherClicks
        self.mouseScrolls = mouseScrolls
        self.mouseDistancePixels = mouseDistancePixels
        self.halfHourBuckets = halfHourBuckets
        self.keySlotCounts = keySlotCounts

        var totalKeys = 0
        var maxKey = 0
        var triggered = 0
        for count in keyCounts.values where count > 0 {
            totalKeys += count
            triggered += 1
            if count > maxKey { maxKey = count }
        }
        self.totalKeystrokes = totalKeys
        self.maxKeyCount = maxKey
        self.triggeredKeyCount = triggered

        let hourly: [TimeBucketStat] = (0..<24).map { hour in
            let s1 = halfHourBuckets[hour * 2]
            let s2 = halfHourBuckets[hour * 2 + 1]
            return TimeBucketStat(
                id: hour,
                index: hour,
                label: String(format: "%02d:00", hour),
                keyboardCount: s1.keyboardCount + s2.keyboardCount,
                mouseCount: s1.mouseCount + s2.mouseCount,
                mousePixels: s1.mousePixels + s2.mousePixels
            )
        }
        self.hourlyBuckets = hourly
        self.peakHourBucket = hourly.max(by: { $0.totalCount < $1.totalCount }).flatMap { $0.totalCount > 0 ? $0 : nil }

        let denom = max(totalKeys, 1)
        self.cachedTopKeys = keyCounts
            .filter { $0.value > 0 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(12)
            .map { key, count in
                KeyRankItem(
                    id: key,
                    keyCode: key,
                    displayName: EventKey.displayName(for: key),
                    count: count,
                    ratio: Double(count) / Double(denom)
                )
            }
    }

    static let empty = UsageSummary(
        keyCounts: [:],
        mouseLeftClicks: 0,
        mouseRightClicks: 0,
        mouseMiddleClicks: 0,
        mouseOtherClicks: 0,
        mouseScrolls: 0,
        mouseDistancePixels: 0,
        halfHourBuckets: (0..<48).map { slot in
            TimeBucketStat(
                id: slot,
                index: slot,
                label: DateSlotHelper.halfHourLabel(slot),
                keyboardCount: 0,
                mouseCount: 0,
                mousePixels: 0
            )
        },
        keySlotCounts: [:]
    )

    var totalMouseClicks: Int {
        mouseLeftClicks + mouseRightClicks + mouseMiddleClicks + mouseOtherClicks
    }

    var totalMouseActions: Int {
        totalMouseClicks + mouseScrolls
    }

    var totalAllEvents: Int {
        totalKeystrokes + totalMouseActions
    }

    /// 估算鼠标移动米数（按典型 macOS 逻辑点约 110 PPI / ~43.3 pt/cm 粗略换算）
    var estimatedMouseMeters: Double {
        mouseDistancePixels / 4330.0
    }

    /// 获取某个指定按键按小时聚合的分布
    func hourlyDistribution(for keyCode: String) -> [TimeBucketStat] {
        let slots = keySlotCounts[keyCode] ?? [:]
        return (0..<24).map { hour in
            let c = (slots[hour * 2] ?? 0) + (slots[hour * 2 + 1] ?? 0)
            return TimeBucketStat(
                id: hour,
                index: hour,
                label: String(format: "%02d:00", hour),
                keyboardCount: c,
                mouseCount: 0,
                mousePixels: 0
            )
        }
    }

    /// Top N 常用按键（直接复用预计算排序结果）
    func topKeys(limit: Int = 10) -> [KeyRankItem] {
        Array(cachedTopKeys.prefix(limit))
    }
}

/// 日期与半小时槽位工具
enum DateSlotHelper {
    private static let formatterLock = NSLock()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar.current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayString(for date: Date = Date()) -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return dayFormatter.string(from: date)
    }

    static func dayAndSlot(for date: Date = Date()) -> (day: String, slot: Int) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: date)
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let slot = max(0, min(47, hour * 2 + (minute >= 30 ? 1 : 0)))

        formatterLock.lock()
        let day = dayFormatter.string(from: date)
        formatterLock.unlock()
        return (day, slot)
    }

    static func date(from dayString: String) -> Date? {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return dayFormatter.date(from: dayString)
    }

    /// 返回当前时间对应的半小时槽位 (0..47)
    static func halfHourSlot(for date: Date = Date()) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        return max(0, min(47, hour * 2 + (minute >= 30 ? 1 : 0)))
    }

    static func halfHourLabel(_ slot: Int) -> String {
        let hour = slot / 2
        let minute = (slot % 2) * 30
        return String(format: "%02d:%02d", hour, minute)
    }

    static func dateStrings(lastDays count: Int, endingAt endDate: Date = Date()) -> [String] {
        let cal = Calendar.current
        return (0..<count).compactMap { offset in
            guard let d = cal.date(byAdding: .day, value: -offset, to: endDate) else { return nil }
            return dayString(for: d)
        }
    }
}
