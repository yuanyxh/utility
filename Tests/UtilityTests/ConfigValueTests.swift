import XCTest

@testable import utility

final class ConfigValueTests: XCTestCase {
    func testRoundTripAllCases() throws {
        let value = ConfigValue.object([
            "null": .null,
            "bool": .bool(true),
            "int": .int(42),
            "double": .double(3.5),
            "string": .string("hello"),
            "array": .array([.int(1), .string("two")]),
            "nested": .object(["flag": .bool(false)]),
            "intDouble": .double(30),
            "empty": .string(""),
            "boolLike": .string("true"),
            "intLike": .string("42"),
            "nullLike": .string("null"),
        ])
        let json = try value.jsonData()
        let decoded = try ConfigValue.loadJSON(json)
        XCTAssertEqual(decoded, value)
        let yaml = try value.yamlString()
        let loaded = try ConfigValue.loadYAML(yaml)
        XCTAssertEqual(loaded, value)
    }

    func testJSONRoundTripPreservesIntegralDoubleAndUnicode() throws {
        let value = ConfigValue.object([
            "ratio": .double(30),
            "text": .string("中文😀\n\"quote\""),
            "tiny": .double(1e-7),
        ])
        let json = try value.jsonData(pretty: false, sortedKeys: true)
        let text = String(decoding: json, as: UTF8.self)
        XCTAssertTrue(text.contains("30.0"))
        XCTAssertEqual(try ConfigValue.loadJSON(json), value)
    }

    func testYAMLLoadKeepsTimestampAsStringAndQuotesAmbiguousKeys() throws {
        let loaded = try ConfigValue.loadYAML("created: 2026-12-22\nlabel: text\n")
        XCTAssertEqual(loaded["created"], .string("2026-12-22"))
        let value = ConfigValue.object([
            "true": .int(1),
            "null": .int(2),
            "2026-12-22": .int(3),
        ])
        let yaml = try value.yamlString(sortedKeys: true)
        XCTAssertTrue(yaml.contains("'true'") || yaml.contains("\"true\""))
        XCTAssertTrue(yaml.contains("'null'") || yaml.contains("\"null\""))
    }

    func testJSONSurrogatePairAndInvalidInput() throws {
        let decoded = try ConfigValue.loadJSON(#"{"emoji":"\ud83d\ude00"}"#)
        XCTAssertEqual(decoded["emoji"], .string("😀"))
        XCTAssertThrowsError(try ConfigValue.loadJSON("{\"a\":}"))
        XCTAssertThrowsError(try ConfigValue.loadJSON("{\"a\":1} trailing"))
    }

    func testFromEncodablePreservesExplicitNilOptionalAndNonFiniteRejected() throws {
        struct Explicit: Encodable {
            let a: String
            let b: String?
            enum CodingKeys: String, CodingKey { case a, b }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(a, forKey: .a)
                try c.encode(b, forKey: .b)
            }
        }
        let value = try ConfigValue.fromEncodable(Explicit(a: "x", b: nil))
        XCTAssertEqual(value["b"], .null)
        struct Synthesized: Encodable {
            let a: String
            let b: String?
        }
        let omitted = try ConfigValue.fromEncodable(Synthesized(a: "x", b: nil))
        XCTAssertNil(omitted["b"])
        struct Bad: Encodable { let ratio: Double }
        XCTAssertThrowsError(try ConfigValue.fromEncodable(Bad(ratio: .nan)))
        XCTAssertThrowsError(try ConfigValue.double(.infinity).jsonData())
    }

    func testJSONRejectsMalformedNumbersEscapesAndTruncation() throws {
        for raw in ["{\"a\":01}", "{\"a\":.5}", "{\"a\":+1}", "{\"a\":1.}"] {
            XCTAssertThrowsError(try ConfigValue.loadJSON(raw), raw)
        }
        XCTAssertEqual(
            try ConfigValue.loadJSON("{\"a\":9223372036854775808}")["a"],
            .double(9223372036854775808.0)
        )
        let bom = Data([0xEF, 0xBB, 0xBF] + Array("{\"a\":1}".utf8))
        XCTAssertEqual(try ConfigValue.loadJSON(bom)["a"], .int(1))
        for raw in [
            "", "{\"a\":}", "{\"a\":1} trailing", "\"\\x\"", "\"\\udc00\"",
            "\"\\u12\"", "\"raw\nnewline\"",
        ] {
            XCTAssertThrowsError(try ConfigValue.loadJSON(raw), raw)
        }
    }

