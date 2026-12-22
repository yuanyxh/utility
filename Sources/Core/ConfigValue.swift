import Foundation
import Yams

public enum ConfigValueError: LocalizedError {
    case unsupportedType(String)
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedType(let name):
            "Unsupported YAML value type: \(name)"
        case .invalidJSON(let detail):
            "Invalid JSON: \(detail)"
        }
    }
}

public enum ConfigValue: Codable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([ConfigValue])
    case object([String: ConfigValue])

    private struct DynamicKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            return nil
        }
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer() {
            if single.decodeNil() {
                self = .null
                return
            }
            if let value = try? single.decode(Bool.self) {
                self = .bool(value)
                return
            }
            if let value = try? single.decode(Int.self) {
                self = .int(value)
                return
            }
            if let value = try? single.decode(Double.self) {
                self = .double(value)
                return
            }
            if let value = try? single.decode(String.self) {
                self = .string(value)
                return
            }
        }
        if var unkeyed = try? decoder.unkeyedContainer() {
            var items: [ConfigValue] = []
            while !unkeyed.isAtEnd {
                items.append(try unkeyed.decode(ConfigValue.self))
            }
            self = .array(items)
            return
        }
        let keyed = try decoder.container(keyedBy: DynamicKey.self)
        var map: [String: ConfigValue] = [:]
        for key in keyed.allKeys {
            map[key.stringValue] = try keyed.decode(ConfigValue.self, forKey: key)
        }
        self = .object(map)
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .null:
            var single = encoder.singleValueContainer()
            try single.encodeNil()
        case .bool(let value):
            var single = encoder.singleValueContainer()
            try single.encode(value)
        case .int(let value):
            var single = encoder.singleValueContainer()
            try single.encode(value)
        case .double(let value):
            var single = encoder.singleValueContainer()
            try single.encode(value)
        case .string(let value):
            var single = encoder.singleValueContainer()
            try single.encode(value)
        case .array(let items):
            var unkeyed = encoder.unkeyedContainer()
            for item in items {
                try unkeyed.encode(item)
            }
        case .object(let map):
            var keyed = encoder.container(keyedBy: DynamicKey.self)
            for key in map.keys.sorted() {
                try keyed.encode(map[key]!, forKey: DynamicKey(stringValue: key))
            }
        }
    }

    public static func loadYAML(_ text: String) throws -> ConfigValue {
        try fromYAML(try Yams.load(yaml: text, Resolver.default.removing(.timestamp)))
    }

    public static func loadJSON(_ data: Data) throws -> ConfigValue {
        var bytes = Array(data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            bytes.removeFirst(3)
        }
        var scanner = JSONScanner(bytes: bytes)
        let value = try scanner.parseValue()
        scanner.skipWhitespace()
        guard scanner.isAtEnd else {
            throw ConfigValueError.invalidJSON("trailing content")
        }
        return value
    }

    public static func loadJSON(_ text: String) throws -> ConfigValue {
        try loadJSON(Data(text.utf8))
    }

    public static func loadJSONOrYAML(_ text: String) throws -> ConfigValue {
        if let value = try? loadJSON(text) { return value }
        return try loadYAML(text)
    }

    private static func fromYAML(_ value: Any?) throws -> ConfigValue {
        guard let value else { return .null }
        if value is NSNull { return .null }
        if let dict = value as? [AnyHashable: Any] {
            var result: [String: ConfigValue] = [:]
            for (key, child) in dict {
                result[String(describing: key)] = try fromYAML(child)
            }
            return .object(result)
        }
        if let array = value as? [Any] {
            return .array(try array.map { try fromYAML($0) })
        }
        if let date = value as? Date {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return .string(formatter.string(from: date))
        }
        if let value = value as? Bool { return .bool(value) }
        if let value = value as? Int { return .int(value) }
        if let value = value as? Double { return .double(value) }
        if let value = value as? String { return .string(value) }
        throw ConfigValueError.unsupportedType(String(describing: type(of: value)))
    }

    public func yamlString(sortedKeys: Bool = true) throws -> String {
        try Yams.dump(object: node(sortedKeys: sortedKeys), allowUnicode: true, sortKeys: sortedKeys)
    }

    private func node(sortedKeys: Bool) throws -> Node {
        switch self {
        case .null:
            return Node("null", Tag(.null))
        case .bool(let value):
            return Node(value ? "true" : "false", Tag(.bool))
        case .int(let value):
            return Node(String(value), Tag(.int))
        case .double(let value):
            return Node(String(value), Tag(.float))
        case .string(let value):
            let scalar = value.represented()
            return Node(scalar.string, scalar.tag, scalar.style)
        case .array(let items):
            return Node(try items.map { try $0.node(sortedKeys: sortedKeys) }, Tag(.seq))
        case .object(let map):
            let keys = sortedKeys ? map.keys.sorted() : Array(map.keys)
            let pairs = try keys.map { key in
                let scalar = key.represented()
                return (
                    Node(scalar.string, scalar.tag, scalar.style),
                    try map[key]!.node(sortedKeys: sortedKeys)
                )
            }
            return Node(pairs, Tag(.map))
        }
    }

    public func jsonData(pretty: Bool = true, sortedKeys: Bool = true) throws -> Data {
        Data(try jsonText(pretty: pretty, sortedKeys: sortedKeys, depth: 0).utf8)
    }

    private func jsonText(pretty: Bool, sortedKeys: Bool, depth: Int) throws -> String {
        switch self {
        case .null:
            return "null"
        case .bool(let value):
            return value ? "true" : "false"
        case .int(let value):
            return String(value)
        case .double(let value):
            guard value.isFinite else {
                throw ConfigValueError.unsupportedType("non-finite Double")
            }
            let text = String(value)
            return text.contains(".") || text.contains("e") || text.contains("E")
                ? text : text + ".0"
        case .string(let value):
            return Self.jsonQuoted(value)
        case .array(let items):
            if items.isEmpty { return "[]" }
            let rendered = try items.map {
                try $0.jsonText(pretty: pretty, sortedKeys: sortedKeys, depth: depth + 1)
            }
            if !pretty { return "[\(rendered.joined(separator: ","))]" }
            let pad = String(repeating: "  ", count: depth + 1)
            let close = String(repeating: "  ", count: depth)
            return "[\n" + rendered.map { pad + $0 }.joined(separator: ",\n") + "\n" + close + "]"
        case .object(let map):
            if map.isEmpty { return "{}" }
            let keys = sortedKeys ? map.keys.sorted() : Array(map.keys)
            let entries = try keys.map { key in
                let value = try map[key]!.jsonText(
                    pretty: pretty, sortedKeys: sortedKeys, depth: depth + 1
                )
                let colon = pretty ? " : " : ":"
                return "\(Self.jsonQuoted(key))\(colon)\(value)"
            }
            if !pretty { return "{\(entries.joined(separator: ","))}" }
            let pad = String(repeating: "  ", count: depth + 1)
            let close = String(repeating: "  ", count: depth)
            return "{\n" + entries.map { pad + $0 }.joined(separator: ",\n") + "\n" + close + "}"
        }
    }

    private static func jsonQuoted(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x00..<0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    public static func fromEncodable<T: Encodable>(_ value: T) throws -> ConfigValue {
        try encodableValue(value)
    }

    fileprivate static func encodableValue<T: Encodable>(_ value: T) throws -> ConfigValue {
        if let direct = value as? ConfigValue { return direct }
        if let v = value as? Bool { return .bool(v) }
        if let v = value as? String { return .string(v) }
        if let v = value as? Double {
            guard v.isFinite else { throw ConfigValueError.unsupportedType("non-finite Double") }
            return .double(v)
        }
        if let v = value as? Float {
            let converted = Double(v)
            guard converted.isFinite else { throw ConfigValueError.unsupportedType("non-finite Float") }
            return .double(converted)
        }
        if let v = value as? Int { return .int(v) }
        if let v = value as? Int8 { return .int(Int(v)) }
        if let v = value as? Int16 { return .int(Int(v)) }
        if let v = value as? Int32 { return .int(Int(v)) }
        if let v = value as? Int64 { return .int(Int(v)) }
        if let v = value as? UInt { return .int(Int(exactly: v) ?? 0) }
        if let v = value as? UInt8 { return .int(Int(v)) }
        if let v = value as? UInt16 { return .int(Int(v)) }
        if let v = value as? UInt32 { return .int(Int(v)) }
        if let v = value as? UInt64 { return .int(Int(exactly: v) ?? 0) }
        let encoder = ConfigValueEncoder()
        try value.encode(to: encoder)
        return encoder.result ?? .null
    }

    public func merging(
        _ updates: ConfigValue, dynamicMapPaths: Set<String>, path: String = "",
    ) -> ConfigValue {
        if dynamicMapPaths.contains(path) { return updates }
        guard case .object(var result) = self, case .object(let updatedMap) = updates else {
            return updates
        }
        for (key, newValue) in updatedMap {
            let childPath = path.isEmpty ? key : "\(path).\(key)"
            if dynamicMapPaths.contains(childPath) {
                result[key] = newValue
            } else if let existing = result[key], case .object = existing, case .object = newValue {
                result[key] = existing.merging(
                    newValue, dynamicMapPaths: dynamicMapPaths, path: childPath
                )
            } else {
                result[key] = newValue
            }
        }
        return .object(result)
    }

    public func leafPaths(prefix: String = "") -> [String] {
        guard case .object(let map) = self else {
            return prefix.isEmpty ? [] : [prefix]
        }
        if map.isEmpty { return prefix.isEmpty ? [] : [prefix] }
        return map.keys.sorted().flatMap { key in
            let childPrefix = prefix.isEmpty ? key : "\(prefix).\(key)"
            return map[key]!.leafPaths(prefix: childPrefix)
        }
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var intValue: Int? {
        if case .int(let value) = self { return value }
        return nil
    }

    public var flexibleIntValue: Int? {
        if case .int(let value) = self { return value }
        guard case .double(let value) = self, value.isFinite, value.rounded() == value,
            value >= Double(Int.min), value < Double(Int.max)
        else { return nil }
        return Int(value)
    }

    public var doubleValue: Double? {
        if case .double(let value) = self { return value }
        if case .int(let value) = self { return Double(value) }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var arrayValue: [ConfigValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var objectValue: [String: ConfigValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    public subscript(key: String) -> ConfigValue? {
        get {
            guard case .object(let map) = self else { return nil }
            return map[key]
        }
        set {
            if case .object(var map) = self {
                map[key] = newValue
                self = .object(map)
            } else if let newValue {
                self = .object([key: newValue])
            }
        }
    }
}

private struct JSONScanner {
    let bytes: [UInt8]
    var index = 0

    var isAtEnd: Bool { index >= bytes.count }

    mutating func skipWhitespace() {
        while index < bytes.count {
            switch bytes[index] {
            case 0x20, 0x09, 0x0A, 0x0D: index += 1
            default: return
            }
        }
    }

    mutating func parseValue() throws -> ConfigValue {
        skipWhitespace()
        guard index < bytes.count else {
            throw ConfigValueError.invalidJSON("unexpected end")
        }
        switch bytes[index] {
        case 0x7B: return try parseObject()
        case 0x5B: return try parseArray()
        case 0x22: return .string(try parseString())
        case 0x74:
            try expect("true")
            return .bool(true)
        case 0x66:
            try expect("false")
            return .bool(false)
        case 0x6E:
            try expect("null")
            return .null
        default: return try parseNumber()
        }
    }

    mutating func parseObject() throws -> ConfigValue {
        index += 1
        var map: [String: ConfigValue] = [:]
        skipWhitespace()
        if index < bytes.count, bytes[index] == 0x7D {
            index += 1
            return .object(map)
        }
        while true {
            skipWhitespace()
            guard index < bytes.count, bytes[index] == 0x22 else {
                throw ConfigValueError.invalidJSON("expected key")
            }
            let key = try parseString()
            skipWhitespace()
            guard index < bytes.count, bytes[index] == 0x3A else {
                throw ConfigValueError.invalidJSON("expected colon")
            }
            index += 1
            map[key] = try parseValue()
            skipWhitespace()
            guard index < bytes.count else {
                throw ConfigValueError.invalidJSON("unterminated object")
            }
            if bytes[index] == 0x2C {
                index += 1
                continue
            }
            if bytes[index] == 0x7D {
                index += 1
                return .object(map)
            }
            throw ConfigValueError.invalidJSON("expected comma or brace")
        }
    }

    mutating func parseArray() throws -> ConfigValue {
        index += 1
        var items: [ConfigValue] = []
        skipWhitespace()
        if index < bytes.count, bytes[index] == 0x5D {
            index += 1
            return .array(items)
        }
        while true {
            items.append(try parseValue())
            skipWhitespace()
            guard index < bytes.count else {
                throw ConfigValueError.invalidJSON("unterminated array")
            }
            if bytes[index] == 0x2C {
                index += 1
                continue
            }
            if bytes[index] == 0x5D {
                index += 1
                return .array(items)
            }
            throw ConfigValueError.invalidJSON("expected comma or bracket")
        }
    }

    mutating func parseString() throws -> String {
        index += 1
        var result = String()
        var chunk: [UInt8] = []
        func flush() throws {
            guard !chunk.isEmpty else { return }
            guard let decoded = String(bytes: chunk, encoding: .utf8) else {
                throw ConfigValueError.invalidJSON("invalid UTF-8 string")
            }
            result += decoded
            chunk.removeAll(keepingCapacity: true)
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x22 {
                try flush()
                index += 1
                return result
            }
            if byte == 0x5C {
                try flush()
                index += 1
                guard index < bytes.count else {
                    throw ConfigValueError.invalidJSON("unterminated escape")
                }
                let esc = bytes[index]
                index += 1
                switch esc {
                case 0x22: result.append("\"")
                case 0x5C: result.append("\\")
                case 0x2F: result.append("/")
                case 0x62: result.append("\u{08}")
                case 0x66: result.append("\u{0C}")
                case 0x6E: result.append("\n")
                case 0x72: result.append("\r")
                case 0x74: result.append("\t")
                case 0x75:
                    let unit = try parseHex4()
                    if (0xD800...0xDBFF).contains(unit) {
                        guard index + 1 < bytes.count, bytes[index] == 0x5C,
                            bytes[index + 1] == 0x75
                        else { throw ConfigValueError.invalidJSON("unpaired surrogate") }
                        index += 2
                        let low = try parseHex4()
                        guard (0xDC00...0xDFFF).contains(low) else {
                            throw ConfigValueError.invalidJSON("unpaired surrogate")
                        }
                        let combined = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
                        guard let scalar = UnicodeScalar(combined) else {
                            throw ConfigValueError.invalidJSON("invalid surrogate")
                        }
                        result.unicodeScalars.append(scalar)
                    } else if (0xDC00...0xDFFF).contains(unit) {
                        throw ConfigValueError.invalidJSON("unpaired surrogate")
                    } else if let scalar = UnicodeScalar(unit) {
                        result.unicodeScalars.append(scalar)
                    } else {
                        throw ConfigValueError.invalidJSON("invalid unicode escape")
                    }
                default:
                    throw ConfigValueError.invalidJSON("invalid escape")
                }
                continue
            }
            if byte < 0x20 {
                throw ConfigValueError.invalidJSON("control character in string")
            }
            chunk.append(byte)
            index += 1
        }
        throw ConfigValueError.invalidJSON("unterminated string")
    }

    mutating func parseHex4() throws -> UInt32 {
        guard index + 4 <= bytes.count else {
            throw ConfigValueError.invalidJSON("short unicode escape")
        }
        var value: UInt32 = 0
        for _ in 0..<4 {
            let byte = bytes[index]
            index += 1
            let digit: UInt32
            switch byte {
            case 0x30...0x39: digit = UInt32(byte - 0x30)
            case 0x41...0x46: digit = UInt32(byte - 0x41 + 10)
            case 0x61...0x66: digit = UInt32(byte - 0x61 + 10)
            default: throw ConfigValueError.invalidJSON("invalid unicode escape")
            }
            value = (value << 4) | digit
        }
        return value
    }

    mutating func parseNumber() throws -> ConfigValue {
        let start = index
        func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }
        if index < bytes.count, bytes[index] == 0x2D { index += 1 }
        guard index < bytes.count else {
            throw ConfigValueError.invalidJSON("invalid number")
        }
        if bytes[index] == 0x30 {
            index += 1
        } else if (0x31...0x39).contains(bytes[index]) {
            while index < bytes.count, isDigit(bytes[index]) { index += 1 }
        } else {
            throw ConfigValueError.invalidJSON("invalid number")
        }
        var isFloat = false
        if index < bytes.count, bytes[index] == 0x2E {
            isFloat = true
            index += 1
            guard index < bytes.count, isDigit(bytes[index]) else {
                throw ConfigValueError.invalidJSON("invalid fraction")
            }
            while index < bytes.count, isDigit(bytes[index]) { index += 1 }
        }
        if index < bytes.count, bytes[index] == 0x65 || bytes[index] == 0x45 {
            isFloat = true
            index += 1
            if index < bytes.count, bytes[index] == 0x2B || bytes[index] == 0x2D {
                index += 1
            }
            guard index < bytes.count, isDigit(bytes[index]) else {
                throw ConfigValueError.invalidJSON("invalid exponent")
            }
            while index < bytes.count, isDigit(bytes[index]) { index += 1 }
        }
        guard index > start else {
            throw ConfigValueError.invalidJSON("unexpected character")
        }
        let token = String(decoding: bytes[start..<index], as: UTF8.self)
        if isFloat {
            guard let value = Double(token), value.isFinite else {
                throw ConfigValueError.invalidJSON("invalid number")
            }
            return .double(value)
        }
        if let value = Int(token) { return .int(value) }
        guard let value = Double(token), value.isFinite else {
            throw ConfigValueError.invalidJSON("invalid integer")
        }
        return .double(value)
    }

    mutating func expect(_ literal: String) throws {
        let expected = Array(literal.utf8)
        guard index + expected.count <= bytes.count,
            Array(bytes[index..<index + expected.count]) == expected
        else { throw ConfigValueError.invalidJSON("unexpected token") }
        index += expected.count
    }
}

private final class ConfigValueEncoder: Encoder {
    var codingPath: [CodingKey]
    var userInfo: [CodingUserInfoKey: Any] = [:]
    private(set) var result: ConfigValue?
    private let observer: ((ConfigValue) -> Void)?

    init(codingPath: [CodingKey] = [], observer: ((ConfigValue) -> Void)? = nil) {
        self.codingPath = codingPath
        self.observer = observer
    }

    func store(_ value: ConfigValue) {
        result = value
        observer?(value)
    }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        KeyedEncodingContainer(ConfigValueKeyedBox<Key>(encoder: self))
    }

    func unkeyedContainer() -> UnkeyedEncodingContainer {
        ConfigValueUnkeyedBox(encoder: self)
    }

    func singleValueContainer() -> SingleValueEncodingContainer {
        ConfigValueSingleBox(encoder: self)
    }
}

private final class ConfigValueKeyedBox<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let encoder: ConfigValueEncoder
    var codingPath: [CodingKey] { encoder.codingPath }
    private var map: [String: ConfigValue] = [:]

    init(encoder: ConfigValueEncoder) {
        self.encoder = encoder
        encoder.store(.object(map))
    }

    private func setRaw(_ value: ConfigValue, name: String) {
        map[name] = value
        encoder.store(.object(map))
    }

    private func set(_ value: ConfigValue, forKey key: Key) {
        setRaw(value, name: key.stringValue)
    }

    func encodeNil(forKey key: Key) throws { set(.null, forKey: key) }
    func encode(_ value: Bool, forKey key: Key) throws { set(.bool(value), forKey: key) }
    func encode(_ value: String, forKey key: Key) throws { set(.string(value), forKey: key) }
    func encode(_ value: Double, forKey key: Key) throws {
        guard value.isFinite else {
            throw ConfigValueError.unsupportedType("non-finite Double")
        }
        set(.double(value), forKey: key)
    }
    func encode(_ value: Float, forKey key: Key) throws {
        let converted = Double(value)
        guard converted.isFinite else {
            throw ConfigValueError.unsupportedType("non-finite Float")
        }
        set(.double(converted), forKey: key)
    }
    func encode(_ value: Int, forKey key: Key) throws { set(.int(value), forKey: key) }
    func encode(_ value: Int8, forKey key: Key) throws { set(.int(Int(value)), forKey: key) }
    func encode(_ value: Int16, forKey key: Key) throws { set(.int(Int(value)), forKey: key) }
    func encode(_ value: Int32, forKey key: Key) throws { set(.int(Int(value)), forKey: key) }
    func encode(_ value: Int64, forKey key: Key) throws { set(.int(Int(value)), forKey: key) }
    func encode(_ value: UInt, forKey key: Key) throws { set(.int(Int(exactly: value) ?? 0), forKey: key) }
    func encode(_ value: UInt8, forKey key: Key) throws { set(.int(Int(value)), forKey: key) }
    func encode(_ value: UInt16, forKey key: Key) throws { set(.int(Int(value)), forKey: key) }
    func encode(_ value: UInt32, forKey key: Key) throws { set(.int(Int(value)), forKey: key) }
    func encode(_ value: UInt64, forKey key: Key) throws { set(.int(Int(exactly: value) ?? 0), forKey: key) }

    func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
        set(try ConfigValue.encodableValue(value), forKey: key)
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy keyType: NestedKey.Type, forKey key: Key
    ) -> KeyedEncodingContainer<NestedKey> {
        let child = ConfigValueEncoder(
            codingPath: codingPath + [key],
            observer: { [weak self] value in self?.set(value, forKey: key) }
        )
        return KeyedEncodingContainer(ConfigValueKeyedBox<NestedKey>(encoder: child))
    }

    func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer {
        let child = ConfigValueEncoder(
            codingPath: codingPath + [key],
            observer: { [weak self] value in self?.set(value, forKey: key) }
        )
        return ConfigValueUnkeyedBox(encoder: child)
    }

    func superEncoder() -> Encoder {
        ConfigValueEncoder(
            codingPath: codingPath,
            observer: { [weak self] value in self?.setRaw(value, name: "super") }
        )
    }

    func superEncoder(forKey key: Key) -> Encoder {
        ConfigValueEncoder(
            codingPath: codingPath + [key],
            observer: { [weak self] value in self?.set(value, forKey: key) }
        )
    }
}

