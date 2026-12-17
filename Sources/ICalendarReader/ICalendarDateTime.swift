//
//  ICalendarDateTime.swift
//  ICalendarReader
//

import Foundation

/// A `DATE` or `DATE-TIME` value, such as `20261218`, `20261218T120000Z` or `20261218T120000` with a `TZID` parameter.
///
/// The fields are kept as written. ``ICalendar/date(_:floatingTimeZone:)`` gives the moment the value refers to.
public struct ICalendarDateTime: Sendable, Hashable, CustomStringConvertible {
    /// How the value relates to time zones.
    public enum Form: Sendable, Hashable {
        /// A date with no time, such as the day of an all-day event.
        case date
        /// A time with no time zone, the same wall-clock time wherever the reader is.
        case floating
        /// A time in UTC, written with a "Z" at the end.
        case utc
        /// A time in the time zone with this `TZID`.
        case zoned(String)
    }

    public var year: Int
    public var month: Int
    public var day: Int
    /// The hour, from 0 to 23. Zero for a date.
    public var hour: Int
    public var minute: Int
    /// The second, from 0 to 60, as RFC 5545 allows a leap second.
    public var second: Int
    public var form: Form

    public init(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0, form: Form) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.second = second
        self.form = form
    }

    /// Reads a value written `YYYYMMDD` or `YYYYMMDDTHHMMSS`, with a "Z" for UTC. Returns nil if it isn't one of those or
    /// a field is out of range.
    public init?(_ text: String, isDate: Bool = false, timeZoneID: String? = nil) {
        guard let value = ASCII.withUTF8(ASCII.trimmed(text), { ICalendarDateTime(bytes: $0, isDate: isDate, timeZoneID: timeZoneID) }) else {
            return nil
        }
        self = value
    }

    init?(bytes: UnsafeBufferPointer<UInt8>, isDate: Bool, timeZoneID: String?) {
        let count = bytes.count
        guard count == 8 || count == 15 || count == 16 else {
            return nil
        }
        func number(_ start: Int, _ length: Int) -> Int? {
            var value = 0
            for index in start..<(start + length) {
                let digit = bytes[index] &- 0x30
                guard digit < 10 else {
                    return nil
                }
                value = value * 10 + Int(digit)
            }
            return value
        }

        guard let year = number(0, 4), let month = number(4, 2), let day = number(6, 2),
              (1...12).contains(month), (1...ICalendarDateTime.daysInMonth(year: year, month: month)).contains(day) else {
            return nil
        }
        self.year = year
        self.month = month
        self.day = day

        if count == 8 {
            hour = 0
            minute = 0
            second = 0
            form = .date
            return
        }
        guard !isDate, bytes[8] == UInt8(ascii: "T") || bytes[8] == UInt8(ascii: "t"),
              let hour = number(9, 2), let minute = number(11, 2), let second = number(13, 2),
              hour < 24, minute < 60, second <= 60 else {
            return nil
        }
        self.hour = hour
        self.minute = minute
        self.second = second

        if count == 16 {
            guard bytes[15] == UInt8(ascii: "Z") || bytes[15] == UInt8(ascii: "z") else {
                return nil
            }
            form = .utc
        } else {
            form = timeZoneID.map { .zoned($0) } ?? .floating
        }
    }

    public var isDate: Bool {
        return form == .date
    }

    /// The value as RFC 5545 writes it, without the `TZID`.
    public var description: String {
        let date = String(format: "%04d%02d%02d", year, month, day)
        switch form {
        case .date:
            return date
        case .utc:
            return date + String(format: "T%02d%02d%02dZ", hour, minute, second)
        case .floating, .zoned:
            return date + String(format: "T%02d%02d%02d", hour, minute, second)
        }
    }

    /// The fields as a number of seconds since 1970-01-01 00:00:00, ignoring any time zone.
    var wallClockSeconds: Int {
        return ICalendarDateTime.daysSinceEpoch(year: year, month: month, day: day) * 86_400 + hour * 3_600 + minute * 60 + min(second, 59)
    }

    /// The moment this value refers to. See ``ICalendar/date(_:floatingTimeZone:)``.
    public func date(timeZones: [String: ICalendarTimeZone] = [:], floatingTimeZone: TimeZone = .current) -> Date? {
        switch form {
        case .utc:
            return Date(timeIntervalSince1970: TimeInterval(wallClockSeconds))
        case .zoned(let id):
            if let timeZone = timeZones[id], let offset = timeZone.utcOffset(forLocal: self) {
                return Date(timeIntervalSince1970: TimeInterval(wallClockSeconds - offset))
            }
            if let timeZone = TimeZone(identifier: id) {
                return date(in: timeZone)
            }
            return date(in: floatingTimeZone)
        case .floating, .date:
            return date(in: floatingTimeZone)
        }
    }

    private func date(in timeZone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: min(second, 59)))
    }

    // MARK: - Calendar arithmetic

    /// The number of days from 1970-01-01 to a date in the proleptic Gregorian calendar.
    static func daysSinceEpoch(year: Int, month: Int, day: Int) -> Int {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    static func isLeapYear(_ year: Int) -> Bool {
        return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2:
            return isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }

    /// The day of the week, with 0 for Sunday.
    static func weekday(year: Int, month: Int, day: Int) -> Int {
        let days = daysSinceEpoch(year: year, month: month, day: day)
        // 1970-01-01 was a Thursday.
        return ((days + 4) % 7 + 7) % 7
    }
}

