//
//  ICalendar.swift
//  ICalendarReader
//

import Foundation

/// An iCalendar object ([RFC 5545](https://www.rfc-editor.org/rfc/rfc5545)): the `VCALENDAR` component of an .ics file
/// or of a `text/calendar` part of an email, such as a meeting request.
public struct ICalendar: Sendable, Hashable {
    /// The `VCALENDAR` component, with every property and component as written.
    public var component: ICalendarComponent
    /// What the reader worked around, such as a line it couldn't read or a component with no `END:` line.
    public var issues: [String]

    /// Reads the first `VCALENDAR` in the data. The data is read as UTF-8, or as ISO Latin-1 if it isn't valid UTF-8.
    public init(data: Data) throws {
        guard let first = try ICalendar.calendars(in: data).first else {
            throw ICalendarError.noCalendar
        }
        self = first
    }

    /// Reads the first `VCALENDAR` in the text.
    public init(string: String) throws {
        guard let first = try ICalendar.calendars(in: string).first else {
            throw ICalendarError.noCalendar
        }
        self = first
    }

    /// Reads the first `VCALENDAR` in a file.
    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    init(component: ICalendarComponent, issues: [String]) {
        self.component = component
        self.issues = issues
    }

    /// Every `VCALENDAR` in the data. Most files have one, but RFC 5545 allows several one after another.
    public static func calendars(in data: Data) throws -> [ICalendar] {
        let calendars = data.withUnsafeBytes { raw -> [ICalendar] in
            var bytes = raw.bindMemory(to: UInt8.self)
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
                bytes = UnsafeBufferPointer(rebasing: bytes[3...])
            }
            if ContentLineParser.isValidUTF8(bytes) {
                return ContentLineParser.parse(bytes)
            }
            // Data that isn't UTF-8 is read as ISO Latin-1, where every byte is a character.
            var latin1 = String(decoding: bytes.lazy.map { UInt16($0) }, as: UTF16.self)
            return latin1.withUTF8 { ContentLineParser.parse($0) }
        }
        guard !calendars.isEmpty else {
            throw ICalendarError.noCalendar
        }
        return calendars
    }

    /// Every `VCALENDAR` in the text.
    public static func calendars(in text: String) throws -> [ICalendar] {
        var text = text
        let calendars = text.withUTF8 { ContentLineParser.parse($0) }
        guard !calendars.isEmpty else {
            throw ICalendarError.noCalendar
        }
        return calendars
    }

    // MARK: - Calendar properties

    /// What the calendar is for when it's sent in a message, from `METHOD`: "REQUEST" for a meeting request, "CANCEL" for
    /// a cancellation, "REPLY" for an attendee's answer, "PUBLISH" for a calendar that's only shared, and others. Nil for
    /// a calendar that isn't part of a scheduling message.
    public var method: String? {
        return component["METHOD"]?.value.uppercased()
    }

    /// The program that wrote the calendar, from `PRODID`.
    public var productID: String? {
        return component["PRODID"]?.text
    }

    /// The iCalendar version, from `VERSION`. RFC 5545 calendars are "2.0".
    public var version: String? {
        return component["VERSION"]?.value
    }

    /// The calendar's name, from `X-WR-CALNAME` or RFC 7986's `NAME`.
    public var name: String? {
        return (component["NAME"] ?? component["X-WR-CALNAME"])?.text
    }

    /// The events in the calendar.
    public var events: [ICalendarEvent] {
        let timeZones = self.timeZones
        return component.components(named: "VEVENT").map { ICalendarEvent(component: $0, timeZones: timeZones) }
    }

    /// The to-dos in the calendar.
    public var todos: [ICalendarTodo] {
        let timeZones = self.timeZones
        return component.components(named: "VTODO").map { ICalendarTodo(component: $0, timeZones: timeZones) }
    }

    /// The time zones the calendar defines, by their `TZID`.
    public var timeZones: [String: ICalendarTimeZone] {
        var timeZones: [String: ICalendarTimeZone] = [:]
        for component in component.components(named: "VTIMEZONE") {
            if let id = component["TZID"]?.value {
                timeZones[id] = ICalendarTimeZone(component: component)
            }
        }
        return timeZones
    }

    /// The moment a date and time in this calendar refers to.
    ///
    /// A time in UTC needs nothing more. A time with a `TZID` uses the calendar's `VTIMEZONE` with that ID, or, if it has
    /// none, the system's time zone with that identifier. A floating time, with neither, and a time whose zone can't be
    /// found use `floatingTimeZone`. A date with no time refers to its first moment in `floatingTimeZone`.
    public func date(_ dateTime: ICalendarDateTime, floatingTimeZone: TimeZone = .current) -> Date? {
        return dateTime.date(timeZones: timeZones, floatingTimeZone: floatingTimeZone)
    }
}

