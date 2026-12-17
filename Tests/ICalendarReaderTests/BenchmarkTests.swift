import Foundation
import XCTest
@testable import ICalendarReader

/// Measures how fast a large calendar is read. Set ICALENDAR_BENCHMARK to run it, and build in release. Set it to a
/// number to run that many rounds instead of 5:
/// ICALENDAR_BENCHMARK=1 swift test -c release --filter BenchmarkTests
final class BenchmarkTests: XCTestCase {
    /// A calendar like an Outlook export: a time zone and many events with attendees, reminders and folded descriptions.
    static func largeCalendar(events: Int) -> Data {
        var text = """
        BEGIN:VCALENDAR\r
        PRODID:-//Microsoft Corporation//Outlook 16.0 MIMEDIR//EN\r
        VERSION:2.0\r
        METHOD:PUBLISH\r
        BEGIN:VTIMEZONE\r
        TZID:GMT Standard Time\r
        BEGIN:STANDARD\r
        DTSTART:16010101T020000\r
        TZOFFSETFROM:+0100\r
        TZOFFSETTO:+0000\r
        RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=10\r
        END:STANDARD\r
        BEGIN:DAYLIGHT\r
        DTSTART:16010101T010000\r
        TZOFFSETFROM:+0000\r
        TZOFFSETTO:+0100\r
        RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=3\r
        END:DAYLIGHT\r
        END:VTIMEZONE\r

        """
        for index in 0..<events {
            let day = String(format: "%02d", index % 28 + 1)
            let month = String(format: "%02d", index % 12 + 1)
            text += """
            BEGIN:VEVENT\r
            ORGANIZER;CN="Smith, Alice":mailto:alice@example.com\r
            ATTENDEE;ROLE=REQ-PARTICIPANT;PARTSTAT=ACCEPTED;RSVP=TRUE;CN=Bob Jones:mailto:bob@example.com\r
            ATTENDEE;ROLE=OPT-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE;CN=Carol:mailto:carol@example.com\r
            DESCRIPTION:Meeting number \(index) to go through the budget\\, the plans for the\r
             next quarter\\, and anything else that comes up.\\n\\nJoin: https://teams.micr\r
             osoft.com/l/meetup-join/19%3ameeting_\(index)\\n\r
            UID:040000008200E00074C5B7101A82E008000000\(index)\r
            SUMMARY;LANGUAGE=en-GB:Planning meeting \(index)\r
            DTSTART;TZID=GMT Standard Time:2026\(month)\(day)T100000\r
            DTEND;TZID=GMT Standard Time:2026\(month)\(day)T110000\r
            CLASS:PUBLIC\r
            PRIORITY:5\r
            DTSTAMP:20261201T090000Z\r
            TRANSP:OPAQUE\r
            STATUS:CONFIRMED\r
            SEQUENCE:0\r
            LOCATION;LANGUAGE=en-GB:Room \(index % 20)\r
            X-MICROSOFT-CDO-BUSYSTATUS:BUSY\r
            BEGIN:VALARM\r
            TRIGGER:-PT15M\r
            ACTION:DISPLAY\r
            DESCRIPTION:Reminder\r
            END:VALARM\r
            END:VEVENT\r

            """
        }
        text += "END:VCALENDAR\r\n"
        return Data(text.utf8)
    }

    func testSpeed() throws {
        guard ProcessInfo.processInfo.environment["ICALENDAR_BENCHMARK"] != nil else {
            throw XCTSkip("Set ICALENDAR_BENCHMARK=1 to measure speed.")
        }
        let data = Self.largeCalendar(events: 50_000)
        let megabytes = Double(data.count) / 1_000_000

        var bestRead = Double.infinity
        var bestEvents = Double.infinity
        for _ in 0..<(Int(ProcessInfo.processInfo.environment["ICALENDAR_BENCHMARK"] ?? "") ?? 5) {
            var start = DispatchTime.now().uptimeNanoseconds
            let calendar = try ICalendar(data: data)
            bestRead = min(bestRead, Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)

            start = DispatchTime.now().uptimeNanoseconds
            var count = 0
            for event in calendar.events {
                if event.summary != nil, event.startDate() != nil, !event.attendees.isEmpty {
                    count += 1
                }
            }
            bestEvents = min(bestEvents, Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
            XCTAssertEqual(count, 50_000)
        }
        print("\(String(format: "%.1f", megabytes)) MB, 50,000 events. Reading: \(Int(megabytes / bestRead)) MB/s (\(String(format: "%.0f", bestRead * 1000)) ms). Reading each event's summary, start and attendees: \(String(format: "%.0f", bestEvents * 1000)) ms.")
    }
}
