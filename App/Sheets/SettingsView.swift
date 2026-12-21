import SwiftUI
import UIKit
import MenaceCore

/// Public product support and privacy pages, versioned with the app.
enum AppLinks {
    static let privacy = URL(string: "https://littlemenace.fun/privacy")!
    static let support = URL(string: "https://littlemenace.fun/support")!
    static let site = URL(string: "https://littlemenace.fun")!
}

struct SettingsView: View {
    @Environment(GameModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    /// Edited locally and committed on return or close, so spaces survive typing.
    @State private var nameDraft = ""

    var body: some View {
        let prefs = model.state.prefs
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $nameDraft, prompt: Text("Your gremlin"))
                        .onSubmit { model.rename(nameDraft) }
                        .onChange(of: nameDraft) { _, new in
                            if new.count > PetState.maxNameLength { nameDraft = String(new.prefix(PetState.maxNameLength)) }
                        }
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Name")
                }
                .creamSection()

                Section {
                    NavigationLink {
                        PointsView()
                    } label: {
                        HStack {
                            Label("Points", systemImage: "star.fill")
                            Spacer()
                            Text(model.state.points.total, format: .number)
                                .monospacedDigit()
                                .foregroundStyle(Color.primary.opacity(0.7))
                        }
                    }
                    Button {
                        dismiss()
                        // Let the sheet finish closing before the guide appears.
                        Task {
                            try? await Task.sleep(for: .seconds(0.45))
                            model.showHowToPlay = true
                        }
                    } label: {
                        Label("How to Play", systemImage: "book.fill")
                    }
                }
                .creamSection()

                Section {
                    Toggle(isOn: Binding(get: { prefs.sound }, set: { model.setSound($0) })) {
                        Label("Sound", systemImage: "speaker.wave.2.fill")
                    }
                    Toggle(isOn: Binding(get: { prefs.haptics }, set: { model.setHaptics($0) })) {
                        Label("Haptics", systemImage: "hand.tap.fill")
                    }
                }
                .creamSection()

                Section {
                    Toggle(isOn: Binding(get: { prefs.remindersEnabled }, set: { on in Task { await model.setReminders(on) } })) {
                        Label("Reminders", systemImage: "bell.fill")
                    }
                    if prefs.remindersEnabled {
                        DatePicker("Time", selection: Binding(get: { reminderTime(prefs) }, set: { model.setReminderTime($0) }),
                                   displayedComponents: .hourAndMinute)
                    }
                    if model.notificationsDenied {
                        Button("Notifications are off in iOS Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .font(.footnote)
                    }
                } footer: {
                    Text("At most one gentle nudge a day, and they stop if you're away for a few days.")
                        .foregroundStyle(Color.primary.opacity(0.8))
                }
                .creamSection()

                Section {
                    ForEach(Catalog.collections) { c in
                        NavigationLink {
                            CollectionView(collection: c)
                        } label: {
                            Label(c.name, systemImage: "sparkles")
                        }
                    }
                    Button {
                        Task { await model.purchases.restore() }
                    } label: {
                        HStack {
                            Label("Restore Purchases", systemImage: "arrow.clockwise")
                            Spacer()
                            if model.purchases.state == .purchasing { ProgressView() }
                            if model.purchases.state == .restored { Image(systemName: "checkmark") }
                        }
                    }
                    if model.purchases.state == .restored {
                        Text(model.purchases.entitlements.isEmpty ? L("Nothing to restore on this Apple Account.") : L("Purchases restored."))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if case .failed(let message) = model.purchases.state {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    Link(destination: AppLinks.privacy) { Label("Privacy", systemImage: "hand.raised.fill") }
                    Link(destination: AppLinks.support) { Label("Support", systemImage: "questionmark.circle.fill") }
                    if let mail = FeedbackMail.url() {
                        Link(destination: mail) { Label("Send Feedback", systemImage: "envelope.fill") }
                    }
                }
                .creamSection()

                Section {
                    Button(role: .destructive) { confirmReset = true } label: {
                        Label("Start Over", systemImage: "arrow.counterclockwise")
                    }
                } footer: {
                    Text(LF("Start Over resets %@'s level, points, stamps and discoveries. Purchases stay yours.", model.state.displayName))
                        .foregroundStyle(Color.primary.opacity(0.8))
                }
                .creamSection()
            }
            .creamForm()
            .onAppear { nameDraft = model.state.name }
            .onDisappear { if nameDraft != model.state.name { model.rename(nameDraft) } }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Start over with a new gremlin?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Start Over", role: .destructive) {
                    nameDraft = ""
                    model.reset()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone.")
            }
        }
    }

    private func reminderTime(_ prefs: Preferences) -> Date {
        Calendar.current.date(bySettingHour: prefs.reminderHour, minute: prefs.reminderMinute, second: 0, of: Date()) ?? Date()
    }
}
