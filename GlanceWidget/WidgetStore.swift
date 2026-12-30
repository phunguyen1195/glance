import Foundation

/// The widget's own saved state: the last good messages and the sender on show.
/// The widget fetches for itself, so nothing here is shared with the app.
enum WidgetStore {
    private static let defaults = UserDefaults.standard
    private static let messagesKey = "lastGoodMessages"
    private static let senderKey = "currentSender"

    private struct Saved: Codable {
        let projectURL: String
        let messages: [ProbeMessage]
    }

    /// Last good messages, ignored if they came from a different Supabase project.
    static var messages: [ProbeMessage]? {
        get {
            guard let data = defaults.data(forKey: messagesKey),
                  let saved = try? JSONDecoder().decode(Saved.self, from: data),
                  saved.projectURL == SupabaseSecrets.projectURL
            else { return nil }
            return saved.messages
        }
        set {
            let saved = newValue.map { Saved(projectURL: SupabaseSecrets.projectURL, messages: $0) }
            defaults.set(saved.flatMap { try? JSONEncoder().encode($0) }, forKey: messagesKey)
        }
    }

    static func currentIndex(in messages: [ProbeMessage]) -> Int {
        let sender = defaults.string(forKey: senderKey)
        return messages.firstIndex { $0.senderName == sender } ?? 0
    }

    static func showNextSender() {
        let messages = SupabaseConfig.isPlaceholder ? ProbeMessage.samples : (self.messages ?? [])
        guard !messages.isEmpty else { return }
        let next = (currentIndex(in: messages) + 1) % messages.count
        defaults.set(messages[next].senderName, forKey: senderKey)
    }
}
