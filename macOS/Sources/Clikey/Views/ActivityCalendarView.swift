import SwiftUI

/// GitHub 风格全年 365 天活跃贡献热力图（纯原生双层 Canvas，悬停零重绘，点击跳转单日详情）
struct ActivityCalendarView: View {
    let dailyTotals: [DailyTotalStat]
    let palette: HeatmapPalette
    let onSelectDate: (String) -> Void

    @State private var hoveredDay: CalendarCell? = nil
    @Environment(\.colorScheme) private var colorScheme

    struct CalendarCell: Equatable, Sendable {
        let weekIndex: Int
        let weekdayRow: Int // 0 = Sun ... 6 = Sat
        let dateString: String
        let keyboardCount: Int
        let mouseCount: Int
        var totalCount: Int { keyboardCount + mouseCount }
    }

    private var calendarModel: CalendarGridModel {
        CalendarGridModel.build(from: dailyTotals)
    }

    var body: some View {
        let model = calendarModel

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.accentColor.opacity(0.18))
                            .frame(width: 32, height: 32)
                        Image(systemName: "calendar.day.timeline.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("年度活跃热力日历")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        Text("近一年活跃 \(model.activeDays) 天 · 当前连续 \(model.currentStreak) 天 · 最长连续 \(model.longestStreak) 天")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                // 固定占位悬停日期详情
                Group {
                    if let cell = hoveredDay {
                        HStack(spacing: 8) {
                            Text(cell.dateString)
                                .font(.caption.monospacedDigit().weight(.semibold))
                            Text("敲击 \(cell.keyboardCount.formatted())")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.accentColor)
                            Text("鼠标 \(cell.mouseCount.formatted())")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.secondaryColor)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .liquidGlassCapsule()
                    } else if let best = model.peakDay {
                        HStack(spacing: 6) {
                            Image(systemName: "crown.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                            Text("单日最高 \(best.dateString) · \(best.totalCount.formatted()) 次")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.04))
                        )
                    } else {
                        Text("点击任意有记录的格子查看当天详情")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(height: 28)
            }

            GeometryReader { geo in
                ZStack {
                    CalendarGridCanvas(
                        model: model,
                        palette: palette,
                        colorScheme: colorScheme
                    )
                    .equatable()

                    if let hoveredDay {
                        CalendarHoverOverlay(
                            cell: hoveredDay,
                            weekCount: model.weekCount,
                            colorScheme: colorScheme
                        )
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let hit = CalendarGridLayout.hitTest(at: location, size: geo.size, model: model)
                        if hoveredDay != hit {
                            hoveredDay = hit
                        }
                    case .ended:
                        if hoveredDay != nil {
                            hoveredDay = nil
                        }
                    }
                }
                .onTapGesture { location in
                    if let hit = CalendarGridLayout.hitTest(at: location, size: geo.size, model: model) {
                        onSelectDate(hit.dateString)
                    }
                }
            }
            .frame(height: 122)

            HStack(spacing: 6) {
                Text("点击任意日期可快速跳转至该日键盘热力图")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("低")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(CalendarGridLayout.cellColor(level: level, palette: palette, colorScheme: colorScheme))
                        .frame(width: 11, height: 11)
                }
                Text("高")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }
}

private struct CalendarGridModel: Equatable, Sendable {
    let cells: [ActivityCalendarView.CalendarCell]
    let monthLabels: [(weekIndex: Int, title: String)]
    let weekCount: Int
    let maxDailyTotal: Int
    let activeDays: Int
    let currentStreak: Int
    let longestStreak: Int
    let peakDay: ActivityCalendarView.CalendarCell?

    static func == (lhs: CalendarGridModel, rhs: CalendarGridModel) -> Bool {
        lhs.cells == rhs.cells &&
        lhs.weekCount == rhs.weekCount &&
        lhs.maxDailyTotal == rhs.maxDailyTotal
    }

