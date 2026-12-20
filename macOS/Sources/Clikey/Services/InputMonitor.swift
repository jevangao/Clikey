import Foundation
import CoreGraphics

/// 按「本地日期 + 半小时槽位 + 键位」索引的聚合键
struct BucketKey: Hashable, Sendable {
    let date: String
    let slot: Int
    let keyCode: String
}

/// 按「本地日期 + 半小时槽位」索引的鼠标距离聚合键
struct DistanceBucketKey: Hashable, Sendable {
    let date: String
    let slot: Int
}

/// 内存聚合增量快照（只含计数与距离，绝不含顺序或明文）
struct MonitorDeltaSnapshot: Sendable {
    var keyDeltas: [BucketKey: Int] = [:]
    var distanceDeltas: [DistanceBucketKey: Double] = [:]

    var isEmpty: Bool {
        keyDeltas.isEmpty && distanceDeltas.isEmpty
    }

    mutating func merge(_ other: MonitorDeltaSnapshot) {
        for (k, v) in other.keyDeltas {
            keyDeltas[k, default: 0] += v
        }
        for (k, v) in other.distanceDeltas {
            distanceDeltas[k, default: 0] += v
        }
    }
}

/// 监听配置项
struct InputMonitorConfig: Equatable, Sendable {
    /// 是否统计鼠标移动距离（默认关闭以省电）
    var trackMouseDistance: Bool = false
    /// 是否忽略按住按键不放产生的系统自动重复事件（默认开启）
    var ignoreAutoRepeat: Bool = true
}

private struct SendableBox<T>: @unchecked Sendable {
    let value: T
}

/// 基于只读 CGEventTap 的全局键鼠监听器
///
/// 隐私保证：
/// - 仅以 `.listenOnly` 模式运行，绝不拦截或修改任何系统输入。
/// - 仅提取硬件虚拟键码 (CGKeyCode) 与鼠标按键类型，直接累加计数，不记录按键顺序与字符。
final class InputMonitor: @unchecked Sendable {
    enum State: Equatable, Sendable {
        case stopped
        case running
        case permissionRequired
    }

    private let bufferLock = NSLock()
    private var delta = MonitorDeltaSnapshot()
    private var lastModifierFlags: CGEventFlags = []
    private var lastContinuousScrollTime: CFAbsoluteTime = 0
    private var lastMouseLocation: CGPoint?
    private var config = InputMonitorConfig()
    private var pausedFlag: Bool = false
    private var cachedMinuteBucket: Int64 = -1
    private var cachedDayString: String = ""
    private var cachedSlot: Int = 0
    private var cachedTzOffset: Int = TimeZone.current.secondsFromGMT()

    private let tapLock = NSLock()
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var runLoop: CFRunLoop?
    private var thread: Thread?
    private var currentState: State = .stopped
    private let permissionCheck: @Sendable () -> Bool

    init(permissionCheck: @escaping @Sendable () -> Bool = { PermissionManager.hasRequiredMonitoringPermission }) {
        self.permissionCheck = permissionCheck
    }

    var state: State {
        tapLock.lock()
        defer { tapLock.unlock() }
        return currentState
    }

    var isPaused: Bool {
        get {
            bufferLock.lock()
            defer { bufferLock.unlock() }
            return pausedFlag
        }
        set {
            bufferLock.lock()
            pausedFlag = newValue
            bufferLock.unlock()
        }
    }

    /// 更新监听配置；当鼠标移动开关变化且当前处于运行状态时自动重建事件掩码
    @discardableResult
    func updateConfig(_ newConfig: InputMonitorConfig) -> State {
        bufferLock.lock()
        let needsRestart = config.trackMouseDistance != newConfig.trackMouseDistance
        config = newConfig
        if !newConfig.trackMouseDistance {
            lastMouseLocation = nil
        }
        bufferLock.unlock()

        if needsRestart && state == .running {
            stop()
            return start()
        }
        return state
    }

