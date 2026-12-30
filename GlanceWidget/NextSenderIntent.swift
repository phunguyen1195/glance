import AppIntents

struct NextSenderIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Sender"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        // WidgetKit reloads the timeline when this returns.
        WidgetStore.showNextSender()
        return .result()
    }
}