    static func build(from dailyTotals: [DailyTotalStat]) -> CalendarGridModel {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let lookup = Dictionary(uniqueKeysWithValues: dailyTotals.map { ($0.date, $0) })

        let totalWeeks = 53
        let todayWeekday = cal.component(.weekday, from: today) - 1 // 0=Sun..6=Sat
        guard let endOfCurrentWeek = cal.date(byAdding: .day, value: 6 - todayWeekday, to: today),
              let gridStart = cal.date(byAdding: .day, value: -(totalWeeks * 7 - 1), to: endOfCurrentWeek) else {
            return CalendarGridModel(cells: [], monthLabels: [], weekCount: 0, maxDailyTotal: 0, activeDays: 0, currentStreak: 0, longestStreak: 0, peakDay: nil)
        }

        var cells: [ActivityCalendarView.CalendarCell] = []
        cells.reserveCapacity(371)
        var monthLabels: [(Int, String)] = []
        var lastMonth = -1
        var maxTotal = 0
        var activeDays = 0
        var longestStreak = 0
        var runningStreak = 0
        var peakCell: ActivityCalendarView.CalendarCell? = nil

        for week in 0..<totalWeeks {
            for row in 0..<7 {
                let offset = week * 7 + row
                guard let dayDate = cal.date(byAdding: .day, value: offset, to: gridStart),
                      dayDate <= today else { continue }

                let month = cal.component(.month, from: dayDate)
                if row == 0 && month != lastMonth {
                    lastMonth = month
                    monthLabels.append((week, "\(month)月"))
                }

                let ds = DateSlotHelper.dayString(for: dayDate)
                let stat = lookup[ds]
                let kb = stat?.keyboardCount ?? 0
                let ms = stat?.mouseCount ?? 0
                let cell = ActivityCalendarView.CalendarCell(
                    weekIndex: week,
                    weekdayRow: row,
                    dateString: ds,
                    keyboardCount: kb,
                    mouseCount: ms
                )
                cells.append(cell)

                if cell.totalCount > 0 {
                    activeDays += 1
                    runningStreak += 1
                    if runningStreak > longestStreak { longestStreak = runningStreak }
                    if cell.totalCount > maxTotal {
                        maxTotal = cell.totalCount
                        peakCell = cell
                    }
                } else {
                    runningStreak = 0
                }
            }
        }

        // 计算截止今天（或昨天，允许今天刚开始尚未打字）的当前连续天数
        var currentStreak = 0
        let reversed = cells.reversed()
        var skippedToday = false
        for c in reversed {
            if c.totalCount > 0 {
                currentStreak += 1
            } else if !skippedToday && c.dateString == DateSlotHelper.dayString(for: today) {
                skippedToday = true
            } else {
                break
            }
        }

        return CalendarGridModel(
            cells: cells,
            monthLabels: monthLabels,
            weekCount: totalWeeks,
            maxDailyTotal: maxTotal,
            activeDays: activeDays,
            currentStreak: currentStreak,
            longestStreak: longestStreak,
            peakDay: peakCell
        )
    }
}

private enum CalendarGridLayout {
    static let leftLabelWidth: CGFloat = 28
    static let topHeaderHeight: CGFloat = 18

    static func metrics(in size: CGSize, weekCount: Int) -> (cellSize: CGFloat, gap: CGFloat, originX: CGFloat, originY: CGFloat) {
        let cols = max(1, weekCount)
        let availW = max(100, size.width - leftLabelWidth)
        let availH = max(50, size.height - topHeaderHeight)
        let gap: CGFloat = 3
        let cellByW = (availW - CGFloat(cols - 1) * gap) / CGFloat(cols)
        let cellByH = (availH - 6 * gap) / 7.0
        let cellSize = max(6, min(14, min(cellByW, cellByH)))
        let totalW = CGFloat(cols) * cellSize + CGFloat(cols - 1) * gap
        let originX = leftLabelWidth + max(0, (availW - totalW) * 0.5)
        return (cellSize, gap, originX, topHeaderHeight)
    }

    static func rect(for week: Int, row: Int, size: CGSize, weekCount: Int) -> CGRect {
        let m = metrics(in: size, weekCount: weekCount)
        let x = m.originX + CGFloat(week) * (m.cellSize + m.gap)
        let y = m.originY + CGFloat(row) * (m.cellSize + m.gap)
        return CGRect(x: x, y: y, width: m.cellSize, height: m.cellSize)
    }