/// Why an iCalendar object couldn't be read.
public enum ICalendarError: Error, Sendable, Equatable {
    /// The data has no `BEGIN:VCALENDAR` line.
    case noCalendar
}

/// Reads content lines (RFC 5545 section 3.1) into components.
///
/// The parser works on UTF-8 bytes. Strings are made only for the names, parameters and values it keeps, and the names
/// and parameters of most properties are short enough to be stored in the string itself without allocating memory.
enum ContentLineParser {
    static let space = UInt8(ascii: " ")
    static let tab = UInt8(ascii: "\t")
    static let lineFeed = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")
    static let colon = UInt8(ascii: ":")
    static let semicolon = UInt8(ascii: ";")
    static let equals = UInt8(ascii: "=")
    static let comma = UInt8(ascii: ",")
    static let quote = UInt8(ascii: "\"")

    static func parse(_ bytes: UnsafeBufferPointer<UInt8>) -> [ICalendar] {
        var calendars: [ICalendar] = []
        var stack: [ICalendarComponent] = []
        var issues: [String] = []
        // Text outside any calendar and components skipped inside one are counted rather than kept.
        var skippedDepth = 0

        forEachLine(bytes) { number, line in
            // Empty lines, and lines of spaces at the start of the data, are skipped. A line that starts with a space
            // anywhere else continues the line before it.
            guard let first = line.first else {
                return
            }
            if (first == space || first == tab) && !line.contains(where: { $0 != space && $0 != tab }) {
                return
            }
            if let (isBegin, name) = beginOrEnd(line) {
                if isBegin {
                    if skippedDepth > 0 || (stack.isEmpty && name != "VCALENDAR") {
                        if skippedDepth == 0 {
                            issues.append("Line \(number) begins a \(name) outside a VCALENDAR, which was skipped.")
                        }
                        skippedDepth += 1
                    } else {
                        stack.append(ICalendarComponent(uppercasedName: name))
                    }
                    return
                }
                if skippedDepth > 0 {
                    skippedDepth -= 1
                    return
                }
                guard let index = stack.lastIndex(where: { $0.name == name }) else {
                    if !stack.isEmpty {
                        issues.append("Line \(number) ends a \(name) that wasn't begun.")
                    }
                    return
                }
                // Components begun after this one and never ended are closed here.
                while stack.count - 1 > index {
                    let unclosed = stack.removeLast()
                    issues.append("A \(unclosed.name) has no END line and was ended at line \(number).")
                    close(unclosed, stack: &stack, calendars: &calendars, issues: &issues)
                }
                close(stack.removeLast(), stack: &stack, calendars: &calendars, issues: &issues)
                return
            }

            if stack.isEmpty || skippedDepth > 0 {
                return
            }
            guard let property = parseLine(line) else {
                issues.append("Line \(number) isn't a property and was skipped.")
                return
            }
            stack[stack.count - 1].properties.append(property)
        }

        while let unclosed = stack.popLast() {
            issues.append("A \(unclosed.name) has no END line and was ended at the end of the data.")
            close(unclosed, stack: &stack, calendars: &calendars, issues: &issues)
        }
        // Each calendar has the issues found while it was read. Issues after the last calendar go with it.
        if let last = calendars.indices.last {
            calendars[last].issues += issues
        }
        return calendars
    }

    private static func close(_ component: ICalendarComponent, stack: inout [ICalendarComponent], calendars: inout [ICalendar], issues: inout [String]) {
        if stack.isEmpty {
            calendars.append(ICalendar(component: component, issues: issues))
            issues = []
        } else {
            stack[stack.count - 1].components.append(component)
        }
    }