    /// 启动后台事件监听线程
    @discardableResult
    func start() -> State {
        if state == .running {
            if permissionCheck() {
                return .running
            }
            stop()
            tapLock.lock()
            currentState = .permissionRequired
            tapLock.unlock()
            return .permissionRequired
        }

        // 在现代 macOS 上，若缺少「输入监控」权限，CGEvent.tapCreate(.listenOnly)
        // 仍可能返回非 nil 的降级监听器（仅回调鼠标事件，静默丢弃所有键盘事件）。
        // 因此启动前必须强制校验 CGPreflightListenEventAccess()。
        guard permissionCheck() else {
            tapLock.lock()
            currentState = .permissionRequired
            tapLock.unlock()
            return .permissionRequired
        }

        bufferLock.lock()
        let trackMouseDistance = config.trackMouseDistance
        bufferLock.unlock()

        let mask = buildEventMask(trackMouseDistance: trackMouseDistance)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let createdTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { proxy, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<InputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
                monitor.handleEvent(proxy: proxy, type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: selfPtr
        ) else {
            tapLock.lock()
            currentState = .permissionRequired
            tapLock.unlock()
            return .permissionRequired
        }

        let createdSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0)
        let tapBox = SendableBox(value: createdTap)
        let sourceBox = SendableBox(value: createdSource)
        let readySemaphore = DispatchSemaphore(value: 0)

        let worker = Thread { [weak self] in
            guard let self, let source = sourceBox.value else {
                readySemaphore.signal()
                return
            }
            let rl = CFRunLoopGetCurrent()
            CFRunLoopAddSource(rl, source, .commonModes)
            CGEvent.tapEnable(tap: tapBox.value, enable: true)

            self.tapLock.lock()
            self.runLoop = rl
            self.currentState = .running
            self.tapLock.unlock()
            readySemaphore.signal()

            CFRunLoopRun()

            CFRunLoopRemoveSource(rl, source, .commonModes)
            CFMachPortInvalidate(tapBox.value)
        }
        worker.name = "com.clikey.input-monitor"
        worker.qualityOfService = .utility

        tapLock.lock()
        self.tap = createdTap
        self.runLoopSource = createdSource
        self.thread = worker
        tapLock.unlock()

        worker.start()
        readySemaphore.wait()
        return state
    }

    /// 停止事件监听并清理 RunLoop 资源
    func stop() {
        tapLock.lock()
        let existingTap = self.tap
        let existingRL = self.runLoop
        self.tap = nil
        self.runLoopSource = nil
        self.runLoop = nil
        self.thread = nil
        self.currentState = .stopped
        tapLock.unlock()

        if let existingTap {
            CGEvent.tapEnable(tap: existingTap, enable: false)
        }
        if let existingRL {
            CFRunLoopStop(existingRL)
        }

        bufferLock.lock()
        lastMouseLocation = nil
        bufferLock.unlock()
    }

    /// 系统休眠唤醒后主动校验并重新激活 CGEventTap，防止静默失效
    @discardableResult
    func ensureRunningAfterWake() -> State {
        guard permissionCheck() else {
            stop()
            tapLock.lock()
            currentState = .permissionRequired
            tapLock.unlock()
            return .permissionRequired
        }

        tapLock.lock()
        let existingTap = self.tap
        let running = (self.currentState == .running)
        tapLock.unlock()

        bufferLock.lock()
        lastMouseLocation = nil
        cachedMinuteBucket = -1
        bufferLock.unlock()

        if running, let existingTap {
            if !CGEvent.tapIsEnabled(tap: existingTap) {
                CGEvent.tapEnable(tap: existingTap, enable: true)
            }
            return .running
        }
        return start()
    }

    /// 查看当前未落盘的增量（不清空缓冲，用于 UI 实时展示）
    func peekPendingSnapshot() -> MonitorDeltaSnapshot {
        bufferLock.lock()
        defer { bufferLock.unlock() }
        return delta
    }

    /// 原子取出并清空内存缓冲增量（用于定时批量写入 SQLite）
    func drainPendingSnapshot() -> MonitorDeltaSnapshot {
        bufferLock.lock()
        defer { bufferLock.unlock() }
        let current = delta
        delta = MonitorDeltaSnapshot()
        return current
    }

    deinit {
        stop()
    }

    // MARK: - 私有事件处理

    private func buildEventMask(trackMouseDistance: Bool) -> CGEventMask {
        var events: [CGEventType] = [
            .keyDown,
            .flagsChanged,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
            .scrollWheel
        ]
        if trackMouseDistance {
            events.append(contentsOf: [.mouseMoved, .leftMouseDragged, .rightMouseDragged])
        }
        return events.reduce(CGEventMask(0)) { partial, type in
            partial | (CGEventMask(1) << type.rawValue)
        }
    }

