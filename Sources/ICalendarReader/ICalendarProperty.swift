//
//  ICalendarProperty.swift
//  ICalendarReader
//

import Foundation

/// A property of a component, such as `SUMMARY:Lunch` or `DTSTART;TZID=Europe/London:20261218T120000`.
///
/// The value is kept as written, apart from line folding. Use ``text`` for a property whose value is text, which undoes
/// the escaping RFC 5545 gives text, and the other typed values for dates, durations and the rest.
public struct ICalendarProperty: Sendable, Hashable {
    /// The property's name, in upper case, such as "SUMMARY" or "X-MICROSOFT-CDO-BUSYSTATUS".
    public var name: String
    /// The parameters between the name and the colon, in the order they're written.
    public var parameters: [ICalendarParameter]
    /// The value after the colon, as written.
    public var value: String

    public init(name: String, parameters: [ICalendarParameter] = [], value: String) {
        self.name = name.uppercased()
        self.parameters = parameters
        self.value = value
    }

    init(uppercasedName name: String, parameters: [ICalendarParameter], value: String) {
        self.name = name
        self.parameters = parameters
        self.value = value
    }

    /// The first value of the parameter with this name, compared without regard to case, or nil if there isn't one.
    public func parameter(_ name: String) -> String? {
        let name = ASCII.uppercased(name)
        return parameters.first { $0.name == name }?.values.first
    }

    /// Every value of the parameters with this name. A parameter can have several values separated by commas, such as
    /// `MEMBER="mailto:a@example.com","mailto:b@example.com"`.
    public func parameterValues(_ name: String) -> [String] {
        let name = ASCII.uppercased(name)
        return parameters.filter { $0.name == name }.flatMap(\.values)
    }

    /// The value read as text: `\n` and `\N` become line breaks, and `\\`, `\;` and `\,` become the character after the
    /// backslash.
    public var text: String {
        return ICalendarProperty.unescape(value)
    }

    /// The value read as a list of text values separated by commas, such as the value of `CATEGORIES`. A comma escaped
    /// with a backslash doesn't separate values.
    public var texts: [String] {
        let backslash = UInt8(ascii: "\\")
        let comma = UInt8(ascii: ",")
        var values: [String] = []
        var start = value.utf8.startIndex
        var escaped = false
        for index in value.utf8.indices {
            let byte = value.utf8[index]
            if escaped {
                escaped = false
            } else if byte == backslash {
                escaped = true
            } else if byte == comma {
                values.append(ICalendarProperty.unescape(String(value[start..<index])))
                start = value.utf8.index(after: index)
            }
        }
        values.append(ICalendarProperty.unescape(String(value[start...])))
        return values
    }

    /// The value read as a date or a date and time, or nil if it's neither. A property with several dates, such as
    /// `EXDATE`, gives the first; ``dateTimes`` gives them all.
    public var dateTime: ICalendarDateTime? {
        return dateTimes.first
    }

    /// The value read as a list of dates or dates and times separated by commas, such as the value of `EXDATE` or `RDATE`.
    /// Values that can't be read are left out.
    public var dateTimes: [ICalendarDateTime] {
        let isDate = parameter("VALUE").map(ASCII.uppercased) == "DATE"
        let timeZone = parameter("TZID")
        return ASCII.withUTF8(value) { bytes in
            bytes.split(separator: UInt8(ascii: ","), omittingEmptySubsequences: true).compactMap { part in
                var part = UnsafeBufferPointer(rebasing: part)
                while let first = part.first, ASCII.isSpace(first) {
                    part = UnsafeBufferPointer(rebasing: part.dropFirst())
                }
                while let last = part.last, ASCII.isSpace(last) {
                    part = UnsafeBufferPointer(rebasing: part.dropLast())
                }
                return ICalendarDateTime(bytes: part, isDate: isDate, timeZoneID: timeZone)
            }
        }
    }

    /// The value read as a duration, such as the value of `DURATION` or of a `TRIGGER` relative to the start.
    public var duration: ICalendarDuration? {
        return ICalendarDuration(value)
    }

