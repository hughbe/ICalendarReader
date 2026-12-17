//
//  ICalendarEvent.swift
//  ICalendarReader
//

import Foundation

/// An event (`VEVENT`), such as a meeting or an appointment.
///
/// Each property reads the event's component. ``component`` has every property as written, including ones this type
/// doesn't read, such as Microsoft's `X-MICROSOFT-` properties.
public struct ICalendarEvent: Sendable, Hashable {
    /// The `VEVENT` component.
    public var component: ICalendarComponent
    /// The time zones of the calendar the event is in, by their `TZID`, used to read its times.
    public var timeZones: [String: ICalendarTimeZone]

    public init(component: ICalendarComponent, timeZones: [String: ICalendarTimeZone] = [:]) {
        self.component = component
        self.timeZones = timeZones
    }

    init(component: ICalendarComponent, calendar: ICalendar) {
        self.init(component: component, timeZones: calendar.timeZones)
    }

    /// The event's unique ID, from `UID`. A meeting request, its updates and its cancellation have the same ID.
    public var uid: String? {
        return component["UID"]?.value
    }

    /// The event's title, from `SUMMARY`.
    public var summary: String? {
        return component["SUMMARY"]?.text
    }

    /// The event's description, from `DESCRIPTION`. Outlook puts the meeting request's body here as plain text.
    public var description: String? {
        return component["DESCRIPTION"]?.text
    }

    /// Where the event is, from `LOCATION`.
    public var location: String? {
        return component["LOCATION"]?.text
    }

    /// The start, from `DTSTART`, as written.
    public var start: ICalendarDateTime? {
        return component["DTSTART"]?.dateTime
    }

    /// The end, from `DTEND` as written, or nil if the event gives a duration instead or neither.
    public var end: ICalendarDateTime? {
        return component["DTEND"]?.dateTime
    }

    /// The length, from `DURATION`, if the event gives one instead of an end.
    public var duration: ICalendarDuration? {
        return component["DURATION"]?.duration
    }

    /// Whether the event lasts whole days: its start is a date with no time.
    public var isAllDay: Bool {
        return start?.isDate ?? false
    }

    /// The moment the event starts. See ``ICalendar/date(_:floatingTimeZone:)`` for how times are read.
    public func startDate(floatingTimeZone: TimeZone = .current) -> Date? {
        return start?.date(timeZones: timeZones, floatingTimeZone: floatingTimeZone)
    }

    /// The moment the event ends: its `DTEND`, or its start plus its `DURATION`.
    ///
    /// RFC 5545 gives an event with neither a length of one day if it starts on a date, or no length if it starts at a
    /// time, and this returns that.
    public func endDate(floatingTimeZone: TimeZone = .current) -> Date? {
        if let end, let date = end.date(timeZones: timeZones, floatingTimeZone: floatingTimeZone) {
            return date
        }
        guard let start = startDate(floatingTimeZone: floatingTimeZone) else {
            return nil
        }
        if let duration {
            // Days and weeks are calendar days, so they're added in the start's time zone.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = floatingTimeZone
            let sign = duration.isNegative ? -1 : 1
            let days = calendar.date(byAdding: .day, value: sign * (duration.weeks * 7 + duration.days), to: start) ?? start
            return days.addingTimeInterval(TimeInterval(sign * (duration.hours * 3_600 + duration.minutes * 60 + duration.seconds)))
        }
        if isAllDay {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = floatingTimeZone
            return calendar.date(byAdding: .day, value: 1, to: start)
        }
        return start
    }

    /// Who organized the event, from `ORGANIZER`.
    public var organizer: ICalendarUser? {
        return component["ORGANIZER"]?.calendarUser
    }

    /// The people, rooms and resources invited, from each `ATTENDEE`.
    public var attendees: [ICalendarUser] {
        return component.properties(named: "ATTENDEE").map(\.calendarUser)
    }

    /// How the event repeats, from `RRULE`.
    public var recurrenceRule: ICalendarRecurrenceRule? {
        return component["RRULE"]?.recurrenceRule
    }

