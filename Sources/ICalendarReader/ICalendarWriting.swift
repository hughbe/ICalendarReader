//
//  ICalendarWriting.swift
//  ICalendarReader
//

import Foundation

extension ICalendar {
    /// A calendar to write.
    ///
    /// - Parameters:
    ///   - productID: The program that writes the calendar, such as "-//Example//Example App//EN". RFC 5545 requires it.
    ///   - method: What the calendar is for when it's sent in a message, such as "REQUEST". A file that's only saved or
    ///     shared needs none, or "PUBLISH".
    ///   - components: The time zones, events and to-dos.
    public init(productID: String, method: String? = nil, components: [ICalendarComponent] = []) {
        var properties = [ICalendarProperty(name: "PRODID", text: productID), ICalendarProperty(name: "VERSION", value: "2.0")]
        if let method {
            properties.append(ICalendarProperty(name: "METHOD", value: method))
        }
        self.init(component: ICalendarComponent(name: "VCALENDAR", properties: properties, components: components))
    }

    /// A calendar with a `VCALENDAR` component.
    public init(component: ICalendarComponent) {
        self.init(component: component, issues: [])
    }

    /// The calendar as an .ics file: UTF-8, with lines that end in CRLF and are folded at 75 bytes (RFC 5545 section 3.1).
    ///
    /// Every component and property is written in order, whether or not this package has a typed value for it, so a calendar
    /// that was read can be changed and written back.
    public func data() -> Data {
        return Data(component.contentLines())
    }

    /// The text of ``data()``.
    public var text: String {
        return String(decoding: component.contentLines(), as: UTF8.self)
    }
}

extension ICalendarComponent {
    /// The component as content lines, from its `BEGIN:` line to its `END:` line.
    func contentLines() -> [UInt8] {
        var writer = ContentLineWriter()
        writer.write(self)
        return writer.bytes
    }
}

/// Writes components as content lines (RFC 5545 section 3.1).
///
/// A line break in a name or value can't start a line of its own, so text from a message can't add a property.
struct ContentLineWriter {
    private(set) var bytes: [UInt8] = []
    private var line: [UInt8] = []

    /// The most bytes in a line, not counting the line break.
    static let maximumLength = 75

    mutating func write(_ component: ICalendarComponent) {
        writeName("BEGIN:", component.name)
        for property in component.properties {
            write(property)
        }
        for child in component.components {
            write(child)
        }
        writeName("END:", component.name)
    }

    private mutating func writeName(_ prefix: String, _ name: String) {
        line.append(contentsOf: prefix.utf8)
        appendName(name)
        endLine()
    }

    private mutating func write(_ property: ICalendarProperty) {
        appendName(property.name)
        // A property with no name can't be written.
        guard !line.isEmpty else {
            return
        }
        for parameter in property.parameters {
            line.append(UInt8(ascii: ";"))
            appendName(parameter.name)
            line.append(UInt8(ascii: "="))
            for (index, value) in parameter.values.enumerated() {
                if index > 0 {
                    line.append(UInt8(ascii: ","))
                }
                appendParameterValue(value)
            }
        }
        line.append(UInt8(ascii: ":"))
        appendValue(property.value)
        endLine()
    }

    /// Names are ASCII letters, digits and "-". Anything else is left out.
    private mutating func appendName(_ name: String) {
        for byte in name.utf8 {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D:
                line.append(byte)
            default:
                break
            }
        }
    }

    /// Writes a value with RFC 6868's escapes, in quotes if it has a character that would end it.
    private mutating func appendParameterValue(_ value: String) {
        let needsQuotes = value.utf8.contains { $0 == UInt8(ascii: ",") || $0 == UInt8(ascii: ";") || $0 == UInt8(ascii: ":") }
        if needsQuotes {
            line.append(UInt8(ascii: "\""))
        }
        ContentLineWriter.forEachByte(value) { byte in
            switch byte {
            case UInt8(ascii: "\n"):
                line.append(contentsOf: "^n".utf8)
            case UInt8(ascii: "\""):
                line.append(contentsOf: "^'".utf8)
            case UInt8(ascii: "^"):
                line.append(contentsOf: "^^".utf8)
            default:
                line.append(byte)
            }
        }
        if needsQuotes {
            line.append(UInt8(ascii: "\""))
        }
    }

    private mutating func appendValue(_ value: String) {
        ContentLineWriter.forEachByte(value) { byte in
            if byte == UInt8(ascii: "\n") {
                line.append(contentsOf: "\\n".utf8)
            } else {
                line.append(byte)
            }
        }
    }

    /// Calls `body` with each byte, with CRLF and CR as LF and without other control characters, which RFC 5545 doesn't allow.
    private static func forEachByte(_ text: String, _ body: (UInt8) -> Void) {
        var previous: UInt8 = 0
        for byte in text.utf8 {
            switch byte {
            case 0x0D:
                body(0x0A)
            case 0x0A:
                if previous != 0x0D {
                    body(0x0A)
                }
            case 0x09, 0x20...0x7E, 0x80...:
                body(byte)
            default:
                break
            }
            previous = byte
        }
    }

    /// Adds the line, folded so that no part is longer than 75 bytes. A character's bytes are kept together.
    private mutating func endLine() {
        var start = 0
        var limit = Self.maximumLength
        while line.count - start > limit {
            var end = start + limit
            while end > start + 1, line[end] & 0xC0 == 0x80 {
                end -= 1
            }
            bytes.append(contentsOf: line[start..<end])
            bytes.append(contentsOf: "\r\n ".utf8)
            start = end
            // The space that begins the next line counts.
            limit = Self.maximumLength - 1
        }
        bytes.append(contentsOf: line[start...])
        bytes.append(contentsOf: "\r\n".utf8)
        line.removeAll(keepingCapacity: true)
    }
}

