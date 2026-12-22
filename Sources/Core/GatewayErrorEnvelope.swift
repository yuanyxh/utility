import Foundation

/// Reads the error text from current and legacy gateway envelopes.
enum GatewayErrorEnvelope {
    static func message(from data: Data) -> String? {
        guard let json = try? ConfigValue.loadJSON(data) else {
            return nil
        }
        return message(from: json)
    }

    static func message(from json: ConfigValue) -> String? {
        for key in [
            ProtocolConventions.Envelope.detail,
            ProtocolConventions.Envelope.errorCode,
            ProtocolConventions.Envelope.legacyError,
        ] {
            if case .string(let value)? = json[key], !value.isEmpty {
                return value
            }
        }
        return nil
    }
}