    func testFlexibleIntValueAcceptsOnlyIntegralNumbers() {
        XCTAssertEqual(ConfigValue.double(30).flexibleIntValue, 30)
        XCTAssertEqual(ConfigValue.int(4).flexibleIntValue, 4)
        XCTAssertNil(ConfigValue.double(1.5).flexibleIntValue)
        XCTAssertNil(ConfigValue.double(1e30).flexibleIntValue)
        XCTAssertNil(ConfigValue.bool(true).flexibleIntValue)
    }

    func testFromEncodablePreservesIntegralDouble() throws {
        struct Sample: Encodable {
            let ratio: Double
            let count: Int
        }
        let value = try ConfigValue.fromEncodable(Sample(ratio: 30.0, count: 2))
        XCTAssertEqual(value, .object(["ratio": .double(30), "count": .int(2)]))
    }

    func testYAMLLoadSupportsNativeScalars() throws {
        let loaded = try ConfigValue.loadYAML(
            """
            number: 7
            ratio: 0.25
            enabled: true
            label: text
            empty:
            list:
              - a
              - 2
            """
        )
        XCTAssertEqual(loaded["number"], .int(7))
        XCTAssertEqual(loaded["ratio"], .double(0.25))
        XCTAssertEqual(loaded["enabled"], .bool(true))
        XCTAssertEqual(loaded["label"], .string("text"))
        XCTAssertEqual(loaded["empty"], .null)
        XCTAssertEqual(loaded["list"], .array([.string("a"), .int(2)]))
    }

    func testMergingPreservesUnknownKeysAndReplacesDynamicMaps() {
        let original = ConfigValue.object([
            "search": .object([
                "runtime": .object([
                    "parallel": .bool(false),
                    "legacyExtra": .string("keep"),
                ])
            ]),
            "mcp": .object([
                "synonyms": .object(["old": .string("gone")]),
                "unknownNested": .int(1),
            ]),
        ])
        let updated = ConfigValue.object([
            "search": .object([
                "runtime": .object(["parallel": .bool(true)])
            ]),
            "mcp": .object([
                "synonyms": .object(["new": .string("here")])
            ]),
        ])

        let merged = original.merging(updated, dynamicMapPaths: ["mcp.synonyms"])

        XCTAssertEqual(merged["search"]?["runtime"]?["parallel"], .bool(true))
        XCTAssertEqual(merged["search"]?["runtime"]?["legacyExtra"], .string("keep"))
        XCTAssertEqual(merged["mcp"]?["unknownNested"], .int(1))
        XCTAssertEqual(merged["mcp"]?["synonyms"], .object(["new": .string("here")]))
        XCTAssertNil(merged["mcp"]?["synonyms"]?["old"])
    }

    func testLeafPaths() {
        let value = ConfigValue.object([
            "general": .object(["httpTimeout": .double(30)]),
            "mcp": .object([
                "neuron": .object(["beam": .int(4)]),
                "empty": .object([:]),
            ]),
        ])
        XCTAssertEqual(
            value.leafPaths(),
            ["general.httpTimeout", "mcp.empty", "mcp.neuron.beam"]
        )
        XCTAssertEqual(ConfigValue.int(1).leafPaths(prefix: "a"), ["a"])
    }

    func testFromEncodableBuildsObject() throws {
        struct Sample: Encodable {
            let name: String
            let count: Int
        }
        let value = try ConfigValue.fromEncodable(Sample(name: "x", count: 3))
        XCTAssertEqual(value, .object(["name": .string("x"), "count": .int(3)]))
    }

    func testNodeAndJSONSortedKeys() throws {
        let value = ConfigValue.object(["b": .int(2), "a": .int(1)])
        let json = try String(decoding: value.jsonData(), as: UTF8.self)
        XCTAssertLessThan(
            json.range(of: "\"a\"")!.lowerBound, json.range(of: "\"b\"")!.lowerBound
        )
        let yaml = try value.yamlString(sortedKeys: true)
        XCTAssertLessThan(
            yaml.range(of: "a:")!.lowerBound, yaml.range(of: "b:")!.lowerBound
        )
    }
}
