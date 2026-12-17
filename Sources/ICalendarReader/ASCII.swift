//
//  ASCII.swift
//  ICalendarReader
//

/// Helpers for the ASCII names and keywords of iCalendar, which work on UTF-8 bytes and don't allocate memory when
/// there's nothing to change.
enum ASCII {
    static func isLowercaseLetter(_ byte: UInt8) -> Bool {
        return byte >= 0x61 && byte <= 0x7A
    }

    static func isSpace(_ byte: UInt8) -> Bool {
        return byte == 0x20 || byte == 0x09
    }

    /// The string with ASCII letters in upper case, or the string itself if it has no lower-case ASCII letters.
    static func uppercased(_ string: String) -> String {
        guard string.utf8.contains(where: isLowercaseLetter) else {
            return string
        }
        return String(decoding: string.utf8.map { isLowercaseLetter($0) ? $0 - 0x20 : $0 }, as: UTF8.self)
    }

    /// The text without spaces and tabs at either end.
    static func trimmed(_ text: String) -> Substring {
        let utf8 = text.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end, isSpace(utf8[start]) {
            start = utf8.index(after: start)
        }
        while end > start, isSpace(utf8[utf8.index(before: end)]) {
            end = utf8.index(before: end)
        }
        return text[start..<end]
    }

    /// Calls `body` with the UTF-8 bytes of the text, copying them only if the text doesn't store them contiguously.
    static func withUTF8<S: StringProtocol, R>(_ text: S, _ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
        if let result = text.utf8.withContiguousStorageIfAvailable(body) {
            return result
        }
        return Array(text.utf8).withUnsafeBufferPointer(body)
    }

    /// Reads an integer written in ASCII digits with an optional sign, without spaces around it.
    static func integer(_ bytes: UnsafeBufferPointer<UInt8>) -> Int? {
        var index = 0
        var negative = false
        if let first = bytes.first, first == 0x2B || first == 0x2D {
            negative = first == 0x2D
            index = 1
        }
        guard index < bytes.count, bytes.count - index <= 18 else {
            return nil
        }
        var value = 0
        while index < bytes.count {
            let digit = bytes[index] &- 0x30
            guard digit < 10 else {
                return nil
            }
            value = value * 10 + Int(digit)
            index += 1
        }
        return negative ? -value : value
    }
}
