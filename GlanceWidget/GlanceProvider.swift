import WidgetKit

struct GlanceEntry: TimelineEntry {
    enum Status: Equatable {
        case live
        case sample
        /// Refresh failed; showing the last good messages.
        case saved(MessageError)
        /// Refresh failed and nothing is saved.
        case failed(MessageError)
    }

    let date: Date
    let message: ProbeMessage?
    var position = 0
    var senderCount = 0
    let status: Status

    static var sample: GlanceEntry { make(ProbeMessage.samples, .sample) }

    static func make(_ messages: [ProbeMessage], _ status: Status) -> GlanceEntry {
        guard !messages.isEmpty else { return GlanceEntry(date: .now, message: nil, status: status) }
        let index = WidgetStore.currentIndex(in: messages)
        return GlanceEntry(date: .now, message: messages[index], position: index + 1,
                           senderCount: messages.count, status: status)
    }
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        if context.isPreview {
            completion(.sample)
        } else {
            Task { completion(await loadEntry()) }
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        Task {
            // A request, not a guarantee: iOS decides when the refresh really happens.
            let entry = await loadEntry()
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
        }
    }

    private func loadEntry() async -> GlanceEntry {
        if SupabaseConfig.isPlaceholder { return .sample }
        do {
            let messages = try await MessageClient().fetchMessages().latestPerSender
            WidgetStore.messages = messages
            return .make(messages, .live)
        } catch {
            let failure = error as? MessageError ?? .unreachable
            if let saved = WidgetStore.messages, !saved.isEmpty {
                return .make(saved, .saved(failure))
            }
            return GlanceEntry(date: .now, message: nil, status: .failed(failure))
        }
    }
}