// MARK: - Properties

extension ICalendarProperty {
    /// A property whose value is text, such as `SUMMARY`. Backslashes, semicolons, commas and line breaks are escaped.
    public init(name: String, parameters: [ICalendarParameter] = [], text: String) {
        self.init(name: name, parameters: parameters, value: ICalendarProperty.escape(text))
    }

    /// A property whose value is a list of text, such as `CATEGORIES`.
    public init(name: String, parameters: [ICalendarParameter] = [], texts: [String]) {
        self.init(name: name, parameters: parameters, value: texts.map(ICalendarProperty.escape).joined(separator: ","))
    }

    /// A property whose value is a date or a time, such as `DTSTART`. A date gets the parameter `VALUE=DATE`, and a time in a
    /// zone gets a `TZID`.
    public init(name: String, dateTime: ICalendarDateTime) {
        self.init(name: name, dateTimes: [dateTime])
    }

    /// A property whose value is a list of dates or times, such as `EXDATE`. They must all have the form of the first.
    public init(name: String, dateTimes: [ICalendarDateTime]) {
        let parameters: [ICalendarParameter]
        switch dateTimes.first?.form {
        case .date:
            parameters = [ICalendarParameter(name: "VALUE", values: ["DATE"])]
        case let .zoned(id):
            parameters = [ICalendarParameter(name: "TZID", values: [id])]
        case .utc, .floating, nil:
            parameters = []
        }
        self.init(name: name, parameters: parameters, value: dateTimes.map(\.description).joined(separator: ","))
    }

    /// A property whose value is a duration, such as `DURATION` or the `TRIGGER` of a reminder.
    public init(name: String, duration: ICalendarDuration) {
        self.init(name: name, value: duration.description)
    }

    /// A property whose value is a recurrence rule, which is `RRULE`.
    public init(name: String = "RRULE", recurrenceRule: ICalendarRecurrenceRule) {
        self.init(name: name, value: recurrenceRule.description)
    }

    /// A property whose value is a calendar user, such as `ORGANIZER` or `ATTENDEE`. Parameters are written for what isn't the
    /// default.
    public init(name: String, calendarUser user: ICalendarUser) {
        var parameters: [ICalendarParameter] = []
        func add(_ name: String, _ value: String?, unless standard: String? = nil) {
            if let value, value != standard {
                parameters.append(ICalendarParameter(name: name, values: [value]))
            }
        }
        add("CUTYPE", user.userType, unless: "INDIVIDUAL")
        add("ROLE", user.role, unless: "REQ-PARTICIPANT")
        add("PARTSTAT", user.participationStatus, unless: "NEEDS-ACTION")
        add("RSVP", user.expectsReply ? "TRUE" : nil)
        add("CN", user.name)
        add("SENT-BY", user.sentBy)
        self.init(name: name, parameters: parameters, value: user.address)
    }

    static func escape(_ text: String) -> String {
        var result: [UInt8] = []
        result.reserveCapacity(text.utf8.count)
        var previous: UInt8 = 0
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "\\"), UInt8(ascii: ";"), UInt8(ascii: ","):
                result.append(UInt8(ascii: "\\"))
                result.append(byte)
            case 0x0D:
                result.append(contentsOf: "\\n".utf8)
            case 0x0A:
                if previous != 0x0D {
                    result.append(contentsOf: "\\n".utf8)
                }
            default:
                result.append(byte)
            }
            previous = byte
        }
        return String(decoding: result, as: UTF8.self)
    }
}

