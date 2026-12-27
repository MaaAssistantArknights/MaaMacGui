//
//  HGCalendar.swift
//  MAA
//
//  Created by hguandl on 2026/9/11.
//

import Foundation

public struct GameDateKey: Codable, Hashable, Comparable, Sendable, CustomStringConvertible, Identifiable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(rawValue: String) {
        let parts = rawValue.split(separator: "-")
        guard parts.count == 3,
            let y = Int(parts[0]),
            let m = Int(parts[1]),
            let d = Int(parts[2]),
            (1...12).contains(m),
            (1...31).contains(d)
        else {
            return nil
        }
        self.year = y
        self.month = m
        self.day = d
    }

    public var id: String { rawValue }

    public var rawValue: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String { rawValue }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

public struct HGCalendar: Sendable {
    let calendar: Calendar
    let resetTime: DateComponents
    private let resetOffset: DateComponents

    private func shifted(_ date: Date) -> Date {
        calendar.date(byAdding: resetOffset, to: date)!
    }

    public func isDate(_ date1: Date, inSameDayAs date2: Date) -> Bool {
        calendar.isDate(shifted(date1), inSameDayAs: shifted(date2))
    }

    public func isDate(_ date1: Date, inSameWeekAs date2: Date) -> Bool {
        var isoCalendar = Calendar(identifier: .iso8601)
        isoCalendar.timeZone = calendar.timeZone
        let c1 = isoCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: shifted(date1))
        let c2 = isoCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: shifted(date2))
        return c1.yearForWeekOfYear == c2.yearForWeekOfYear && c1.weekOfYear == c2.weekOfYear
    }

    public func gameDateKey(for date: Date) -> GameDateKey {
        let comps = calendar.dateComponents([.year, .month, .day], from: shifted(date))
        return GameDateKey(
            year: comps.year ?? 1970,
            month: comps.month ?? 1,
            day: comps.day ?? 1)
    }

    /// 返回该游戏日内位于服务器时区正午 12:00 的代表时刻（落在 04:00 ~ 次日 03:59 内），可用于关卡开放判定。
    public func representativeDate(for key: GameDateKey) -> Date {
        var comps = DateComponents()
        comps.timeZone = calendar.timeZone
        comps.year = key.year
        comps.month = key.month
        comps.day = key.day
        comps.hour = 12
        comps.minute = 0
        comps.second = 0
        return calendar.date(from: comps)!
    }

    /// 返回该游戏日对应的真实起止时间（本日 04:00:00 至 次日 03:59:59，服务器时区）。
    public func gameDayWindow(for key: GameDateKey) -> (start: Date, end: Date) {
        var startComps = DateComponents()
        startComps.timeZone = calendar.timeZone
        startComps.year = key.year
        startComps.month = key.month
        startComps.day = key.day
        startComps.hour = resetTime.hour ?? 4
        startComps.minute = resetTime.minute ?? 0
        startComps.second = resetTime.second ?? 0
        let start = calendar.date(from: startComps)!
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: start)!
        let end = nextDayStart.addingTimeInterval(-1)
        return (start, end)
    }

    public func weekday(for date: Date) -> Int {
        calendar.component(.weekday, from: shifted(date)) - 1
    }

    public func weekday(for key: GameDateKey) -> Int {
        weekday(for: representativeDate(for: key))
    }

    public func weekdaySymbol(for date: Date) -> String {
        calendar.weekdaySymbols[weekday(for: date)]
    }

    public func weekdaySymbol(for key: GameDateKey) -> String {
        calendar.weekdaySymbols[weekday(for: key)]
    }

    public func weekdaySymbol(forWeekday weekday: Int) -> String {
        let index = ((weekday % 7) + 7) % 7
        return calendar.weekdaySymbols[index]
    }

    public func shortWeekdaySymbol(forWeekday weekday: Int) -> String {
        let index = ((weekday % 7) + 7) % 7
        return calendar.veryShortWeekdaySymbols[index]
    }

    /// 返回周一为首列的月历网格（前置与后置空格用 nil 填充）。
    public func monthGrid(year: Int, month: Int) -> [GameDateKey?] {
        let firstKey = GameDateKey(year: year, month: month, day: 1)
        let firstDate = representativeDate(for: firstKey)
        guard let dayRange = calendar.range(of: .day, in: .month, for: firstDate) else {
            return []
        }
        // weekday: 0 = Sun, 1 = Mon, ..., 6 = Sat -> Monday-first offset: Mon=0 ... Sun=6
        let firstWeekday = weekday(for: firstKey)
        let leadingEmpty = (firstWeekday + 6) % 7
        var cells: [GameDateKey?] = Array(repeating: nil, count: leadingEmpty)
        for day in dayRange {
            cells.append(GameDateKey(year: year, month: month, day: day))
        }
        let remainder = cells.count % 7
        if remainder != 0 {
            cells.append(contentsOf: Array(repeating: nil, count: 7 - remainder))
        }
        return cells
    }

    public func addingMonths(_ delta: Int, toYear year: Int, month: Int) -> (year: Int, month: Int) {
        let base = representativeDate(for: GameDateKey(year: year, month: month, day: 1))
        guard let target = calendar.date(byAdding: .month, value: delta, to: base) else {
            return (year, month)
        }
        let comps = calendar.dateComponents([.year, .month], from: target)
        return (comps.year ?? year, comps.month ?? month)
    }

    public func nextReset(after date: Date) -> Date {
        calendar.nextDate(after: date, matching: resetTime, matchingPolicy: .nextTime)!
    }
}

extension MAAClientChannel {
    var calendar: HGCalendar {
        switch self {
        case .Official, .Bilibili, .txwy:
            HGCalendar(timeZone: .utc(hours: 8), resetTime: resetTime)
        case .YoStarEN:
            HGCalendar(timeZone: .utc(hours: -7), resetTime: resetTime)
        case .YoStarJP, .YoStarKR:
            HGCalendar(timeZone: .utc(hours: 9), resetTime: resetTime)
        }
    }
}

extension HGCalendar {
    fileprivate init(timeZone: TimeZone, resetTime: DateComponents) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .autoupdatingCurrent
        calendar.timeZone = timeZone
        self.calendar = calendar
        self.resetTime = resetTime
        resetOffset = .init(
            hour: -(resetTime.hour ?? 0),
            minute: -(resetTime.minute ?? 0),
            second: -(resetTime.second ?? 0))
    }
}

extension TimeZone {
    fileprivate static func utc(hours: Int) -> TimeZone {
        TimeZone(secondsFromGMT: hours * 3600)!
    }
}

private let resetTime = DateComponents(hour: 4, minute: 0, second: 0)
