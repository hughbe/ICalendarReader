import Foundation
import XCTest
@testable import ICalendarReader

final class ICalendarReaderTests: XCTestCase {
    /// A meeting request as Outlook writes one, with a Windows time zone name and CRLF line endings.
    static let outlookRequest = """
    BEGIN:VCALENDAR
    METHOD:REQUEST
    PRODID:Microsoft Exchange Server 2010
    VERSION:2.0
    BEGIN:VTIMEZONE
    TZID:GMT Standard Time
    BEGIN:STANDARD
    DTSTART:16010101T020000
    TZOFFSETFROM:+0100
    TZOFFSETTO:+0000
    RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10
    END:STANDARD
    BEGIN:DAYLIGHT
    DTSTART:16010101T010000
    TZOFFSETFROM:+0000
    TZOFFSETTO:+0100
    RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3
    END:DAYLIGHT
    END:VTIMEZONE
    BEGIN:VEVENT
    ORGANIZER;CN="Smith, Alice":mailto:alice@example.com
    ATTENDEE;ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE;CN=Bob Jones:
     mailto:bob@example.com
    ATTENDEE;ROLE=OPT-PARTICIPANT;PARTSTAT=ACCEPTED;CN=Carol:mailto:carol@examp
     le.com
    ATTENDEE;CUTYPE=RESOURCE;ROLE=NON-PARTICIPANT;CN=Room 4:mailto:room4@example.com
    DESCRIPTION;LANGUAGE=en-GB:Agenda:\\n1. Budget\\, Q1\\n2. Hiring\\; roles\\n\\n___
     _____\\nJoin: https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc/0?
     context=%7b%7d\\n
    UID:040000008200E00074C5B7101A82E00800000000
    SUMMARY;LANGUAGE=en-GB:Quarterly review
    DTSTART;TZID=GMT Standard Time:20260715T140000
    DTEND;TZID=GMT Standard Time:20260715T150000
    CLASS:PUBLIC
    PRIORITY:5
    DTSTAMP:20260701T090000Z
    TRANSP:OPAQUE
    STATUS:CONFIRMED
    SEQUENCE:2
    LOCATION;LANGUAGE=en-GB:Room 4
    X-MICROSOFT-CDO-BUSYSTATUS:TENTATIVE
    BEGIN:VALARM
    DESCRIPTION:REMINDER
    TRIGGER;RELATED=START:-PT15M
    ACTION:DISPLAY
    END:VALARM
    END:VEVENT
    END:VCALENDAR
    """.replacingOccurrences(of: "\n", with: "\r\n")

    func testReadsAnOutlookMeetingRequest() throws {
        let calendar = try ICalendar(string: Self.outlookRequest)
        XCTAssertEqual(calendar.method, "REQUEST")
        XCTAssertEqual(calendar.version, "2.0")
        XCTAssertEqual(calendar.productID, "Microsoft Exchange Server 2010")
        XCTAssertEqual(calendar.issues, [])

        let event = try XCTUnwrap(calendar.events.first)
        XCTAssertEqual(calendar.events.count, 1)
        XCTAssertEqual(event.summary, "Quarterly review")
        XCTAssertEqual(event.location, "Room 4")
        XCTAssertEqual(event.uid, "040000008200E00074C5B7101A82E00800000000")
        XCTAssertEqual(event.status, "CONFIRMED")
        XCTAssertEqual(event.sequence, 2)
        XCTAssertEqual(event.priority, 5)
        XCTAssertEqual(event.microsoftBusyStatus, "TENTATIVE")
        XCTAssertFalse(event.isAllDay)

        XCTAssertEqual(event.organizer?.name, "Smith, Alice")
        XCTAssertEqual(event.organizer?.email, "alice@example.com")

        let attendees = event.attendees
        XCTAssertEqual(attendees.map(\.name), ["Bob Jones", "Carol", "Room 4"])
        XCTAssertEqual(attendees.map(\.email), ["bob@example.com", "carol@example.com", "room4@example.com"])
        XCTAssertEqual(attendees.map(\.role), ["REQ-PARTICIPANT", "OPT-PARTICIPANT", "NON-PARTICIPANT"])
        XCTAssertEqual(attendees.map(\.participationStatus), ["NEEDS-ACTION", "ACCEPTED", "NEEDS-ACTION"])
        XCTAssertEqual(attendees.map(\.expectsReply), [true, false, false])
        XCTAssertEqual(attendees.map(\.userType), ["INDIVIDUAL", "INDIVIDUAL", "RESOURCE"])

        XCTAssertEqual(event.description, "Agenda:\n1. Budget, Q1\n2. Hiring; roles\n\n________\nJoin: https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc/0?context=%7b%7d\n")
        XCTAssertEqual(event.onlineMeetingURL?.absoluteString, "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc/0?context=%7b%7d")

        let alarm = try XCTUnwrap(event.alarms.first)
        XCTAssertEqual(alarm.action, "DISPLAY")
        XCTAssertEqual(alarm.triggerOffset?.totalSeconds, -900)
        XCTAssertFalse(alarm.triggerIsRelativeToEnd)
    }

