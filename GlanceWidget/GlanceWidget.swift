import SwiftUI
import WidgetKit

@main
struct GlanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlanceWidget", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry)
                // On the iOS 27.2 simulator the default animation stalled after a button tap,
                // leaving the old sender on screen, so switch without one.
                .contentTransition(.identity)
                .transaction { $0.animation = nil }
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Glance")
        .description("See the latest message from your friends.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct GlanceWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry

    var body: some View {
        if let message = entry.message {
            content(message)
        } else if case .failed(let error) = entry.status {
            notice(error.shortMessage, systemImage: "exclamationmark.triangle")
        } else {
            notice("No messages yet", systemImage: "bubble")
        }
    }

    private func content(_ message: ProbeMessage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(message.senderName)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let label = statusLabel {
                    Text(label)
                        .font(.caption2.bold())
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            Text(message.body)
                .font(family == .systemSmall ? .footnote : .body)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 4) {
                Text(message.updatedAt, format: timeFormat(for: message.updatedAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if entry.senderCount > 1 {
                    Button(intent: NextSenderIntent()) {
                        Label("\(entry.position)/\(entry.senderCount)", systemImage: "chevron.right")
                            .font(.caption.bold())
                    }
                    .accessibilityLabel("Next sender")
                }
            }
        }
    }

    private var statusLabel: String? {
        switch entry.status {
        case .sample: "SAMPLE"
        case .saved: "SAVED"
        case .live, .failed: nil
        }
    }

    private func timeFormat(for date: Date) -> Date.FormatStyle {
        Calendar.current.isDateInToday(date)
            ? .dateTime.hour().minute()
            : .dateTime.month().day().hour().minute()
    }

    private func notice(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(text).font(.footnote).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
