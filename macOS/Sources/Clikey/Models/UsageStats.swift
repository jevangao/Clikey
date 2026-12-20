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

/// 单日汇总点（用于全年 365 天活跃热力图与多日按天趋势图）
struct DailyTotalStat: Identifiable, Hashable, Sendable {
    let date: String
    let keyboardCount: Int
    let mouseCount: Int
    let mousePixels: Double

    var id: String { date }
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

/// 已整合设备元信息（跨设备同步展示）
struct SyncedDeviceInfo: Identifiable, Hashable, Codable, Sendable {
    let deviceId: String
    let deviceName: String
    let platform: String
    let lastSyncedAt: String

    var id: String { deviceId }

    var platformDisplayName: String {
        switch platform.lowercased() {
        case "macos": return "macOS"
        case "windows": return "Windows"
        case "linux": return "Linux"
        default: return platform
        }
    }
}

/// 跨设备单机增量/全量同步快照（clikey-device-<deviceId>.json，零冲突、双端 100% 互通）
struct DeviceSyncSnapshot: Codable, Sendable {
    struct KeyRecord: Codable, Sendable {
        let date: String
        let slot: Int
        let keyCode: String
        let count: Int

        enum CodingKeys: String, CodingKey {
            case date, slot
            case keyCode = "key_code"
            case count
        }
    }

    struct DistanceRecord: Codable, Sendable {
        let date: String
        let slot: Int
        let pixels: Double
    }

    let formatVersion: Int
    let deviceId: String
    let deviceName: String
    let platform: String
    let exportedAt: String
    let keyStats: [KeyRecord]
    let mouseDistance: [DistanceRecord]

    enum CodingKeys: String, CodingKey {
        case formatVersion = "format_version"
        case deviceId = "device_id"
        case deviceName = "device_name"
        case platform
        case exportedAt = "exported_at"
        case keyStats = "key_stats"
        case mouseDistance = "mouse_distance"
    }
}

/// 跨设备同步 / 合并结果摘要
struct CrossDeviceSyncReport: Sendable {
    let importedDevices: Int
    let mergedKeyRows: Int
    let mergedDistanceRows: Int
    let exportedOwnSnapshot: Bool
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

/// 菜单栏数字显示样式
enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case iconAndKeystrokes = "图标 + 今日敲击"
    case iconAndAllEvents = "图标 + 总交互"
    case iconOnly = "仅显示图标"

    var id: String { rawValue }
}

/// 热力图色阶缩放方式
enum HeatmapScaleMode: String, CaseIterable, Identifiable, Sendable {
    case logarithmic = "对数（均衡）"
    case linear = "线性（突出最高）"

    var id: String { rawValue }
}

// MARK: - 左右手与十指人体工学负载均衡分析（零额外采集，纯基于物理键位计算）

enum FingerZone: String, CaseIterable, Identifiable, Sendable {
    case leftPinky = "左小指"
    case leftRing = "左无名指"
    case leftMiddle = "左中指"
    case leftIndex = "左食指"
    case thumbs = "双拇指"
    case rightIndex = "右食指"
    case rightMiddle = "右中指"
    case rightRing = "右无名指"
    case rightPinky = "右小指"

    var id: String { rawValue }

    var isLeftHand: Bool {
        switch self {
        case .leftPinky, .leftRing, .leftMiddle, .leftIndex: return true
        default: return false
        }
    }

    var isRightHand: Bool {
        switch self {
        case .rightIndex, .rightMiddle, .rightRing, .rightPinky: return true
        default: return false
        }
    }

    var shortLabel: String {
        switch self {
        case .leftPinky: return "L小"
        case .leftRing: return "L无名"
        case .leftMiddle: return "L中"
        case .leftIndex: return "L食"
        case .thumbs: return "拇指"
        case .rightIndex: return "R食"
        case .rightMiddle: return "R中"
        case .rightRing: return "R无名"
        case .rightPinky: return "R小"
        }
    }
}

struct FingerLoadItem: Identifiable, Hashable, Sendable {
    let zone: FingerZone
    let count: Int
    let ratio: Double

    var id: String { zone.rawValue }
}

struct ErgonomicsSummary: Equatable, Sendable {
    let leftHandCount: Int
    let rightHandCount: Int
    let thumbCount: Int
    let fingerLoads: [FingerLoadItem]
    let totalClassified: Int
    let insightNote: String

    var leftHandRatio: Double {
        let denom = max(leftHandCount + rightHandCount, 1)
        return Double(leftHandCount) / Double(denom)
    }

    var rightHandRatio: Double {
        let denom = max(leftHandCount + rightHandCount, 1)
        return Double(rightHandCount) / Double(denom)
    }

    static let empty = ErgonomicsSummary(
        leftHandCount: 0,
        rightHandCount: 0,
        thumbCount: 0,
        fingerLoads: FingerZone.allCases.map { FingerLoadItem(zone: $0, count: 0, ratio: 0) },
        totalClassified: 0,
        insightNote: "开始打字后将自动分析左右手与手指负载均衡"
    )