    func testUsesTheCalendarsOwnTimeZone() throws {
        let calendar = try ICalendar(string: Self.outlookRequest)
        let event = try XCTUnwrap(calendar.events.first)
        XCTAssertEqual(event.start, ICalendarDateTime(year: 2026, month: 7, day: 15, hour: 14, form: .zoned("GMT Standard Time")))

        // 14:00 in British Summer Time is 13:00 UTC.
        let utc = try XCTUnwrap(ICalendarDateTime("20260715T130000Z")?.date())
        XCTAssertEqual(event.startDate(floatingTimeZone: TimeZone(identifier: "Asia/Tokyo")!), utc)
        XCTAssertEqual(event.endDate(), utc.addingTimeInterval(3_600))

        // In winter the zone is UTC.
        let zone = try XCTUnwrap(calendar.timeZones["GMT Standard Time"])
        XCTAssertEqual(zone.utcOffset(forLocal: ICalendarDateTime(year: 2026, month: 12, day: 1, hour: 9, form: .floating)), 0)
        // The clocks go forward at 01:00 on the last Sunday in March (29 March 2026) and back at 02:00 on the last Sunday
        // in October (25 October 2026).
        XCTAssertEqual(zone.utcOffset(forLocal: ICalendarDateTime(year: 2026, month: 3, day: 29, hour: 0, minute: 59, form: .floating)), 0)
        XCTAssertEqual(zone.utcOffset(forLocal: ICalendarDateTime(year: 2026, month: 3, day: 29, hour: 2, form: .floating)), 3_600)
        XCTAssertEqual(zone.utcOffset(forLocal: ICalendarDateTime(year: 2026, month: 10, day: 25, hour: 0, form: .floating)), 3_600)
        XCTAssertEqual(zone.utcOffset(forLocal: ICalendarDateTime(year: 2026, month: 10, day: 25, hour: 3, form: .floating)), 0)
        XCTAssertEqual(zone.utcOffset(at: utc), 3_600)
    }

    func testFallsBackToTheSystemTimeZoneWithThatIdentifier() throws {
        let calendar = try ICalendar(string: """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        DTSTART;TZID=America/New_York:20261218T090000
        END:VEVENT
        END:VCALENDAR
        """)
        let event = try XCTUnwrap(calendar.events.first)
        XCTAssertEqual(event.startDate(), ICalendarDateTime("20261218T140000Z")?.date())
    }

    func testReadsAllDayEventsAndDurations() throws {
        let calendar = try ICalendar(string: """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        SUMMARY:Holiday
        DTSTART;VALUE=DATE:20261224
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:Call
        DTSTART:20261218T100000Z
        DURATION:PT1H30M
        END:VEVENT
        END:VCALENDAR
        """)
        let utc = TimeZone(identifier: "UTC")!
        let holiday = calendar.events[0]
        XCTAssertTrue(holiday.isAllDay)
        XCTAssertEqual(holiday.start?.description, "20261224")
        let start = try XCTUnwrap(holiday.startDate(floatingTimeZone: utc))
        XCTAssertEqual(holiday.endDate(floatingTimeZone: utc), start.addingTimeInterval(86_400))

        let call = calendar.events[1]
        XCTAssertEqual(call.duration?.totalSeconds, 5_400)
        XCTAssertEqual(call.endDate(), ICalendarDateTime("20261218T113000Z")?.date())
    }

