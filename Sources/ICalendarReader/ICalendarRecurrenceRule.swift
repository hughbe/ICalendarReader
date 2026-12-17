//
//  ICalendarRecurrenceRule.swift
//  ICalendarReader
//

/// A recurrence rule (`RRULE`), such as `FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20270101T000000Z`.
public struct ICalendarRecurrenceRule: Sendable, Hashable {
    public enum Frequency: String, Sendable, Hashable {
        case secondly = "SECONDLY"
        case minutely = "MINUTELY"
        case hourly = "HOURLY"
        case daily = "DAILY"
        case weekly = "WEEKLY"
        case monthly = "MONTHLY"
        case yearly = "YEARLY"
    }

    public enum Weekday: String, Sendable, Hashable, CaseIterable {
        case sunday = "SU"
        case monday = "MO"
        case tuesday = "TU"
        case wednesday = "WE"
        case thursday = "TH"
        case friday = "FR"
        case saturday = "SA"

        /// The day's index, with 0 for Sunday.
        public var index: Int {
            return Weekday.allCases.firstIndex(of: self)!
        }
    }

    /// A day of the week in `BYDAY`, with an optional ordinal: "MO" is every Monday, "2MO" the second Monday and "-1SU"
    /// the last Sunday of the month or year.
    public struct WeekdayNumber: Sendable, Hashable {
        public var ordinal: Int?
        public var weekday: Weekday

        public init(ordinal: Int? = nil, weekday: Weekday) {
            self.ordinal = ordinal
            self.weekday = weekday
        }
    }

    public var frequency: Frequency
    /// How many periods of the frequency apart the occurrences are. 1 if the rule doesn't say.
    public var interval: Int
    /// How many occurrences there are, if the rule ends after a number of them.
    public var count: Int?
    /// The last time an occurrence can start, if the rule ends at a date.
    public var until: ICalendarDateTime?
    public var bySecond: [Int]
    public var byMinute: [Int]
    public var byHour: [Int]
    public var byDay: [WeekdayNumber]
    /// Days of the month, from 1 to 31 or from -1 (the last day) to -31.
    public var byMonthDay: [Int]
    public var byYearDay: [Int]
    public var byWeekNumber: [Int]
    /// Months, from 1 to 12.
    public var byMonth: [Int]
    public var bySetPosition: [Int]
    /// The day a week starts on, for weekly rules with an interval and for `BYWEEKNO`. Monday if the rule doesn't say.
    public var weekStart: Weekday
    /// Every part of the rule as written, by its name in upper case, including any this type doesn't read.
    public var parts: [String: String]

    /// Reads a rule. Returns nil if it has no `FREQ` or an unknown one.
    public init?(_ text: String) {
        var parts: [String: String] = [:]
        for part in text.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else {
                continue
            }
            parts[pair[0].trimmingCharacters(in: .whitespaces).uppercased()] = pair[1].trimmingCharacters(in: .whitespaces)
        }
        guard let frequency = parts["FREQ"].flatMap({ Frequency(rawValue: $0.uppercased()) }) else {
            return nil
        }

        func integers(_ name: String) -> [Int] {
            return parts[name]?.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? []
        }

        self.frequency = frequency
        self.parts = parts
        interval = parts["INTERVAL"].flatMap { Int($0) }.map { max($0, 1) } ?? 1
        count = parts["COUNT"].flatMap { Int($0) }
        until = parts["UNTIL"].flatMap { ICalendarDateTime($0) }
        bySecond = integers("BYSECOND")
        byMinute = integers("BYMINUTE")
        byHour = integers("BYHOUR")
        byMonthDay = integers("BYMONTHDAY")
        byYearDay = integers("BYYEARDAY")
        byWeekNumber = integers("BYWEEKNO")
        byMonth = integers("BYMONTH")
        bySetPosition = integers("BYSETPOS")
        weekStart = parts["WKST"].flatMap { Weekday(rawValue: $0.uppercased()) } ?? .monday
        byDay = parts["BYDAY"]?.split(separator: ",").compactMap { item in
            let item = item.trimmingCharacters(in: .whitespaces).uppercased()
            guard item.count >= 2, let weekday = Weekday(rawValue: String(item.suffix(2))) else {
                return nil
            }
            let ordinal = item.dropLast(2)
            if ordinal.isEmpty {
                return WeekdayNumber(weekday: weekday)
            }
            guard let value = Int(ordinal.hasPrefix("+") ? ordinal.dropFirst() : ordinal), value != 0 else {
                return nil
            }
            return WeekdayNumber(ordinal: value, weekday: weekday)
        } ?? []
    }
}

/// A duration, such as `PT15M`, `P1D` or `-P1W`.
public struct ICalendarDuration: Sendable, Hashable {
    public var isNegative: Bool
    public var weeks: Int
    public var days: Int
    public var hours: Int
    public var minutes: Int
    public var seconds: Int

    public init(isNegative: Bool = false, weeks: Int = 0, days: Int = 0, hours: Int = 0, minutes: Int = 0, seconds: Int = 0) {
        self.isNegative = isNegative
        self.weeks = weeks
        self.days = days
        self.hours = hours
        self.minutes = minutes
        self.seconds = seconds
    }

    /// Reads `[+-]P` followed by weeks, or by days and a time. Returns nil if the text isn't a duration.
    public init?(_ text: String) {
        var characters = Substring(text.trimmingCharacters(in: .whitespaces).uppercased())
        isNegative = characters.first == "-"
        if characters.first == "-" || characters.first == "+" {
            characters = characters.dropFirst()
        }
        guard characters.first == "P" else {
            return nil
        }
        characters = characters.dropFirst()

        weeks = 0
        days = 0
        hours = 0
        minutes = 0
        seconds = 0
        var number = ""
        var inTime = false
        var foundAny = false
        for character in characters {
            if character.isASCII, character.isNumber {
                number.append(character)
                continue
            }
            if character == "T" {
                guard number.isEmpty, !inTime else {
                    return nil
                }
                inTime = true
                continue
            }
            guard let value = Int(number) else {
                return nil
            }
            number = ""
            foundAny = true
            switch (character, inTime) {
            case ("W", false):
                weeks = value
            case ("D", false):
                days = value
            case ("H", true):
                hours = value
            case ("M", true):
                minutes = value
            case ("S", true):
                seconds = value
            default:
                return nil
            }
        }
        guard number.isEmpty, foundAny else {
            return nil
        }
    }

    /// The duration in seconds, counting a day as 24 hours. Negative for a negative duration.
    ///
    /// RFC 5545 counts a day in a duration as a calendar day, which is 23 or 25 hours when a time zone's offset changes
    /// that day. Add ``days`` and ``weeks`` with a calendar to get that.
    public var totalSeconds: Int {
        let total = ((weeks * 7 + days) * 24 + hours) * 3_600 + minutes * 60 + seconds
        return isNegative ? -total : total
    }
}