    static func compute(from keyCounts: [String: Int]) -> ErgonomicsSummary {
        var buckets: [FingerZone: Int] = [:]
        var left = 0
        var right = 0
        var thumbs = 0

        for (keyCode, count) in keyCounts where count > 0 {
            guard let zone = fingerZone(for: keyCode) else { continue }
            buckets[zone, default: 0] += count
            if zone == .thumbs {
                thumbs += count
            } else if zone.isLeftHand {
                left += count
            } else if zone.isRightHand {
                right += count
            }
        }

        let total = left + right + thumbs
        guard total > 0 else { return .empty }

        let items = FingerZone.allCases.map { zone in
            let c = buckets[zone] ?? 0
            return FingerLoadItem(zone: zone, count: c, ratio: Double(c) / Double(total))
        }

        let lrTotal = max(left + right, 1)
        let leftPct = Int((Double(left) / Double(lrTotal) * 100.0).rounded())
        let rightPct = 100 - leftPct
        let leftPinkyRatio = Double(buckets[.leftPinky] ?? 0) / Double(total)
        let rightPinkyRatio = Double(buckets[.rightPinky] ?? 0) / Double(total)

        let note: String
        if leftPinkyRatio >= 0.22 {
            note = "左小指负载较高（\(Int(leftPinkyRatio * 100))%），多来自 Shift/Tab/Ctrl/Caps，注意放松手腕"
        } else if rightPinkyRatio >= 0.24 {
            note = "右小指负载较高（\(Int(rightPinkyRatio * 100))%），退格与回车较频繁，可适当活动手指"
        } else if abs(leftPct - rightPct) >= 24 {
            let heavySide = leftPct > rightPct ? "左手" : "右手"
            note = "\(heavySide)承担了 \(max(leftPct, rightPct))% 的非空格敲击，存在轻微单手偏重"
        } else {
            note = "左右手分工较均衡（左 \(leftPct)% / 右 \(rightPct)%），节奏良好"
        }

        return ErgonomicsSummary(
            leftHandCount: left,
            rightHandCount: right,
            thumbCount: thumbs,
            fingerLoads: items,
            totalClassified: total,
            insightNote: note
        )
    }

    private static func fingerZone(for keyCode: String) -> FingerZone? {
        switch keyCode {
        case "Escape", "Backquote", "Digit1", "Tab", "KeyQ", "CapsLock", "KeyA", "ShiftLeft", "KeyZ", "Fn", "ControlLeft", "F1", "F2":
            return .leftPinky
        case "Digit2", "KeyW", "KeyS", "KeyX", "OptionLeft", "AltLeft", "F3":
            return .leftRing
        case "Digit3", "KeyE", "KeyD", "KeyC", "F4":
            return .leftMiddle
        case "Digit4", "Digit5", "KeyR", "KeyT", "KeyF", "KeyG", "KeyV", "KeyB", "F5", "F6":
            return .leftIndex
        case "Space", "CommandLeft", "CommandRight", "MetaLeft", "MetaRight":
            return .thumbs
        case "Digit6", "Digit7", "KeyY", "KeyU", "KeyH", "KeyJ", "KeyN", "KeyM", "F7", "F8":
            return .rightIndex
        case "Digit8", "KeyI", "KeyK", "Comma", "F9":
            return .rightMiddle
        case "Digit9", "KeyO", "KeyL", "Period", "OptionRight", "AltRight", "F10":
            return .rightRing
        case "Digit0", "Minus", "Equal", "Backspace", "ForwardDelete", "KeyP", "BracketLeft", "BracketRight",
             "Backslash", "Semicolon", "Quote", "Enter", "Slash", "ShiftRight", "ControlRight", "ContextMenu",
             "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "PageUp", "PageDown",
             "Insert", "PrintScreen", "ScrollLock", "Pause", "NumLock",
             "Numpad0", "Numpad1", "Numpad2", "Numpad3", "Numpad4", "Numpad5",
             "Numpad6", "Numpad7", "Numpad8", "Numpad9", "NumpadAdd", "NumpadSubtract",
             "NumpadMultiply", "NumpadDivide", "NumpadDecimal", "NumpadEnter", "NumpadEqual",
             "F11", "F12", "F13", "F14", "F15", "F16", "F17", "F18", "F19":
            return .rightPinky
        default:
            return nil
        }
    }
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
    let ergonomics: ErgonomicsSummary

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

        self.ergonomics = ErgonomicsSummary.compute(from: keyCounts)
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

    /// 有效活跃半小时段数（估算活跃时长，每活跃 30 分钟槽位按 0.5h 计）
    var activeHalfHourSlots: Int {
        halfHourBuckets.reduce(0) { $0 + ($1.totalCount > 0 ? 1 : 0) }
    }

    /// 获取某键位（含跨平台等价别名）的有效总次数
    func effectiveKeyCount(for keyCode: String) -> Int {
        EventKey.effectiveCount(in: keyCounts, for: keyCode)
    }

    /// 获取某个指定按键（含跨平台别名）按小时聚合的分布
    func hourlyDistribution(for keyCode: String) -> [TimeBucketStat] {
        let primarySlots = keySlotCounts[keyCode] ?? [:]
        let aliasSlots = EventKey.crossPlatformAlias(for: keyCode).flatMap { keySlotCounts[$0] } ?? [:]
        return (0..<24).map { hour in
            let s1 = hour * 2
            let s2 = hour * 2 + 1
            let c = (primarySlots[s1] ?? 0) + (primarySlots[s2] ?? 0) + (aliasSlots[s1] ?? 0) + (aliasSlots[s2] ?? 0)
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
