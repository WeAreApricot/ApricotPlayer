import Foundation

/// Reads and writes JSON without changing any number. `JSONDecoder` reads 5.0
/// as 5, which the desktop's sync takes for an edit, so records the phone only
/// passes on would come back as changed.
enum JSONText {
    struct Malformed: Error {}

    static func parse(_ data: Data) throws -> JSONValue {
        try data.withUnsafeBytes { bytes in
            var parser = Parser(bytes: bytes)
            let value = try parser.value(depth: 0)
            parser.skipSpace()
            guard parser.index == bytes.count else { throw Malformed() }
            return value
        }
    }

    static func data(_ value: JSONValue) -> Data {
        var text = ""
        write(value, indent: "\n", to: &text)
        return Data(text.utf8)
    }

    // MARK: Reading

    private struct Parser {
        let bytes: UnsafeRawBufferPointer
        var index = 0

        mutating func skipSpace() {
            while index < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[index]) { index += 1 }
        }

        /// The next byte that is not a space.
        private mutating func next() throws -> UInt8 {
            skipSpace()
            guard index < bytes.count else { throw Malformed() }
            return bytes[index]
        }

        private mutating func take(_ character: Character) throws {
            guard try next() == character.asciiValue else { throw Malformed() }
            index += 1
        }

        private mutating func take(word: StaticString) throws {
            let count = word.utf8CodeUnitCount
            guard index + count <= bytes.count,
                  UnsafeBufferPointer(start: word.utf8Start, count: count).elementsEqual(bytes[index..<index + count])
            else { throw Malformed() }
            index += count
        }

        mutating func value(depth: Int) throws -> JSONValue {
            // The same limit as on the desktop.
            guard depth < 128 else { throw Malformed() }
            switch try next() {
            case UInt8(ascii: "{"): return .object(try object(depth: depth))
            case UInt8(ascii: "["): return .array(try array(depth: depth))
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): try take(word: "true"); return .bool(true)
            case UInt8(ascii: "f"): try take(word: "false"); return .bool(false)
            case UInt8(ascii: "n"): try take(word: "null"); return .null
            default: return try number()
            }
        }

        private mutating func object(depth: Int) throws -> [String: JSONValue] {
            var fields: [String: JSONValue] = [:]
            try take("{")
            if try next() == UInt8(ascii: "}") { index += 1; return fields }
            while true {
                guard try next() == UInt8(ascii: "\"") else { throw Malformed() }
                let key = try string()
                try take(":")
                fields[key] = try value(depth: depth + 1)
                if try next() == UInt8(ascii: "}") { index += 1; return fields }
                try take(",")
            }
        }

        private mutating func array(depth: Int) throws -> [JSONValue] {
            var items: [JSONValue] = []
            try take("[")
            if try next() == UInt8(ascii: "]") { index += 1; return items }
            while true {
                items.append(try value(depth: depth + 1))
                if try next() == UInt8(ascii: "]") { index += 1; return items }
                try take(",")
            }
        }

        private mutating func number() throws -> JSONValue {
            let start = index
            var isInteger = true
            loop: while index < bytes.count {
                switch bytes[index] {
                case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"): break
                case UInt8(ascii: "+"), UInt8(ascii: "."), UInt8(ascii: "e"), UInt8(ascii: "E"): isInteger = false
                default: break loop
                }
                index += 1
            }
            let text = String(decoding: bytes[start..<index], as: UTF8.self)
            if isInteger, text != "-0" {
                if let value = Int64(text) { return .integer(value) }
                if let value = UInt64(text) { return .unsigned(value) }
            }
            guard let value = Double(text), value.isFinite else { throw Malformed() }
            return .number(value)
        }

        private mutating func string() throws -> String {
            index += 1
            var buffer: [UInt8] = []
            while index < bytes.count {
                let byte = bytes[index]
                index += 1
                switch byte {
                case UInt8(ascii: "\""):
                    guard let text = String(validating: buffer, as: UTF8.self) else { throw Malformed() }
                    return text
                case UInt8(ascii: "\\"):
                    buffer.append(contentsOf: try escape())
                case ..<0x20:
                    throw Malformed()
                default:
                    buffer.append(byte)
                }
            }
            throw Malformed()
        }

        private mutating func escape() throws -> [UInt8] {
            guard index < bytes.count else { throw Malformed() }
            let byte = bytes[index]
            index += 1
            switch byte {
            case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return [byte]
            case UInt8(ascii: "b"): return [0x08]
            case UInt8(ascii: "f"): return [0x0C]
            case UInt8(ascii: "n"): return [0x0A]
            case UInt8(ascii: "r"): return [0x0D]
            case UInt8(ascii: "t"): return [0x09]
            case UInt8(ascii: "u"):
                var code = try unit()
                if (0xD800..<0xDC00).contains(code) {
                    try take(word: "\\u")
                    let low = try unit()
                    guard (0xDC00..<0xE000).contains(low) else { throw Malformed() }
                    code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
                }
                guard let scalar = Unicode.Scalar(code) else { throw Malformed() }
                return Array(String(Character(scalar)).utf8)
            default: throw Malformed()
            }
        }

        private mutating func unit() throws -> UInt32 {
            guard index + 4 <= bytes.count else { throw Malformed() }
            let digits = bytes[index..<index + 4]
            index += 4
            return try digits.reduce(0) { code, digit in
                guard let value = Character(Unicode.Scalar(digit)).hexDigitValue else { throw Malformed() }
                return code << 4 + UInt32(value)
            }
        }
    }

    // MARK: Writing

    private static func write(_ value: JSONValue, indent: String, to text: inout String) {
        switch value {
        case .null: text += "null"
        case .bool(let value): text += value ? "true" : "false"
        case .integer(let value): text += String(value)
        case .unsigned(let value): text += String(value)
        // The shortest text that reads back as the same number, 5.0 with its zero.
        case .number(let value): text += value.isFinite ? value.description : "null"
        case .string(let value): write(value, to: &text)
        case .array(let items):
            guard !items.isEmpty else { text += "[]"; return }
            let inner = indent + "  "
            text += "["
            for (offset, item) in items.enumerated() {
                text += offset == 0 ? inner : ",\(inner)"
                write(item, indent: inner, to: &text)
            }
            text += indent + "]"
        case .object(let fields):
            guard !fields.isEmpty else { text += "{}"; return }
            let inner = indent + "  "
            text += "{"
            for (offset, field) in fields.sorted(by: { $0.key < $1.key }).enumerated() {
                text += offset == 0 ? inner : ",\(inner)"
                write(field.key, to: &text)
                text += ": "
                write(field.value, indent: inner, to: &text)
            }
            text += indent + "}"
        }
    }

    private static func write(_ value: String, to text: inout String) {
        text += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": text += "\\\""
            case "\\": text += "\\\\"
            case "\n": text += "\\n"
            case "\r": text += "\\r"
            case "\t": text += "\\t"
            case _ where scalar.value < 0x20:
                let digits = String(scalar.value, radix: 16)
                text += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
            default: text.unicodeScalars.append(scalar)
            }
        }
        text += "\""
    }
}