extension ICalendarUser {
    /// A user with an email address, for an `ORGANIZER` or `ATTENDEE`.
    public init(email: String, name: String? = nil, role: String = "REQ-PARTICIPANT", participationStatus: String = "NEEDS-ACTION",
                expectsReply: Bool = false, userType: String = "INDIVIDUAL", sentBy: String? = nil) {
        address = "mailto:" + email
        self.name = name
        self.role = role
        self.participationStatus = participationStatus
        self.expectsReply = expectsReply
        self.userType = userType
        self.sentBy = sentBy
    }
}

// MARK: - Values

extension ICalendarDateTime {
    /// A moment as a time in UTC.
    public init(utc date: Date) {
        self = ICalendarDateTime(wallClockSeconds: Int(date.timeIntervalSince1970.rounded(.down)), form: .utc)
    }

    /// A moment as a time in a zone that the calendar defines.
    public init(_ date: Date, in timeZone: ICalendarTimeZone) {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down)) + (timeZone.utcOffset(at: date) ?? 0)
        self = ICalendarDateTime(wallClockSeconds: seconds, form: .zoned(timeZone.id))
    }

    /// The day a moment is on in a time zone, for an all-day event.
    public init(dayOf date: Date, in timeZone: TimeZone) {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down)) + timeZone.secondsFromGMT(for: date)
        self = ICalendarDateTime(wallClockSeconds: seconds, form: .date)
        (hour, minute, second) = (0, 0, 0)
    }

    private init(wallClockSeconds: Int, form: Form) {
        self = ICalendarTimeZone.dateTime(fromWallClockSeconds: wallClockSeconds)
        self.form = form
    }
}

extension ICalendarDuration: CustomStringConvertible {
    /// The duration as RFC 5545 writes it, such as "-PT15M". RFC 5545 doesn't allow weeks with anything else, so weeks beside
    /// other units are written as days.
    public var description: String {
        let hasTime = hours != 0 || minutes != 0 || seconds != 0
        var text = isNegative ? "-P" : "P"
        if weeks != 0, days == 0, !hasTime {
            return text + "\(weeks)W"
        }
        let days = weeks * 7 + self.days
        if days != 0 {
            text += "\(days)D"
        }
        guard hasTime || days == 0 else {
            return text
        }
        text += "T"
        if hours != 0 {
            text += "\(hours)H"
        }
        // RFC 5545 doesn't allow hours and seconds without the minutes between them.
        if minutes != 0 || (hours != 0 && seconds != 0) {
            text += "\(minutes)M"
        }
        if seconds != 0 || (hours == 0 && minutes == 0) {
            text += "\(seconds)S"
        }
        return text
    }
}

extension ICalendarRecurrenceRule: CustomStringConvertible {
    /// A rule with a frequency. Set its other parts after making it.
    public init(frequency: Frequency, interval: Int = 1, count: Int? = nil, until: ICalendarDateTime? = nil) {
        self.frequency = frequency
        self.interval = interval
        self.count = count
        self.until = until
        bySecond = []
        byMinute = []
        byHour = []
        byDay = []
        byMonthDay = []
        byYearDay = []
        byWeekNumber = []
        byMonth = []
        bySetPosition = []
        weekStart = .monday
        parts = [:]
    }

    private static let knownParts: Set<String> = ["FREQ", "INTERVAL", "COUNT", "UNTIL", "BYSECOND", "BYMINUTE", "BYHOUR", "BYDAY", "BYMONTHDAY",
                                                  "BYYEARDAY", "BYWEEKNO", "BYMONTH", "BYSETPOS", "WKST"]

    /// The rule as RFC 5545 writes it, from the typed values. Parts of a rule that was read and that this type has no value
    /// for are written after them, from ``parts``.
    public var description: String {
        var texts = ["FREQ=\(frequency.rawValue)"]
        func add(_ name: String, _ values: [Int]) {
            if !values.isEmpty {
                texts.append("\(name)=" + values.map(String.init).joined(separator: ","))
            }
        }
        if interval != 1 {
            add("INTERVAL", [interval])
        }
        if let count {
            add("COUNT", [count])
        }
        if let until {
            texts.append("UNTIL=\(until)")
        }
        add("BYSECOND", bySecond)
        add("BYMINUTE", byMinute)
        add("BYHOUR", byHour)
        if !byDay.isEmpty {
            texts.append("BYDAY=" + byDay.map { ($0.ordinal.map(String.init) ?? "") + $0.weekday.rawValue }.joined(separator: ","))
        }
        add("BYMONTHDAY", byMonthDay)
        add("BYYEARDAY", byYearDay)
        add("BYWEEKNO", byWeekNumber)
        add("BYMONTH", byMonth)
        add("BYSETPOS", bySetPosition)
        if weekStart != .monday {
            texts.append("WKST=\(weekStart.rawValue)")
        }
        for (name, value) in parts.sorted(by: { $0.key < $1.key }) where !Self.knownParts.contains(name) {
            texts.append("\(name)=\(value)")
        }
        return texts.joined(separator: ";")
    }
}

