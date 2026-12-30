import SwiftUI
import WidgetKit

struct MessagesView: View {
    @State private var messages: [ProbeMessage] = []
    @State private var error: MessageError?
    @State private var isLoading = false
    @State private var hasLoaded = false

    private let isSample = SupabaseConfig.isPlaceholder

    var body: some View {
        NavigationStack {
            List {
                if isSample {
                    Section {
                        Label("Sample data. Add your Supabase URL and publishable key to SupabaseSecrets.swift to see real messages.",
                              systemImage: "info.circle")
                    }
                } else if let error {
                    Section {
                        Label(error.message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }

                Section(isSample ? "Sample messages" : "Messages") {
                    ForEach(messages) { MessageRow(message: $0) }
                    if messages.isEmpty, hasLoaded, error == nil {
                        Text("No messages yet. If you expected some, check that step1.sql was run.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Glance")
            .toolbar {
                Button {
                    Task { await refresh() }
                } label: {
                    if isLoading { ProgressView() } else { Text("Refresh") }
                }
                .disabled(isLoading)
            }
            .task { await load() }
        }
    }

    private func refresh() async {
        await load()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func load() async {
        guard !isSample else {
            messages = ProbeMessage.samples
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            messages = try await MessageClient().fetchMessages()
            error = nil
            hasLoaded = true
        } catch let failure as MessageError {
            error = failure   // Messages already on screen stay there.
        } catch {
            // Cancelled: nothing to show.
        }
    }
}

private struct MessageRow: View {
    let message: ProbeMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(message.senderName).font(.headline)
                Spacer()
                Text(message.updatedAt, format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(message.body)
        }
        .accessibilityElement(children: .combine)
    }
}