    /// Occurrences left out of the repeats, from every `EXDATE`.
    public var exceptionDates: [ICalendarDateTime] {
        return component.properties(named: "EXDATE").flatMap(\.dateTimes)
    }

    /// Occurrences added to the repeats, from every `RDATE`.
    public var additionalDates: [ICalendarDateTime] {
        return component.properties(named: "RDATE").flatMap(\.dateTimes)
    }

    /// Which occurrence of a repeating event this event replaces, from `RECURRENCE-ID`. Nil for an event that doesn't
    /// replace one.
    public var recurrenceID: ICalendarDateTime? {
        return component["RECURRENCE-ID"]?.dateTime
    }

    /// Whether the event is confirmed, from `STATUS`: "TENTATIVE", "CONFIRMED" or "CANCELLED".
    public var status: String? {
        return (component["STATUS"]?.value).map(ASCII.uppercased)
    }

    /// Whether the event shows the people in it as busy, from `TRANSP`. "OPAQUE", the default, means busy.
    public var transparency: String {
        return (component["TRANSP"]?.value).map(ASCII.uppercased) ?? "OPAQUE"
    }

    /// Outlook's busy status, from `X-MICROSOFT-CDO-BUSYSTATUS`: "FREE", "TENTATIVE", "BUSY" or "OOF" (out of office).
    public var microsoftBusyStatus: String? {
        return (component["X-MICROSOFT-CDO-BUSYSTATUS"]?.value).map(ASCII.uppercased)
    }

    /// Who can see the event's details, from `CLASS`: "PUBLIC", the default, "PRIVATE" or "CONFIDENTIAL".
    public var classification: String {
        return (component["CLASS"]?.value).map(ASCII.uppercased) ?? "PUBLIC"
    }

    /// The revision of the event, from `SEQUENCE`. An organizer raises it each time they change the meeting.
    public var sequence: Int {
        return component["SEQUENCE"]?.integer ?? 0
    }

    /// The priority, from `PRIORITY`: 1 is the highest, 9 the lowest and 0 means none.
    public var priority: Int {
        return component["PRIORITY"]?.integer ?? 0
    }

    /// The categories, from every `CATEGORIES`.
    public var categories: [String] {
        return component.properties(named: "CATEGORIES").flatMap(\.texts)
    }

    /// A web page about the event, from `URL`.
    public var url: URL? {
        return component["URL"].flatMap { URL(string: $0.value) }
    }

    /// When the event was created and last changed, from `CREATED` and `LAST-MODIFIED`.
    public var created: ICalendarDateTime? {
        return component["CREATED"]?.dateTime
    }

    public var lastModified: ICalendarDateTime? {
        return component["LAST-MODIFIED"]?.dateTime
    }

    /// When the calendar data was written, from `DTSTAMP`.
    public var timestamp: ICalendarDateTime? {
        return component["DTSTAMP"]?.dateTime
    }

    /// The event's reminders.
    public var alarms: [ICalendarAlarm] {
        return component.components(named: "VALARM").map(ICalendarAlarm.init)
    }

    /// The link to join an online meeting, from the properties Microsoft Teams, Zoom and Google Meet write, or from a
    /// meeting link in the description or location.
    public var onlineMeetingURL: URL? {
        for name in ["X-MICROSOFT-SKYPETEAMSMEETINGURL", "X-MICROSOFT-ONLINEMEETINGCONFLINK", "X-GOOGLE-CONFERENCE"] {
            if let url = component[name].flatMap({ URL(string: $0.value) }) {
                return url
            }
        }
        for property in component.properties(named: "CONFERENCE") {
            if let url = URL(string: property.value), url.scheme?.lowercased().hasPrefix("http") == true {
                return url
            }
        }
        for text in [location, description].compactMap({ $0 }) {
            if let url = ICalendarEvent.meetingLink(in: text) {
                return url
            }
        }
        return nil
    }

    /// Hosts whose links in a description are taken to be the link to join a meeting.
    static let meetingHosts = ["teams.microsoft.com", "teams.live.com", "zoom.us", "meet.google.com", "webex.com", "gotomeeting.com", "chime.aws"]

