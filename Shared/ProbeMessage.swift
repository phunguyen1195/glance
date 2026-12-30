import Foundation

/// One row of public.widget_probe.
struct ProbeMessage: Codable, Identifiable, Hashable {
    let id: Int64
    let senderName: String
    let body: String
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body
        case senderName = "sender_name"
        case updatedAt = "updated_at"
    }

    /// Made-up messages, shown only with a "Sample" label.
    static var samples: [ProbeMessage] {
        [
            ProbeMessage(id: -1, senderName: "Mina", body: "Made it to the top! The view is unreal.",
                         updatedAt: .now.addingTimeInterval(-5 * 60)),
            ProbeMessage(id: -2, senderName: "Theo", body: "Coffee at 3? I found a new place.",
                         updatedAt: .now.addingTimeInterval(-40 * 60)),
        ]
    }
}

extension Array where Element == ProbeMessage {
    /// Keeps the first message for each sender. Input is newest first, so that is the latest one.
    var latestPerSender: [ProbeMessage] {
        var seen = Set<String>()
        return filter { seen.insert($0.senderName).inserted }
    }
}