    private func handleEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) {
        // 如果系统超时或唤醒后临时禁用了 tap，在权限仍有效时立即自动恢复
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            guard permissionCheck() else {
                tapLock.lock()
                currentState = .permissionRequired
                tapLock.unlock()
                return
            }
            tapLock.lock()
            let existingTap = self.tap
            tapLock.unlock()
            if let existingTap {
                CGEvent.tapEnable(tap: existingTap, enable: true)
            }
            return
        }

        bufferLock.lock()
        defer { bufferLock.unlock() }

        guard !pausedFlag else { return }

        switch type {
        case .keyDown:
            if config.ignoreAutoRepeat {
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                if isRepeat { return }
            }
            let rawKeyCode = UInt16(clamping: event.getIntegerValueField(.keyboardEventKeycode))
            let keyName = EventKey.from(cgKeyCode: rawKeyCode)
            let (day, slot) = currentDayAndSlotLocked()
            delta.keyDeltas[BucketKey(date: day, slot: slot, keyCode: keyName), default: 0] += 1

        case .flagsChanged:
            let rawKeyCode = UInt16(clamping: event.getIntegerValueField(.keyboardEventKeycode))
            let newFlags = event.flags
            let oldFlags = lastModifierFlags
            lastModifierFlags = newFlags

            guard let mask = EventKey.modifierFlagMask(for: rawKeyCode) else { return }
            let wasPressed = oldFlags.contains(mask)
            let isPressed = newFlags.contains(mask)

            // CapsLock (57) 每次翻转代表按下一次；其它修饰键仅在 0 -> 1 按下瞬间计数
            let shouldCount = (rawKeyCode == 57) ? (wasPressed != isPressed) : (!wasPressed && isPressed)
            if shouldCount {
                let keyName = EventKey.from(cgKeyCode: rawKeyCode)
                let (day, slot) = currentDayAndSlotLocked()
                delta.keyDeltas[BucketKey(date: day, slot: slot, keyCode: keyName), default: 0] += 1
            }

        case .leftMouseDown:
            let (day, slot) = currentDayAndSlotLocked()
            delta.keyDeltas[BucketKey(date: day, slot: slot, keyCode: EventKey.leftClick), default: 0] += 1

        case .rightMouseDown:
            let (day, slot) = currentDayAndSlotLocked()
            delta.keyDeltas[BucketKey(date: day, slot: slot, keyCode: EventKey.rightClick), default: 0] += 1

        case .otherMouseDown:
            let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
            let keyName = (buttonNumber == 2) ? EventKey.middleClick : EventKey.otherClick
            let (day, slot) = currentDayAndSlotLocked()
            delta.keyDeltas[BucketKey(date: day, slot: slot, keyCode: keyName), default: 0] += 1

        case .scrollWheel:
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            if isContinuous {
                // 忽略惯性滚动阶段
                let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
                if momentum != 0 { return }

                let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
                let ts = CFAbsoluteTimeGetCurrent()
                // 仅在手势开始 (phase == 1) 或持续滚动间隔超过 0.35s 时记一次
                if phase == 1 || (ts - lastContinuousScrollTime >= 0.35) {
                    lastContinuousScrollTime = ts
                    let (day, slot) = currentDayAndSlotLocked()
                    delta.keyDeltas[BucketKey(date: day, slot: slot, keyCode: EventKey.scroll), default: 0] += 1
                }
            } else {
                // 传统离散滚轮，每次刻度直接计 1
                let (day, slot) = currentDayAndSlotLocked()
                delta.keyDeltas[BucketKey(date: day, slot: slot, keyCode: EventKey.scroll), default: 0] += 1
            }

        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            guard config.trackMouseDistance else { return }
            let loc = event.location
            if let prev = lastMouseLocation {
                let dist = hypot(loc.x - prev.x, loc.y - prev.y)
                // 过滤跨屏瞬移或休眠唤醒异常跳跃
                if dist > 0.5 && dist < 400.0 {
                    let (day, slot) = currentDayAndSlotLocked()
                    delta.distanceDeltas[DistanceBucketKey(date: day, slot: slot), default: 0] += dist
                }
            }
            lastMouseLocation = loc

        default:
            break
        }
    }

    /// 分钟级缓存本地日期与半小时槽位，避免每次键盘/鼠标事件重复调用 DateFormatter 与 Calendar
    private func currentDayAndSlotLocked() -> (String, Int) {
        let nowAbs = CFAbsoluteTimeGetCurrent()
        let minuteBucket = Int64(floor(nowAbs / 60.0))
        let tzOffset = TimeZone.current.secondsFromGMT()
        if minuteBucket == cachedMinuteBucket && tzOffset == cachedTzOffset && !cachedDayString.isEmpty {
            return (cachedDayString, cachedSlot)
        }
        let pair = DateSlotHelper.dayAndSlot(for: Date(timeIntervalSinceReferenceDate: nowAbs))
        cachedMinuteBucket = minuteBucket
        cachedTzOffset = tzOffset
        cachedDayString = pair.day
        cachedSlot = pair.slot
        return (pair.day, pair.slot)
    }
}