    /// Calls `body` with each content line, with the folded lines that continue it joined to it (RFC 5545 section 3.1),
    /// and the number of the line it starts on. A line that begins with a space or a tab continues the line before it,
    /// without that first character. Lines can end with CRLF, as RFC 5545 requires, or with LF alone.
    ///
    /// Most lines aren't folded, and are passed without being copied.
    static func forEachLine(_ bytes: UnsafeBufferPointer<UInt8>, _ body: (Int, UnsafeBufferPointer<UInt8>) -> Void) {
        guard let base = bytes.baseAddress else {
            return
        }
        var joined: [UInt8] = []
        var pending: (number: Int, start: Int, end: Int)?
        var isJoined = false

        func flush() {
            guard let line = pending else {
                return
            }
            if isJoined {
                joined.withUnsafeBufferPointer { body(line.number, $0) }
            } else {
                body(line.number, UnsafeBufferPointer(start: base + line.start, count: line.end - line.start))
            }
            pending = nil
            isJoined = false
        }

        var start = 0
        var number = 0
        while start < bytes.count || (start == bytes.count && number == 0) {
            number += 1
            var end = start
            if let found = memchr(base + start, Int32(lineFeed), bytes.count - start) {
                end = base.distance(to: found.assumingMemoryBound(to: UInt8.self))
            } else {
                end = bytes.count
            }
            let next = end + 1
            if end > start && base[end - 1] == carriageReturn {
                end -= 1
            }

            if end > start, base[start] == space || base[start] == tab, let line = pending {
                if !isJoined {
                    joined.removeAll(keepingCapacity: true)
                    joined.append(contentsOf: UnsafeBufferPointer(start: base + line.start, count: line.end - line.start))
                    isJoined = true
                }
                joined.append(contentsOf: UnsafeBufferPointer(start: base + start + 1, count: end - start - 1))
            } else {
                flush()
                pending = (number, start, end)
            }
            start = next
        }
        flush()
    }

    /// Whether a line is a `BEGIN:` or `END:` line, and the component's name in upper case if it is.
    static func beginOrEnd(_ line: UnsafeBufferPointer<UInt8>) -> (isBegin: Bool, name: String)? {
        let isBegin: Bool
        let nameStart: Int
        if line.count >= 6 && matchesUppercased(line, "BEGIN:") {
            isBegin = true
            nameStart = 6
        } else if line.count >= 4 && matchesUppercased(line, "END:") {
            isBegin = false
            nameStart = 4
        } else {
            return nil
        }
        var name = UnsafeBufferPointer(rebasing: line[nameStart...])
        while let last = name.last, last == space || last == tab {
            name = UnsafeBufferPointer(rebasing: name.dropLast())
        }
        while let first = name.first, first == space || first == tab {
            name = UnsafeBufferPointer(rebasing: name.dropFirst())
        }
        return (isBegin, uppercasedString(name))
    }

    /// Whether the bytes start with a prefix of upper-case ASCII letters and punctuation, ignoring the case of the bytes.
    static func matchesUppercased(_ bytes: UnsafeBufferPointer<UInt8>, _ prefix: StaticString) -> Bool {
        let prefixBytes = UnsafeBufferPointer(start: prefix.utf8Start, count: prefix.utf8CodeUnitCount)
        for index in 0..<prefixBytes.count {
            var byte = bytes[index]
            if byte >= 0x61 && byte <= 0x7A {
                byte -= 0x20
            }
            if byte != prefixBytes[index] {
                return false
            }
        }
        return true
    }

    /// The bytes as a string, with ASCII letters in upper case. Names in iCalendar are ASCII.
    static func uppercasedString(_ bytes: UnsafeBufferPointer<UInt8>) -> String {
        if !bytes.contains(where: { $0 >= 0x61 && $0 <= 0x7A }) {
            return String(decoding: bytes, as: UTF8.self)
        }
        return String(decoding: bytes.map { $0 >= 0x61 && $0 <= 0x7A ? $0 - 0x20 : $0 }, as: UTF8.self)
    }

