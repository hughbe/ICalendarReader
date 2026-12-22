# ``ICalendarReader``

Read and write iCalendar data: .ics files and the meeting requests sent by email.

## Overview

``ICalendar`` reads a `VCALENDAR` as [RFC 5545](https://www.rfc-editor.org/rfc/rfc5545) describes it, keeping every component and property as written. ``ICalendarEvent``, ``ICalendarTodo`` and ``ICalendarAlarm`` give typed values for the parts a mail or calendar program shows.

```swift
let calendar = try ICalendar(contentsOf: url)
for event in calendar.events {
    print(event.summary ?? "", event.startDate() ?? .distantPast, event.attendees.count)
}
```

Times with a `TZID` are read with the calendar's own `VTIMEZONE` definitions, so the Windows zone names that Outlook writes work.

``ICalendar/data()`` writes a calendar, either one that was read or one made with ``ICalendar/init(productID:method:components:)``.

## Topics

### Reading

- ``ICalendar``
- ``ICalendarError``

### Events and to-dos

- ``ICalendarEvent``
- ``ICalendarTodo``
- ``ICalendarAlarm``
- ``ICalendarUser``

### Values

- ``ICalendarDateTime``
- ``ICalendarDuration``
- ``ICalendarRecurrenceRule``
- ``ICalendarTimeZone``

### Components and properties

- ``ICalendarComponent``
- ``ICalendarProperty``
- ``ICalendarParameter``
