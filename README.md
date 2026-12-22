# ICalendarReader

A Swift reader and writer for iCalendar data ([RFC 5545](https://www.rfc-editor.org/rfc/rfc5545)): .ics files, and the `text/calendar` parts of meeting requests, updates, replies and cancellations sent by email.

It reads every component and property as written, and gives typed values for the parts of events, to-dos, reminders and time zones that a mail or calendar program shows. It has no dependencies apart from Foundation and builds on Apple platforms and Linux.

## Installation

```swift
.package(url: "https://github.com/hughbe/ICalendarReader", from: "1.0.0")
```

## Usage

```swift
import ICalendarReader

let calendar = try ICalendar(contentsOf: url)   // or ICalendar(data:) or ICalendar(string:)
calendar.method                                 // "REQUEST" for a meeting request, "CANCEL" for a cancellation

for event in calendar.events {
    event.summary                               // "Quarterly review"
    event.location
    event.startDate()                           // A Date, read with the calendar's own time zones
    event.endDate()
    event.isAllDay
    event.organizer?.name                       // "Smith, Alice"
    event.attendees.map(\.email)                // ["bob@example.com", ...]
    event.attendees.map(\.participationStatus)  // ["NEEDS-ACTION", "ACCEPTED", ...]
    event.recurrenceRule?.frequency             // .weekly
    event.onlineMeetingURL                      // The Teams, Zoom or Meet link to join
    event.alarms.first?.triggerOffset           // -PT15M
}
calendar.issues                                 // What the reader worked around
```

`ICalendar.calendars(in:)` returns every `VCALENDAR` when a file has more than one.

### Properties and components

Each typed value reads the component it came from. `component` has every property and nested component as written, including those this package has no typed value for, such as Outlook's `X-MICROSOFT-` and `X-MS-OLK-` properties:

```swift
event.component["X-MICROSOFT-CDO-INTENDEDSTATUS"]?.value
event.component.properties(named: "ATTENDEE").map { $0.parameter("CN") }
```

`ICalendarProperty.text` undoes the escaping RFC 5545 gives text values (`\n`, `\,`, `\;` and `\\`). Parameter values have their quotes removed and RFC 6868's `^n`, `^'` and `^^` escapes undone.

### Times

`ICalendarDateTime` keeps a date or time as written, and says whether it is a date, a time in UTC, a time in a named zone, or a floating time with no zone. `ICalendar.date(_:floatingTimeZone:)` and the events' `startDate()` and `endDate()` give the moment it refers to:

- A time with a `TZID` uses the calendar's `VTIMEZONE` with that ID. Outlook and Exchange name zones with Windows names such as "GMT Standard Time", which the system's time zone database doesn't have, so the calendar's own definition is used. The reader follows its yearly rules (`BYMONTH` with `BYDAY` such as `-1SU`, or with `BYMONTHDAY`) and `RDATE`s to find the offset at that time.
- A `TZID` the calendar doesn't define is looked up in the system's time zones.
- A floating time, and a date with no time, use the time zone passed in, which is the current one by default.

### Writing

`ICalendar.data()` writes a calendar as an .ics file. It writes every component and property, so a calendar that was read can be changed and written back. `ICalendarProperty` has initialisers for text, dates, durations, recurrence rules and people, which do the escaping and add the parameters each needs:

```swift
let event = ICalendarComponent(name: "VEVENT", properties: [
    ICalendarProperty(name: "UID", text: UUID().uuidString),
    ICalendarProperty(name: "DTSTAMP", dateTime: ICalendarDateTime(utc: .now)),
    ICalendarProperty(name: "DTSTART", dateTime: ICalendarDateTime(utc: start)),
    ICalendarProperty(name: "SUMMARY", text: "Quarterly review"),
    ICalendarProperty(name: "ATTENDEE", calendarUser: ICalendarUser(email: "bob@example.com", name: "Bob Jones")),
])
let data = ICalendar(productID: "-//Example//Example App//EN", components: [event]).data()
```

`ICalendarTimeZone(id:standardOffset:daylight:)` makes a `VTIMEZONE` from a zone's offset and its daylight saving rule, which is how Windows describes a time zone. `yearlyRule` gives the same values for a zone that was read. The writer folds lines at 75 bytes and doesn't check that a component has the properties RFC 5545 requires.

### Damaged data

The reader reads what it can. Lines may end with CRLF or LF alone, and a byte order mark is skipped. Data that isn't valid UTF-8 is read as ISO Latin-1. A component with no `END:` line is ended where its parent ends, lines that aren't properties are skipped, and text or components outside a `VCALENDAR` are skipped. Each of these is recorded in `issues`. Only data with no `BEGIN:VCALENDAR` line throws.

## Speed

The reader works on the UTF-8 bytes of the data and makes strings only for the names, parameters and values it keeps. On an Apple M4, a 45 MB calendar of 50,000 Outlook meeting requests is read in about 0.75 seconds, and reading the summary, start time and attendees of every event takes another 0.4 seconds. To measure it on your own machine, run:

```sh
ICALENDAR_BENCHMARK=1 swift test -c release --filter BenchmarkTests
```

## What it doesn't do

- It doesn't expand recurrence rules into a list of occurrences. `ICalendarRecurrenceRule` gives the rule's parts.
- It doesn't read vCards (`BEGIN:VCARD`). [VCardReader](https://github.com/hughbe/VCardReader) reads and writes them.