private final class ConfigValueUnkeyedBox: UnkeyedEncodingContainer {
    let encoder: ConfigValueEncoder
    var codingPath: [CodingKey] { encoder.codingPath }
    private var items: [ConfigValue] = []
    var count: Int { items.count }

    init(encoder: ConfigValueEncoder) {
        self.encoder = encoder
        encoder.store(.array(items))
    }

    private func append(_ value: ConfigValue) {
        items.append(value)
        encoder.store(.array(items))
    }

    private func replace(at index: Int, with value: ConfigValue) {
        items[index] = value
        encoder.store(.array(items))
    }

    func encodeNil() throws { append(.null) }
    func encode(_ value: Bool) throws { append(.bool(value)) }
    func encode(_ value: String) throws { append(.string(value)) }
    func encode(_ value: Double) throws {
        guard value.isFinite else {
            throw ConfigValueError.unsupportedType("non-finite Double")
        }
        append(.double(value))
    }
    func encode(_ value: Float) throws {
        let converted = Double(value)
        guard converted.isFinite else {
            throw ConfigValueError.unsupportedType("non-finite Float")
        }
        append(.double(converted))
    }
    func encode(_ value: Int) throws { append(.int(value)) }
    func encode(_ value: Int8) throws { append(.int(Int(value))) }
    func encode(_ value: Int16) throws { append(.int(Int(value))) }
    func encode(_ value: Int32) throws { append(.int(Int(value))) }
    func encode(_ value: Int64) throws { append(.int(Int(value))) }
    func encode(_ value: UInt) throws { append(.int(Int(exactly: value) ?? 0)) }
    func encode(_ value: UInt8) throws { append(.int(Int(value))) }
    func encode(_ value: UInt16) throws { append(.int(Int(value))) }
    func encode(_ value: UInt32) throws { append(.int(Int(value))) }
    func encode(_ value: UInt64) throws { append(.int(Int(exactly: value) ?? 0)) }

