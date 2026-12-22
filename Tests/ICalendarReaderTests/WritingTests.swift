import Foundation
import XCTest
@testable import ICalendarReader

final class WritingTests: XCTestCase {
    private func moment(_ text: String) throws -> Date {
        return try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    func testCalendarThatWasReadIsWrittenBack() throws {
        let calendar = try ICalendar(string: ICalendarReaderTests.outlookRequest)
        let written = calendar.data()
        XCTAssertEqual(try ICalendar(data: written).component, calendar.component)
        XCTAssertEqual(String(decoding: written, as: UTF8.self), calendar.text)
        for line in calendar.text.components(separatedBy: "\r\n") {
            XCTAssertLessThanOrEqual(line.utf8.count, 75)
            XCTAssertFalse(line.contains("\n"))
        }
    }

    func testYearlyRule() throws {
        let start = ICalendarTimeZone.YearlyChange(month: 3, ordinal: 2, weekday: .sunday, hour: 2)
        let end = ICalendarTimeZone.YearlyChange(month: 11, ordinal: 1, weekday: .sunday, hour: 2)
        let denver = try XCTUnwrap(ICalendarTimeZone(id: "Denver", standardOffset: -25_200, daylight: (-21_600, start, end)).yearlyRule)
        XCTAssertEqual(denver.standardOffset, -25_200)
        XCTAssertEqual(denver.daylight?.offset, -21_600)
        XCTAssertEqual(denver.daylight?.start, start)
        XCTAssertEqual(denver.daylight?.end, end)

        let tokyo = try XCTUnwrap(ICalendarTimeZone(id: "Tokyo", standardOffset: 32_400).yearlyRule)
        XCTAssertEqual(tokyo.standardOffset, 32_400)
        XCTAssertNil(tokyo.daylight)

        // The rule that applied from 2007 is used in place of the one before it, and a rule that has ended isn't used.
        func zone(_ daylightRule: String) throws -> ICalendarTimeZone {
            let text = """
                BEGIN:VCALENDAR
                BEGIN:VTIMEZONE
                TZID:Z
                BEGIN:STANDARD
                DTSTART:20071104T020000
                TZOFFSETFROM:-0600
                TZOFFSETTO:-0700
                RRULE:FREQ=YEARLY;INTERVAL=1;BYSECOND=0;BYMINUTE=0;BYHOUR=2;BYDAY=1SU;BYMONTH=11
                END:STANDARD
                BEGIN:STANDARD
                DTSTART:19671029T020000
                TZOFFSETFROM:-0600
                TZOFFSETTO:-0700
                RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=10;UNTIL=20061029T080000Z
                END:STANDARD
                BEGIN:DAYLIGHT
                DTSTART:20070311T020000
                TZOFFSETFROM:-0700
                TZOFFSETTO:-0600
                RRULE:FREQ=YEARLY;\(daylightRule)
                END:DAYLIGHT
                END:VTIMEZONE
                END:VCALENDAR
                """
            let component = try ICalendar(string: text).component
            return ICalendarTimeZone(component: try XCTUnwrap(component.components.first { $0.name == "VTIMEZONE" }))
        }
        XCTAssertEqual(try zone("BYDAY=2SU;BYMONTH=3").yearlyRule?.daylight?.end, end)
        let ended = try XCTUnwrap(zone("BYDAY=2SU;BYMONTH=3;UNTIL=20150308T090000Z").yearlyRule)
        XCTAssertNil(ended.daylight)
        XCTAssertNil(try zone("BYMONTHDAY=8;BYMONTH=3").yearlyRule)
    }

    func testEventIsReadBack() throws {
        let london = ICalendarTimeZone(id: "GMT Standard Time", standardOffset: 0,
                                       daylight: (3_600, start: .init(month: 3, ordinal: -1, weekday: .sunday, hour: 1),
                                                  end: .init(month: 10, ordinal: -1, weekday: .sunday, hour: 2)))
        // Summer and winter, so both offsets are used.
        let start = try moment("2026-07-15T13:00:00Z")
        let end = try moment("2026-12-15T14:00:00Z")
        XCTAssertEqual(ICalendarDateTime(start, in: london).hour, 14)
        XCTAssertEqual(ICalendarDateTime(end, in: london).hour, 14)

        var rule = ICalendarRecurrenceRule(frequency: .monthly, interval: 2, count: 5)
        rule.byDay = [.init(ordinal: -1, weekday: .friday)]
        let long = String(repeating: "é😀", count: 60)
        let event = ICalendarComponent(name: "VEVENT", properties: [
            ICalendarProperty(name: "UID", text: "1"),
            ICalendarProperty(name: "SUMMARY", text: "Budget, Q1; \\ \"notes\"\r\nsecond line"),
            ICalendarProperty(name: "DESCRIPTION", text: long),
            ICalendarProperty(name: "CATEGORIES", texts: ["a,b", "c"]),
            ICalendarProperty(name: "DTSTART", dateTime: ICalendarDateTime(start, in: london)),
            ICalendarProperty(name: "DTEND", dateTime: ICalendarDateTime(utc: end)),
            ICalendarProperty(name: "ORGANIZER", calendarUser: ICalendarUser(email: "alice@example.com", name: "Smith, \"Al\" ^")),
            ICalendarProperty(name: "ATTENDEE", calendarUser: ICalendarUser(email: "bob@example.com", role: "OPT-PARTICIPANT", participationStatus: "ACCEPTED", expectsReply: true)),
            ICalendarProperty(recurrenceRule: rule),
        ])
        let calendar = try ICalendar(data: ICalendar(productID: "-//Test//EN", method: "PUBLISH", components: [london.component, event]).data())
        XCTAssertEqual(calendar.issues, [])
        XCTAssertEqual(calendar.version, "2.0")
        XCTAssertEqual(calendar.method, "PUBLISH")
        let read = try XCTUnwrap(calendar.events.first)
        XCTAssertEqual(read.summary, "Budget, Q1; \\ \"notes\"\nsecond line")
        XCTAssertEqual(read.component["DESCRIPTION"]?.text, long)
        XCTAssertEqual(read.component["CATEGORIES"]?.texts, ["a,b", "c"])
        XCTAssertEqual(read.startDate(), start)
        XCTAssertEqual(read.endDate(), end)
        XCTAssertEqual(read.organizer?.name, "Smith, \"Al\" ^")
        XCTAssertEqual(read.attendees.first?.email, "bob@example.com")
        XCTAssertEqual(read.attendees.first?.participationStatus, "ACCEPTED")
        XCTAssertEqual(read.attendees.first?.expectsReply, true)
        XCTAssertEqual(read.recurrenceRule?.description, "FREQ=MONTHLY;INTERVAL=2;COUNT=5;BYDAY=-1FR")
    }

    func testAllDayEvent() throws {
        let day = ICalendarDateTime(dayOf: try moment("2026-03-01T23:30:00Z"), in: try XCTUnwrap(TimeZone(identifier: "Europe/Paris")))
        let property = ICalendarProperty(name: "DTSTART", dateTime: day)
        XCTAssertEqual(property.value, "20260302")
        XCTAssertEqual(property.parameter("VALUE"), "DATE")
        XCTAssertEqual(property.dateTime, day)
    }

    /// Text from a message can't add a line to the file.
    func testLineBreaksCannotAddProperties() throws {
        let event = ICalendarComponent(name: "VEVENT\r\nX:1", properties: [
            ICalendarProperty(name: "SUMMARY\r\nX", value: "a\r\nATTACH:b\u{0}"),
            ICalendarProperty(name: "ATTENDEE", parameters: [.init(name: "CN", values: ["a\nATTACH:b"])], value: "mailto:a\rATTACH:b"),
        ])
        let calendar = try ICalendar(data: ICalendar(productID: "x", components: [event]).data())
        XCTAssertEqual(calendar.issues, [])
        let read = try XCTUnwrap(calendar.component.components.first)
        XCTAssertEqual(read.properties.map(\.name), ["SUMMARYX", "ATTENDEE"])
        XCTAssertEqual(read.properties[0].text, "a\nATTACH:b")
        XCTAssertEqual(read.properties[1].parameter("CN"), "a\nATTACH:b")
    }

    func testDurations() {
        for text in ["PT15M", "-PT15M", "P1W", "P1D", "P1DT2H", "PT1H0M5S", "PT0S"] {
            XCTAssertEqual(ICalendarDuration(text)?.description, text)
        }
        XCTAssertEqual(ICalendarDuration(weeks: 1, hours: 1).description, "P7DT1H")
    }

    func testRulesAreWrittenAsTheyWereRead() {
        for text in ["FREQ=WEEKLY;UNTIL=20270101T000000Z;BYDAY=MO,WE;WKST=SU", "FREQ=YEARLY;BYMONTHDAY=-1;BYMONTH=2",
                     "FREQ=MONTHLY;BYDAY=MO,TU;BYSETPOS=-1", "FREQ=MONTHLY;BYDAY=2MO;RSCALE=GREGORIAN"] {
            XCTAssertEqual(ICalendarRecurrenceRule(text)?.description, text)
        }
    }
}