    func testReadsRecurrenceRules() throws {
        let rule = try XCTUnwrap(ICalendarRecurrenceRule("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,+2WE,-1FR;UNTIL=20270101T000000Z;WKST=SU"))
        XCTAssertEqual(rule.frequency, .weekly)
        XCTAssertEqual(rule.interval, 2)
        XCTAssertEqual(rule.byDay, [
            .init(weekday: .monday),
            .init(ordinal: 2, weekday: .wednesday),
            .init(ordinal: -1, weekday: .friday),
        ])
        XCTAssertEqual(rule.until, ICalendarDateTime(year: 2027, month: 1, day: 1, form: .utc))
        XCTAssertEqual(rule.weekStart, .sunday)
        XCTAssertNil(rule.count)
        XCTAssertNil(ICalendarRecurrenceRule("INTERVAL=2"))
        XCTAssertNil(ICalendarRecurrenceRule("FREQ=FORTNIGHTLY"))
    }

    func testReadsDurations() {
        XCTAssertEqual(ICalendarDuration("P1W")?.totalSeconds, 604_800)
        XCTAssertEqual(ICalendarDuration("-P1DT2H")?.totalSeconds, -93_600)
        XCTAssertEqual(ICalendarDuration("+PT45S")?.totalSeconds, 45)
        XCTAssertNil(ICalendarDuration("P"))
        XCTAssertNil(ICalendarDuration("PT"))
        XCTAssertNil(ICalendarDuration("P1H"))
        XCTAssertNil(ICalendarDuration("1D"))
    }

    func testReadsDateTimes() {
        XCTAssertEqual(ICalendarDateTime("20240229")?.form, .date)
        XCTAssertNil(ICalendarDateTime("20230229"))
        XCTAssertNil(ICalendarDateTime("20261318"))
        XCTAssertNil(ICalendarDateTime("20261218T250000"))
        XCTAssertNil(ICalendarDateTime("20261218T1200"))
        XCTAssertNil(ICalendarDateTime("20261218T120000", isDate: true))
        XCTAssertEqual(ICalendarDateTime("20261218T120000")?.form, .floating)
        XCTAssertEqual(ICalendarDateTime("20261218T120000", timeZoneID: "Europe/Paris")?.form, .zoned("Europe/Paris"))
        XCTAssertEqual(ICalendarDateTime("20261218T120000Z")?.description, "20261218T120000Z")
        XCTAssertEqual(ICalendarDateTime("20261218T120000Z")?.date(), Date(timeIntervalSince1970: 1_797_595_200))
    }