/// A `VTIMEZONE`: a time zone defined in the calendar by the times its offset from UTC changes.
///
/// Calendars from Outlook and Exchange name their zones with Windows names such as "GMT Standard Time", which the system's
/// time zone database doesn't have, so the calendar's own definition is used.
public struct ICalendarTimeZone: Sendable, Hashable {
    /// The `VTIMEZONE` component.
    public var component: ICalendarComponent
    /// The zone's `TZID`.
    public var id: String

    struct Observance: Hashable {
        var isDaylight: Bool
        var start: ICalendarDateTime
        var offsetFrom: Int
        var offsetTo: Int
        var rule: ICalendarRecurrenceRule?
        var additionalStarts: [ICalendarDateTime]
    }

    let observances: [Observance]

    public init(component: ICalendarComponent) {
        self.component = component
        id = component["TZID"]?.value ?? ""
        observances = component.components.compactMap { observance in
            guard observance.name == "STANDARD" || observance.name == "DAYLIGHT",
                  let start = observance["DTSTART"].flatMap({ ICalendarDateTime($0.value) }),
                  let offsetTo = observance["TZOFFSETTO"].flatMap({ ICalendarTimeZone.offset($0.value) }) else {
                return nil
            }
            let offsetFrom = observance["TZOFFSETFROM"].flatMap { ICalendarTimeZone.offset($0.value) } ?? offsetTo
            return Observance(isDaylight: observance.name == "DAYLIGHT", start: start, offsetFrom: offsetFrom, offsetTo: offsetTo,
                              rule: observance["RRULE"]?.recurrenceRule,
                              additionalStarts: observance.properties(named: "RDATE").flatMap(\.dateTimes))
        }
    }

    /// The zone's offset from UTC in seconds, east positive, at a wall-clock time in the zone. Nil if the zone has no
    /// observances that can be read.
    public func utcOffset(forLocal dateTime: ICalendarDateTime) -> Int? {
        guard !observances.isEmpty else {
            return nil
        }

        let local = dateTime.wallClockSeconds
        // The change that most recently took effect before this time, compared in the wall-clock time before the change.
        var latest: (onset: Int, offset: Int)?
        for observance in observances {
            forEachOnset(of: observance, aroundYear: dateTime.year) { onset in
                if onset <= local && (latest == nil || onset > latest!.onset) {
                    latest = (onset, observance.offsetTo)
                }
            }
        }
        if let latest {
            return latest.offset
        }
        // Before every change the zone defines: the offset before the earliest one.
        let earliest = observances.min { $0.start.wallClockSeconds < $1.start.wallClockSeconds }!
        return earliest.offsetFrom
    }

    /// The zone's offset from UTC in seconds at a moment.
    public func utcOffset(at date: Date) -> Int? {
        // A first guess from the standard offset, then once more from the offset found, settles any time not within hours
        // of a change.
        guard let standard = observances.first(where: { !$0.isDaylight }) ?? observances.first else {
            return nil
        }
        let utc = Int(date.timeIntervalSince1970.rounded(.down))
        var offset = standard.offsetTo
        for _ in 0..<2 {
            let local = ICalendarTimeZone.dateTime(fromWallClockSeconds: utc + offset)
            offset = utcOffset(forLocal: local) ?? offset
        }
        return offset
    }

