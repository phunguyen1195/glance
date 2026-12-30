import Foundation

/// Validated Supabase settings, used by both the app and the widget.
struct SupabaseConfig {
    let projectURL: URL
    let publishableKey: String

    /// True while SupabaseSecrets.swift still holds the example values.
    static var isPlaceholder: Bool {
        SupabaseSecrets.projectURL.contains("YOUR-PROJECT-REF")
            || SupabaseSecrets.publishableKey.contains("YOUR-PUBLISHABLE-KEY")
    }

    static func load() throws -> SupabaseConfig {
        let urlText = SupabaseSecrets.projectURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = SupabaseSecrets.publishableKey.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !isPlaceholder, !key.isEmpty,
              let url = URL(string: urlText), let host = url.host(), !host.isEmpty,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
        else { throw MessageError.missingConfig }

        guard !isSecretKey(key) else { throw MessageError.secretKeyInApp }
        return SupabaseConfig(projectURL: url, publishableKey: key)
    }

    /// Secret keys bypass Row Level Security, so the app refuses to use one.
    private static func isSecretKey(_ key: String) -> Bool {
        if key.hasPrefix("sb_secret_") { return true }
        // Legacy keys are JWTs whose payload names the role.
        let parts = key.split(separator: ".")
        guard parts.count == 3 else { return false }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return json["role"] as? String == "service_role"
    }
}