    static func hitTest(at point: CGPoint, size: CGSize, model: CalendarGridModel) -> ActivityCalendarView.CalendarCell? {
        let m = metrics(in: size, weekCount: model.weekCount)
        let step = m.cellSize + m.gap
        guard point.x >= m.originX, point.y >= m.originY else { return nil }
        let week = Int((point.x - m.originX) / step)
        let row = Int((point.y - m.originY) / step)
        guard (0..<model.weekCount).contains(week), (0..<7).contains(row) else { return nil }
        return model.cells.first(where: { $0.weekIndex == week && $0.weekdayRow == row })
    }

    static func level(for count: Int, maxTotal: Int) -> Int {
        guard count > 0, maxTotal > 0 else { return 0 }
        let ratio = log1p(Double(count)) / log1p(Double(maxTotal))
        if ratio < 0.28 { return 1 }
        if ratio < 0.55 { return 2 }
        if ratio < 0.80 { return 3 }
        return 4
    }

    static func cellColor(level: Int, palette: HeatmapPalette, colorScheme: ColorScheme) -> Color {
        switch level {
        case 0:
            return colorScheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.06)
        case 1:
            return palette.heatColor(for: 0.14).opacity(colorScheme == .dark ? 0.55 : 0.65)
        case 2:
            return palette.heatColor(for: 0.42).opacity(0.82)
        case 3:
            return palette.heatColor(for: 0.72)
        default:
            return palette.heatColor(for: 1.0)
        }
    }
}

private struct CalendarGridCanvas: View, Equatable {
    let model: CalendarGridModel
    let palette: HeatmapPalette
    let colorScheme: ColorScheme

    nonisolated static func == (lhs: CalendarGridCanvas, rhs: CalendarGridCanvas) -> Bool {
        lhs.model == rhs.model &&
        lhs.palette == rhs.palette &&
        lhs.colorScheme == rhs.colorScheme
    }

    var body: some View {
        Canvas { context, size in
            let m = CalendarGridLayout.metrics(in: size, weekCount: model.weekCount)
            let labelColor = colorScheme == .dark ? Color.white.opacity(0.48) : Color.black.opacity(0.45)

            // 星期标签（一、三、五）
            for (row, title) in [(1, "一"), (3, "三"), (5, "五")] {
                let y = m.originY + CGFloat(row) * (m.cellSize + m.gap) + m.cellSize * 0.5
                let resolved = context.resolve(
                    Text(title)
                        .font(.system(size: 9.5))
                        .foregroundColor(labelColor)
                )
                context.draw(resolved, at: CGPoint(x: m.originX - 8, y: y), anchor: .trailing)
            }

            // 月份标签
            for (week, title) in model.monthLabels {
                let x = m.originX + CGFloat(week) * (m.cellSize + m.gap)
                let resolved = context.resolve(
                    Text(title)
                        .font(.system(size: 9.5))
                        .foregroundColor(labelColor)
                )
                context.draw(resolved, at: CGPoint(x: x, y: 2), anchor: .topLeading)
            }

            // 绘制全部日期方格
            let corner = min(3.0, m.cellSize * 0.25)
            for cell in model.cells {
                let r = CalendarGridLayout.rect(for: cell.weekIndex, row: cell.weekdayRow, size: size, weekCount: model.weekCount)
                let lvl = CalendarGridLayout.level(for: cell.totalCount, maxTotal: model.maxDailyTotal)
                let col = CalendarGridLayout.cellColor(level: lvl, palette: palette, colorScheme: colorScheme)
                context.fill(Path(roundedRect: r, cornerRadius: corner, style: .continuous), with: .color(col))
            }
        }
    }
}

private struct CalendarHoverOverlay: View {
    let cell: ActivityCalendarView.CalendarCell
    let weekCount: Int
    let colorScheme: ColorScheme

    var body: some View {
        Canvas { context, size in
            let r = CalendarGridLayout.rect(for: cell.weekIndex, row: cell.weekdayRow, size: size, weekCount: weekCount)
            let path = Path(roundedRect: r.insetBy(dx: -0.5, dy: -0.5), cornerRadius: 3.5, style: .continuous)
            context.stroke(
                path,
                with: .color(colorScheme == .dark ? Color.white.opacity(0.9) : Color.black.opacity(0.75)),
                lineWidth: 1.5
            )
        }
        .allowsHitTesting(false)
    }
}