extension ICalendarTimeZone {
    /// When a zone's offset changes each year: on a day of the week counted in a month, at a time on the clock before the
    /// change. This is how Windows describes its time zones.
    public struct YearlyChange: Sendable, Hashable {
        public var month: Int
        /// Which one in the month: 1 for the first and -1 for the last.
        public var ordinal: Int
        public var weekday: ICalendarRecurrenceRule.Weekday
        public var hour: Int
        public var minute: Int

        public init(month: Int, ordinal: Int, weekday: ICalendarRecurrenceRule.Weekday, hour: Int, minute: Int = 0) {
            self.month = month
            self.ordinal = ordinal
            self.weekday = weekday
            self.hour = hour
            self.minute = minute
        }
    }

    /// A zone with the same offset all year, or with daylight saving time that starts and ends by the same rule each year.
    ///
    /// - Parameters:
    ///   - id: The `TZID` that times in the zone have.
    ///   - standardOffset: The offset from UTC in seconds, east positive.
    ///   - daylight: The offset in daylight saving time, and when that starts and ends.
    public init(id: String, standardOffset: Int, daylight: (offset: Int, start: YearlyChange, end: YearlyChange)? = nil) {
        func observance(_ name: String, from: Int, to: Int, at change: YearlyChange?) -> ICalendarComponent {
            // The rule applies from 1601, as it does in the calendars Outlook writes.
            let start = ICalendarDateTime(year: 1601, month: 1, day: 1, hour: change?.hour ?? 0, minute: change?.minute ?? 0, form: .floating)
            var properties = [ICalendarProperty(name: "DTSTART", dateTime: start),
                              ICalendarProperty(name: "TZOFFSETFROM", value: ICalendarTimeZone.text(offset: from)),
                              ICalendarProperty(name: "TZOFFSETTO", value: ICalendarTimeZone.text(offset: to))]
            if let change {
                var rule = ICalendarRecurrenceRule(frequency: .yearly)
                rule.byDay = [.init(ordinal: change.ordinal, weekday: change.weekday)]
                rule.byMonth = [change.month]
                properties.append(ICalendarProperty(recurrenceRule: rule))
            }
            return ICalendarComponent(name: name, properties: properties)
        }

        var observances = [observance("STANDARD", from: daylight?.offset ?? standardOffset, to: standardOffset, at: daylight?.end)]
        if let daylight {
            observances.append(observance("DAYLIGHT", from: standardOffset, to: daylight.offset, at: daylight.start))
        }
        self.init(component: ICalendarComponent(name: "VTIMEZONE", properties: [ICalendarProperty(name: "TZID", value: id)], components: observances))
    }

    /// The zone's most recent rule: its offsets in seconds, and when daylight saving time starts and ends each year.
    ///
    /// `daylight` is nil if the zone doesn't have daylight saving time, or its last rule for it has ended. The whole value is nil
    /// if the zone changes on something other than a day of the week counted in a month.
    public var yearlyRule: (standardOffset: Int, daylight: (offset: Int, start: YearlyChange, end: YearlyChange)?)? {
        func latest(isDaylight: Bool) -> Observance? {
            return observances.filter { $0.isDaylight == isDaylight }.max { $0.start.wallClockSeconds < $1.start.wallClockSeconds }
        }
        guard let standard = latest(isDaylight: false) else {
            return nil
        }
        guard let daylight = latest(isDaylight: true), daylight.rule?.until == nil, daylight.rule?.count == nil else {
            return (standard.offsetTo, nil)
        }
        guard let start = daylight.yearlyChange, let end = standard.yearlyChange else {
            return nil
        }
        return (standard.offsetTo, (daylight.offsetTo, start, end))
    }

    /// An offset as RFC 5545 writes it, such as "+0100". Seconds are written only if there are any.
    private static func text(offset: Int) -> String {
        let seconds = abs(offset)
        let text = String(format: "%@%02d%02d", offset < 0 ? "-" : "+", seconds / 3_600, seconds / 60 % 60)
        return seconds % 60 == 0 ? text : text + String(format: "%02d", seconds % 60)
    }
}

private extension ICalendarTimeZone.Observance {
    var yearlyChange: ICalendarTimeZone.YearlyChange? {
        guard let rule, rule.frequency == .yearly, rule.interval == 1, rule.until == nil, rule.count == nil,
              rule.byMonth.count == 1, rule.byDay.count == 1, let ordinal = rule.byDay[0].ordinal,
              rule.byMonthDay.isEmpty, rule.byYearDay.isEmpty, rule.byWeekNumber.isEmpty, rule.bySetPosition.isEmpty else {
            return nil
        }
        return .init(month: rule.byMonth[0], ordinal: ordinal, weekday: rule.byDay[0].weekday, hour: start.hour, minute: start.minute)
    }
}