    /// The first http or https link in the text whose host is a meeting service. A link ends at white space or at one of
    /// the characters that usually surround one in text, such as ">" or a closing bracket.
    static func meetingLink(in text: String) -> URL? {
        var remaining = Substring(text)
        while let range = remaining.range(of: "http", options: .caseInsensitive) {
            let candidate = remaining[range.lowerBound...].prefix { !$0.isWhitespace && !"<>\"'()[]{}".contains($0) }
            remaining = remaining[range.upperBound...]
            guard let url = URL(string: String(candidate)), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let host = url.host?.lowercased() else {
                continue
            }
            if meetingHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                return url
            }
        }
        return nil
    }
}

/// A to-do (`VTODO`).
public struct ICalendarTodo: Sendable, Hashable {
    /// The `VTODO` component.
    public var component: ICalendarComponent
    /// The time zones of the calendar the to-do is in, by their `TZID`.
    public var timeZones: [String: ICalendarTimeZone]

    public init(component: ICalendarComponent, timeZones: [String: ICalendarTimeZone] = [:]) {
        self.component = component
        self.timeZones = timeZones
    }

    init(component: ICalendarComponent, calendar: ICalendar) {
        self.init(component: component, timeZones: calendar.timeZones)
    }

    public var uid: String? {
        return component["UID"]?.value
    }

    public var summary: String? {
        return component["SUMMARY"]?.text
    }

    public var description: String? {
        return component["DESCRIPTION"]?.text
    }

    /// When the to-do starts, from `DTSTART`.
    public var start: ICalendarDateTime? {
        return component["DTSTART"]?.dateTime
    }

    /// When the to-do is due, from `DUE`.
    public var due: ICalendarDateTime? {
        return component["DUE"]?.dateTime
    }

    /// When the to-do was done, from `COMPLETED`.
    public var completed: ICalendarDateTime? {
        return component["COMPLETED"]?.dateTime
    }

    /// How much of the to-do is done, from 0 to 100, from `PERCENT-COMPLETE`.
    public var percentComplete: Int? {
        return component["PERCENT-COMPLETE"]?.integer
    }

    /// From `STATUS`: "NEEDS-ACTION", "COMPLETED", "IN-PROCESS" or "CANCELLED".
    public var status: String? {
        return (component["STATUS"]?.value).map(ASCII.uppercased)
    }

    /// The priority, from `PRIORITY`: 1 is the highest, 9 the lowest and 0 means none.
    public var priority: Int {
        return component["PRIORITY"]?.integer ?? 0
    }

    public var alarms: [ICalendarAlarm] {
        return component.components(named: "VALARM").map(ICalendarAlarm.init)
    }
}

/// A reminder (`VALARM`) in an event or a to-do.
public struct ICalendarAlarm: Sendable, Hashable {
    /// The `VALARM` component.
    public var component: ICalendarComponent

    public init(component: ICalendarComponent) {
        self.component = component
    }

    /// What the reminder does, from `ACTION`: "DISPLAY", "AUDIO" or "EMAIL".
    public var action: String? {
        return (component["ACTION"]?.value).map(ASCII.uppercased)
    }

    /// How long before or after the event's start the reminder goes off, from a `TRIGGER` written as a duration. A
    /// reminder before the start has a negative duration. Nil for a trigger at a fixed time.
    public var triggerOffset: ICalendarDuration? {
        guard let trigger = component["TRIGGER"], trigger.parameter("VALUE")?.uppercased() != "DATE-TIME" else {
            return nil
        }
        return trigger.duration
    }

    /// Whether ``triggerOffset`` is from the end of the event rather than its start, from the trigger's `RELATED`
    /// parameter.
    public var triggerIsRelativeToEnd: Bool {
        return component["TRIGGER"]?.parameter("RELATED")?.uppercased() == "END"
    }

    /// The time the reminder goes off, from a `TRIGGER` written as a date and time.
    public var triggerDate: ICalendarDateTime? {
        guard let trigger = component["TRIGGER"], trigger.parameter("VALUE")?.uppercased() == "DATE-TIME" else {
            return nil
        }
        return trigger.dateTime
    }

    /// The reminder's text, from `DESCRIPTION`.
    public var description: String? {
        return component["DESCRIPTION"]?.text
    }
}
