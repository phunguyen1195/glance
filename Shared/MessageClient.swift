import Foundation

enum MessageError: Error, Equatable {
    case missingConfig
    case secretKeyInApp
    case noInternet
    case unreachable
    case badStatus(Int)
    case badData

    /// Full explanation, for the app.
    var message: String {
        switch self {
        case .missingConfig:
            "Supabase isn't set up. Add your project URL and publishable key to SupabaseSecrets.swift."
        case .secretKeyInApp:
            "That is a secret key. Use the publishable (anon) key instead."
        case .noInternet:
            "No internet connection."
        case .unreachable:
            "Couldn't reach Supabase. Check the project URL and that the project isn't paused."
        case .badStatus(401), .badStatus(403):
            "Supabase refused access. Check the publishable key and that step1.sql was run."
        case .badStatus(404):
            "The widget_probe table wasn't found. Run step1.sql in the Supabase SQL editor."
        case .badStatus(let code):
            "Supabase returned an error (HTTP \(code))."
        case .badData:
            "Supabase sent a response the app couldn't read."
        }
    }

    /// Short version, for the widget.
    var shortMessage: String {
        switch self {
        case .missingConfig: "Supabase not set up"
        case .secretKeyInApp: "Wrong key type"
        case .noInternet: "No internet"
        case .unreachable: "Can't reach server"
        case .badStatus(let code): "Server error (\(code))"
        case .badData: "Unreadable response"
        }
    }
}

/// Reads messages through Supabase's REST endpoint.
struct MessageClient {
    func fetchMessages() async throws -> [ProbeMessage] {
        let config = try SupabaseConfig.load()

        let endpoint = config.projectURL.appending(path: "rest/v1/widget_probe").appending(queryItems: [
            URLQueryItem(name: "select", value: "id,sender_name,body,updated_at"),
            URLQueryItem(name: "order", value: "updated_at.desc,id.desc"),
            URLQueryItem(name: "limit", value: "50"),
        ])
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        // The apikey header alone selects the anon role. Publishable keys aren't JWTs,
        // so they don't belong in an Authorization header.
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: throw MessageError.noInternet
            default: throw MessageError.unreachable
            }
        }

        guard let http = response as? HTTPURLResponse else { throw MessageError.badData }
        guard http.statusCode == 200 else { throw MessageError.badStatus(http.statusCode) }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try Self.decodeTimestamp($0) }
        do {
            return try decoder.decode([ProbeMessage].self, from: data)
        } catch {
            throw MessageError.badData
        }
    }

    /// Postgres sends 0 to 6 fractional digits. They aren't displayed, so drop them before parsing.
    private static func decodeTimestamp(_ decoder: Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let trimmed = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        guard let date = ISO8601DateFormatter().date(from: trimmed) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad timestamp: \(text)")
        }
        return date
    }
}