    func encode<T: Encodable>(_ value: T) throws {
        append(try ConfigValue.encodableValue(value))
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy keyType: NestedKey.Type
    ) -> KeyedEncodingContainer<NestedKey> {
        let position = items.count
        append(.null)
        let child = ConfigValueEncoder(
            codingPath: codingPath,
            observer: { [weak self] value in self?.replace(at: position, with: value) }
        )
        return KeyedEncodingContainer(ConfigValueKeyedBox<NestedKey>(encoder: child))
    }

    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
        let position = items.count
        append(.null)
        let child = ConfigValueEncoder(
            codingPath: codingPath,
            observer: { [weak self] value in self?.replace(at: position, with: value) }
        )
        return ConfigValueUnkeyedBox(encoder: child)
    }

    func superEncoder() -> Encoder {
        let position = items.count
        append(.null)
        return ConfigValueEncoder(
            codingPath: codingPath,
            observer: { [weak self] value in self?.replace(at: position, with: value) }
        )
    }
}

private final class ConfigValueSingleBox: SingleValueEncodingContainer {
    let encoder: ConfigValueEncoder
    var codingPath: [CodingKey] { encoder.codingPath }

    init(encoder: ConfigValueEncoder) {
        self.encoder = encoder
    }

    func encodeNil() throws { encoder.store(.null) }
    func encode(_ value: Bool) throws { encoder.store(.bool(value)) }
    func encode(_ value: String) throws { encoder.store(.string(value)) }
    func encode(_ value: Double) throws {
        guard value.isFinite else {
            throw ConfigValueError.unsupportedType("non-finite Double")
        }
        encoder.store(.double(value))
    }
    func encode(_ value: Float) throws {
        let converted = Double(value)
        guard converted.isFinite else {
            throw ConfigValueError.unsupportedType("non-finite Float")
        }
        encoder.store(.double(converted))
    }
    func encode(_ value: Int) throws { encoder.store(.int(value)) }
    func encode(_ value: Int8) throws { encoder.store(.int(Int(value))) }
    func encode(_ value: Int16) throws { encoder.store(.int(Int(value))) }
    func encode(_ value: Int32) throws { encoder.store(.int(Int(value))) }
    func encode(_ value: Int64) throws { encoder.store(.int(Int(value))) }
    func encode(_ value: UInt) throws { encoder.store(.int(Int(exactly: value) ?? 0)) }
    func encode(_ value: UInt8) throws { encoder.store(.int(Int(value))) }
    func encode(_ value: UInt16) throws { encoder.store(.int(Int(value))) }
    func encode(_ value: UInt32) throws { encoder.store(.int(Int(value))) }
    func encode(_ value: UInt64) throws { encoder.store(.int(Int(exactly: value) ?? 0)) }

    func encode<T: Encodable>(_ value: T) throws {
        encoder.store(try ConfigValue.encodableValue(value))
    }
}