    /// The value read as a recurrence rule, such as the value of `RRULE`.
    public var recurrenceRule: ICalendarRecurrenceRule? {
        return ICalendarRecurrenceRule(value)
    }

    /// The value and parameters read as a calendar user, such as the value of `ORGANIZER` or `ATTENDEE`.
    public var calendarUser: ICalendarUser {
        return ICalendarUser(property: self)
    }

    /// The value read as an integer, such as the value of `SEQUENCE` or `PRIORITY`.
    public var integer: Int? {
        return Int(ASCII.trimmed(value))
    }

    static func unescape(_ text: String) -> String {
        let backslash = UInt8(ascii: "\\")
        guard text.utf8.contains(backslash) else {
            return text
        }

        var result: [UInt8] = []
        result.reserveCapacity(text.utf8.count)
        var escaped = false
        for byte in text.utf8 {
            if escaped {
                result.append(byte == UInt8(ascii: "n") || byte == UInt8(ascii: "N") ? UInt8(ascii: "\n") : byte)
                escaped = false
            } else if byte == backslash {
                escaped = true
            } else {
                result.append(byte)
            }
        }
        if escaped {
            result.append(backslash)
        }
        return String(decoding: result, as: UTF8.self)
    }
}

/// A parameter of a property, such as `TZID=Europe/London` or `CN="Smith, Alice"`.
public struct ICalendarParameter: Sendable, Hashable {
    /// The parameter's name, in upper case.
    public var name: String
    /// The parameter's values, without the quotes around quoted values. Most parameters have one value.
    public var values: [String]

    public init(name: String, values: [String]) {
        self.name = name.uppercased()
        self.values = values
    }

    init(uppercasedName name: String, values: [String]) {
        self.name = name
        self.values = values
    }
}

/// A calendar user, such as an event's organizer or an attendee: an address and the parameters that describe them.
public struct ICalendarUser: Sendable, Hashable {
    /// The address as written, usually a `mailto:` URI.
    public var address: String
    /// The user's name, from the `CN` parameter.
    public var name: String?
    /// The user's part in the event, from the `ROLE` parameter: "REQ-PARTICIPANT" (the default), "OPT-PARTICIPANT",
    /// "NON-PARTICIPANT" or "CHAIR".
    public var role: String
    /// Whether the user has accepted, from the `PARTSTAT` parameter: "NEEDS-ACTION" (the default), "ACCEPTED", "DECLINED",
    /// "TENTATIVE" or "DELEGATED" for an event.
    public var participationStatus: String
    /// Whether a reply is asked for, from the `RSVP` parameter.
    public var expectsReply: Bool
    /// What kind of user this is, from the `CUTYPE` parameter: "INDIVIDUAL" (the default), "GROUP", "RESOURCE", "ROOM" or
    /// "UNKNOWN".
    public var userType: String
    /// Who the user acts for, from the `SENT-BY` parameter.
    public var sentBy: String?

    init(property: ICalendarProperty) {
        address = property.value
        name = property.parameter("CN")
        role = property.parameter("ROLE").map(ASCII.uppercased) ?? "REQ-PARTICIPANT"
        participationStatus = property.parameter("PARTSTAT").map(ASCII.uppercased) ?? "NEEDS-ACTION"
        expectsReply = property.parameter("RSVP").map(ASCII.uppercased) == "TRUE"
        userType = property.parameter("CUTYPE").map(ASCII.uppercased) ?? "INDIVIDUAL"
        sentBy = property.parameter("SENT-BY")
    }

    /// The email address: the address without a `mailto:` prefix, or nil if the address isn't a `mailto:` URI.
    public var email: String? {
        let prefix = address.utf8.prefix(7)
        guard prefix.count == 7, zip(prefix, "mailto:".utf8).allSatisfy({ ($0 | 0x20) == $1 }) else {
            return nil
        }
        return String(address.dropFirst(7))
    }
}
