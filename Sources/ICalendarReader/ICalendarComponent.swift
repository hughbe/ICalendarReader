//
//  ICalendarComponent.swift
//  ICalendarReader
//

/// A component: everything between a `BEGIN:` line and its `END:` line, such as a `VEVENT` or a `VTIMEZONE`.
public struct ICalendarComponent: Sendable, Hashable {
    /// The component's name, in upper case, such as "VCALENDAR", "VEVENT", "VALARM" or "STANDARD".
    public var name: String
    /// The component's properties, in the order they're written.
    public var properties: [ICalendarProperty]
    /// The components inside this one, in the order they're written.
    public var components: [ICalendarComponent]

    public init(name: String, properties: [ICalendarProperty] = [], components: [ICalendarComponent] = []) {
        self.name = name.uppercased()
        self.properties = properties
        self.components = components
    }

    init(uppercasedName name: String) {
        self.name = name
        properties = []
        components = []
    }

    /// The first property with this name, compared without regard to case.
    public subscript(name: String) -> ICalendarProperty? {
        let name = ASCII.uppercased(name)
        return properties.first { $0.name == name }
    }

    /// Every property with this name, such as every `ATTENDEE`.
    public func properties(named name: String) -> [ICalendarProperty] {
        let name = ASCII.uppercased(name)
        return properties.filter { $0.name == name }
    }

    /// The components inside this one with this name.
    public func components(named name: String) -> [ICalendarComponent] {
        let name = ASCII.uppercased(name)
        return components.filter { $0.name == name }
    }
}