    func testReadsParametersAndValues() throws {
        let property = try XCTUnwrap(parseLine(#"ATTENDEE;DELEGATED-TO="mailto:a@example.com","mailto:b@example.com";CN="Jones; Bob: ^'B^'":mailto:bob@example.com"#))
        XCTAssertEqual(property.name, "ATTENDEE")
        XCTAssertEqual(property.parameterValues("delegated-to"), ["mailto:a@example.com", "mailto:b@example.com"])
        XCTAssertEqual(property.parameter("cn"), #"Jones; Bob: "B""#)
        XCTAssertEqual(property.value, "mailto:bob@example.com")

        let categories = try XCTUnwrap(parseLine(#"CATEGORIES:Work,Travel\, UK,Misc"#))
        XCTAssertEqual(categories.texts, ["Work", "Travel, UK", "Misc"])

        XCTAssertNil(parseLine("no colon here"))
        XCTAssertNil(parseLine(":value"))
        XCTAssertEqual(parseLine("x-custom:a:b")?.value, "a:b")
        XCTAssertEqual(parseLine("x-custom:a:b")?.name, "X-CUSTOM")
        // A quoted parameter value that isn't closed takes up the rest of the line, which then has no value.
        XCTAssertNil(parseLine(#"X;A="unterminated:value"#))
    }

    func parseLine(_ line: String) -> ICalendarProperty? {
        return Array(line.utf8).withUnsafeBufferPointer { ContentLineParser.parseLine($0) }
    }

    func testUnfoldsLines() {
        var lines: [(Int, String)] = []
        Array("A:one\r\n two\r\n\tthree\nB:four\n\nC:caf\u{E9}\r\n  x".utf8).withUnsafeBufferPointer { bytes in
            ContentLineParser.forEachLine(bytes) { number, line in
                lines.append((number, String(decoding: line, as: UTF8.self)))
            }
        }
        XCTAssertEqual(lines.map(\.1), ["A:onetwothree", "B:four", "", "C:caf\u{E9} x"])
        XCTAssertEqual(lines.map(\.0), [1, 4, 5, 6])
    }

    func testReadsSeveralCalendarsAndSkipsTextAroundThem() throws {
        let data = Data("""
        Some text before.
        BEGIN:VCALENDAR
        X-WR-CALNAME:First
        END:VCALENDAR
        BEGIN:VEVENT
        SUMMARY:Outside
        END:VEVENT
        BEGIN:VCALENDAR
        NAME:Second
        BEGIN:VTODO
        SUMMARY:Pay invoice
        DUE;VALUE=DATE:20261231
        PERCENT-COMPLETE:40
        END:VTODO
        END:VCALENDAR
        """.utf8)
        let calendars = try ICalendar.calendars(in: data)
        XCTAssertEqual(calendars.map(\.name), ["First", "Second"])
        XCTAssertEqual(calendars[1].events.count, 0)
        XCTAssertEqual(calendars[1].todos.first?.summary, "Pay invoice")
        XCTAssertEqual(calendars[1].todos.first?.due?.description, "20261231")
        XCTAssertEqual(calendars[1].todos.first?.percentComplete, 40)
        XCTAssertEqual(calendars[1].issues, ["Line 5 begins a VEVENT outside a VCALENDAR, which was skipped."])
    }

    func testEndsComponentsThatHaveNoEndLine() throws {
        let calendar = try ICalendar(string: """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        SUMMARY:Unfinished
        BEGIN:VALARM
        ACTION:DISPLAY
        END:VEVENT
        not a property
        """)
        XCTAssertEqual(calendar.events.first?.summary, "Unfinished")
        XCTAssertEqual(calendar.events.first?.alarms.first?.action, "DISPLAY")
        XCTAssertEqual(calendar.issues, [
            "A VALARM has no END line and was ended at line 6.",
            "Line 7 isn't a property and was skipped.",
            "A VCALENDAR has no END line and was ended at the end of the data.",
        ])
    }

    func testReadsDataWithAByteOrderMarkOrInLatin1() throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data += Data("BEGIN:VCALENDAR\nBEGIN:VEVENT\nSUMMARY:Caf\u{E9}\nEND:VEVENT\nEND:VCALENDAR\n".utf8)
        XCTAssertEqual(try ICalendar(data: data).events.first?.summary, "Caf\u{E9}")

        // Not made with data(using: .isoLatin1), which returns nil on Linux with Swift 6.0.
        let latin1 = Data("BEGIN:VCALENDAR\nBEGIN:VEVENT\nSUMMARY:Caf\u{E9}\nEND:VEVENT\nEND:VCALENDAR\n".unicodeScalars.map { UInt8($0.value) })
        XCTAssertEqual(try ICalendar(data: latin1).events.first?.summary, "Caf\u{E9}")
    }

    func testThrowsWithoutACalendar() {
        XCTAssertThrowsError(try ICalendar(string: "BEGIN:VCARD\nFN:Bob\nEND:VCARD\n")) { error in
            XCTAssertEqual(error as? ICalendarError, .noCalendar)
        }
        XCTAssertThrowsError(try ICalendar(data: Data()))
    }

    func testFindsMeetingLinks() {
        XCTAssertEqual(ICalendarEvent.meetingLink(in: "Join <https://us02web.zoom.us/j/123?pwd=x> now")?.absoluteString, "https://us02web.zoom.us/j/123?pwd=x")
        XCTAssertEqual(ICalendarEvent.meetingLink(in: "See https://example.com then https://meet.google.com/abc-defg-hij.")?.host, "meet.google.com")
        XCTAssertNil(ICalendarEvent.meetingLink(in: "https://notzoom.us.example.com/j/1"))
    }
}