    /// Calls `body` with the wall-clock times, before the change, at which an observance takes effect in the years either
    /// side of a year.
    private func forEachOnset(of observance: Observance, aroundYear year: Int, _ body: (Int) -> Void) {
        body(observance.start.wallClockSeconds)
        for date in observance.additionalStarts {
            body(date.form == .utc ? date.wallClockSeconds + observance.offsetFrom : date.wallClockSeconds)
        }

        guard let rule = observance.rule, rule.frequency == .yearly else {
            return
        }
        let start = observance.start
        let interval = max(rule.interval, 1)
        for candidate in (year - 1)...(year + 1) where candidate > start.year && (candidate - start.year) % interval == 0 {
            if let count = rule.count, (candidate - start.year) / interval >= count {
                continue
            }
            func onMonth(_ month: Int) {
                ICalendarTimeZone.forEachDay(in: candidate, month: month, rule: rule, defaultDay: start.day) { day in
                    let onset = ICalendarDateTime(year: candidate, month: month, day: day, hour: start.hour, minute: start.minute, second: start.second, form: .floating)
                    if let until = rule.until {
                        // UNTIL is in UTC when the start has a zone, so it's compared after converting the onset to UTC.
                        let onsetForUntil = until.form == .utc ? onset.wallClockSeconds - observance.offsetFrom : onset.wallClockSeconds
                        if onsetForUntil > until.wallClockSeconds {
                            return
                        }
                    }
                    body(onset.wallClockSeconds)
                }
            }
            if rule.byMonth.isEmpty {
                onMonth(start.month)
            } else {
                for month in rule.byMonth {
                    onMonth(month)
                }
            }
        }
    }

    /// Calls `body` with the days of a month a yearly rule picks: by `BYDAY` with an ordinal ("-1SU" for the last Sunday),
    /// by `BYMONTHDAY` combined with `BYDAY` (the Sunday among the 8th to the 14th), by `BYMONTHDAY` alone, or else the
    /// start's day.
    static func forEachDay(in year: Int, month: Int, rule: ICalendarRecurrenceRule, defaultDay: Int, _ body: (Int) -> Void) {
        let count = ICalendarDateTime.daysInMonth(year: year, month: month)
        func monthDay(_ value: Int) -> Int? {
            let day = value < 0 ? count + 1 + value : value
            return (1...count).contains(day) ? day : nil
        }

        guard !rule.byDay.isEmpty else {
            if rule.byMonthDay.isEmpty {
                body(min(defaultDay, count))
            }
            for value in rule.byMonthDay {
                if let day = monthDay(value) {
                    body(day)
                }
            }
            return
        }

        let firstWeekday = ICalendarDateTime.weekday(year: year, month: month, day: 1)
        for weekdayNumber in rule.byDay {
            // The first day of the month that is this day of the week, and how many there are.
            let first = 1 + (weekdayNumber.weekday.index - firstWeekday + 7) % 7
            let occurrences = (count - first) / 7 + 1
            if !rule.byMonthDay.isEmpty {
                for value in rule.byMonthDay {
                    if let day = monthDay(value), day >= first, (day - first) % 7 == 0 {
                        body(day)
                    }
                }
            } else if let ordinal = weekdayNumber.ordinal {
                let index = ordinal > 0 ? ordinal - 1 : occurrences + ordinal
                if index >= 0 && index < occurrences {
                    body(first + 7 * index)
                }
            } else {
                for index in 0..<occurrences {
                    body(first + 7 * index)
                }
            }
        }
    }

    /// Reads a UTC offset written `+HHMM`, `-HHMM` or with seconds, `+HHMMSS`.
    static func offset(_ text: String) -> Int? {
        let text = ASCII.trimmed(text)
        guard let sign = text.first, sign == "+" || sign == "-" else {
            return nil
        }
        let digits = text.dropFirst()
        guard digits.count == 4 || digits.count == 6, digits.allSatisfy(\.isASCII), let value = Int(digits) else {
            return nil
        }
        let hours = digits.count == 4 ? value / 100 : value / 10_000
        let minutes = digits.count == 4 ? value % 100 : value / 100 % 100
        let seconds = digits.count == 4 ? 0 : value % 100
        let total = hours * 3_600 + minutes * 60 + seconds
        return sign == "-" ? -total : total
    }

    static func dateTime(fromWallClockSeconds seconds: Int) -> ICalendarDateTime {
        let days = Int((Double(seconds) / 86_400).rounded(.down))
        let remainder = seconds - days * 86_400
        // Howard Hinnant's civil_from_days.
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return ICalendarDateTime(year: year, month: month, day: day, hour: remainder / 3_600, minute: remainder / 60 % 60, second: remainder % 60, form: .floating)
    }
}
