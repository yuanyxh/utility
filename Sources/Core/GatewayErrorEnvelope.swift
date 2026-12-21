import Foundation

/// Reads the error text from current and legacy gateway envelopes.
enum GatewayErrorEnvelope {
    static func message(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return message(from: json)
    }

    static func message(from json: [String: Any]) -> String? {
        if let detail = json[ProtocolConventions.Envelope.detail] as? String, !detail.isEmpty {
            return detail
        }
        if let code = json[ProtocolConventions.Envelope.errorCode] as? String, !code.isEmpty {
            return code
        }
        if let legacy = json[ProtocolConventions.Envelope.legacyError] as? String, !legacy.isEmpty {
            return legacy
        }
        return nil
    }
}