    static func trimmed(_ bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8> {
        var bytes = bytes
        while let first = bytes.first, first == space || first == tab {
            bytes = UnsafeBufferPointer(rebasing: bytes.dropFirst())
        }
        while let last = bytes.last, last == space || last == tab {
            bytes = UnsafeBufferPointer(rebasing: bytes.dropLast())
        }
        return bytes
    }

    /// Reads `name *(";" param) ":" value`. Parameter values can be quoted, and a quoted value can contain ";", ":" and
    /// ",". Returns nil for a line with no colon or no name.
    static func parseLine(_ line: UnsafeBufferPointer<UInt8>) -> ICalendarProperty? {
        var index = 0
        let count = line.count

        func readName() -> UnsafeBufferPointer<UInt8> {
            let start = index
            while index < count {
                let byte = line[index]
                if byte == semicolon || byte == colon || byte == equals {
                    break
                }
                index += 1
            }
            return trimmed(UnsafeBufferPointer(rebasing: line[start..<index]))
        }

        let name = readName()
        guard !name.isEmpty else {
            return nil
        }

        var parameters: [ICalendarParameter] = []
        while index < count, line[index] == semicolon {
            index += 1
            let parameterName = readName()
            var values: [String] = []
            if index < count, line[index] == equals {
                index += 1
                while true {
                    var value: String
                    if index < count, line[index] == quote {
                        index += 1
                        let start = index
                        while index < count, line[index] != quote {
                            index += 1
                        }
                        value = String(decoding: UnsafeBufferPointer(rebasing: line[start..<index]), as: UTF8.self)
                        index = min(index + 1, count)
                        // Anything between the closing quote and the next separator is kept, as some programs write it.
                        let extraStart = index
                        while index < count, line[index] != comma, line[index] != semicolon, line[index] != colon {
                            index += 1
                        }
                        if index > extraStart {
                            value += String(decoding: UnsafeBufferPointer(rebasing: line[extraStart..<index]), as: UTF8.self)
                        }
                    } else {
                        let start = index
                        while index < count, line[index] != comma, line[index] != semicolon, line[index] != colon {
                            index += 1
                        }
                        value = String(decoding: UnsafeBufferPointer(rebasing: line[start..<index]), as: UTF8.self)
                    }
                    values.append(ICalendarParameterValue.decode(value))
                    if index < count, line[index] == comma {
                        index += 1
                        continue
                    }
                    break
                }
            }
            if !parameterName.isEmpty {
                parameters.append(ICalendarParameter(uppercasedName: uppercasedString(parameterName), values: values))
            }
        }

        guard index < count, line[index] == colon else {
            return nil
        }
        let value = String(decoding: UnsafeBufferPointer(rebasing: line[(index + 1)...]), as: UTF8.self)
        return ICalendarProperty(uppercasedName: uppercasedString(name), parameters: parameters, value: value)
    }

    /// Whether the bytes are valid UTF-8. Data that is all ASCII, as most calendars are, is checked 8 bytes at a time.
    static func isValidUTF8(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard let base = bytes.baseAddress else {
            return true
        }
        var index = 0
        while index + 8 <= bytes.count {
            if UnsafeRawPointer(base + index).loadUnaligned(as: UInt64.self) & 0x8080_8080_8080_8080 != 0 {
                break
            }
            index += 8
        }
        let rest = UnsafeBufferPointer(rebasing: bytes[index...])
        if !rest.contains(where: { $0 >= 0x80 }) {
            return true
        }
        return String(bytes: rest, encoding: .utf8) != nil
    }
}

/// RFC 6868's escapes in parameter values: `^n` for a line break, `^'` for a double quote and `^^` for a caret.
enum ICalendarParameterValue {
    static func decode(_ value: String) -> String {
        let caret = UInt8(ascii: "^")
        guard value.utf8.contains(caret) else {
            return value
        }

        var result: [UInt8] = []
        result.reserveCapacity(value.utf8.count)
        var iterator = value.utf8.makeIterator()
        while let byte = iterator.next() {
            guard byte == caret else {
                result.append(byte)
                continue
            }
            switch iterator.next() {
            case UInt8(ascii: "n"):
                result.append(UInt8(ascii: "\n"))
            case UInt8(ascii: "'"):
                result.append(UInt8(ascii: "\""))
            case caret:
                result.append(caret)
            case let other?:
                result.append(caret)
                result.append(other)
            case nil:
                result.append(caret)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}
