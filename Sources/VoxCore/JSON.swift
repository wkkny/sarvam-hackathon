import Foundation

/// JSON that keeps its fields in the order they are written.
///
/// A Swift dictionary changes its order each time the app starts, and the order affects the model's answers. A fixed
/// one makes a test result hold for the next launch too.
enum JSON: Sendable {
    case string(String), number(Double), bool(Bool), null
    case array([JSON])
    case object([(String, JSON)])

    private static let encoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return encoder
    }()

    var text: String {
        switch self {
        case .string(let value): (try? Self.encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        case .number(let value): value == value.rounded() ? String(Int(value)) : String(value)
        case .bool(let value): String(value)
        case .null: "null"
        case .array(let values): "[" + values.map(\.text).joined(separator: ",") + "]"
        case .object(let fields): "{" + fields.map { JSON.string($0.0).text + ":" + $0.1.text }.joined(separator: ",") + "}"
        }
    }

    var data: Data { Data(text.utf8) }
}

extension JSON: ExpressibleByStringInterpolation, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByNilLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(nilLiteral: ()) { self = .null }
    init(arrayLiteral elements: JSON...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSON)...) { self = .object(elements) }
}

extension JSON {
    /// From what `JSONSerialization` reads. Nil if a number would change.
    init?(parsed value: Any) {
        switch value {
        case let text as String: self = .string(text)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { self = .bool(number.boolValue) }
            else if Int(exactly: number.doubleValue) != nil || number.doubleValue.rounded() != number.doubleValue { self = .number(number.doubleValue) }
            else { return nil }
        case is NSNull: self = .null
        case let array as [Any]:
            let items = array.compactMap(JSON.init(parsed:))
            guard items.count == array.count else { return nil }
            self = .array(items)
        case let object as [String: Any]:
            let fields = object.compactMapValues(JSON.init(parsed:))
            guard fields.count == object.count else { return nil }
            self = .object(Array(fields))
        default: return nil
        }
    }
}
