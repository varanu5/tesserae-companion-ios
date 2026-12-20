import SwiftUI
import TesseraeKit
import UIKit

struct RemindersBridgeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(RemindersBridgeModel.self) private var bridgeModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var deleteConfirmationPresented = false

    var body: some View {
        Form {
            if appModel.supportsRemindersPersonalData {
                syncStatusSection
                if bridgeModel.authorizationState == .fullAccess { listsSection }
                PersonalDataSyncSettings(
                    selection: Binding(
                        get: { bridgeModel.retention },
                        set: { bridgeModel.setRetention($0) }
                    ),
                    maximumTTLSeconds: appModel.personalDataMaximumTTLSeconds,
                    allowsNever: appModel.supportsPersonalDataRetention,
                    isBusy: bridgeModel.isBusy
                ) {
                    authorizationContent
                }

                if bridgeModel.isEnabled || bridgeModel.sourceStatus != nil {
                    syncManagementSection
                }
            } else {
                TesseraeSettingsSection {
                    Label(
                        "This server doesn’t support Reminders.",
                        systemImage: "server.rack"
                    )
                    .foregroundStyle(.secondary)
                }
            }
        }
        .tesseraeSettingsLayout()
        .tesseraeScreenBackground()
        .safeAreaInset(edge: .bottom) {
            if appModel.supportsRemindersPersonalData, needsConfirmation, let action = primarySyncAction {
                PersonalDataActionButton(action: action)
            }
        }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: appModel.activeStorageID) {
            await bridgeModel.load(using: appModel)
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await bridgeModel.load(using: appModel) }
        }
    }

    private var listsSection: some View {
        TesseraeSettingsSection {
            ForEach(bridgeModel.lists) { list in
                Toggle(isOn: Binding(
                    get: { bridgeModel.selectedListIDs.contains(list.id) },
                    set: { _ in bridgeModel.toggleList(list.id) }
                )) {
                    LabeledContent {
                        if let count = bridgeModel.listItemCounts[list.id] {
                            Text(String.localizedStringWithFormat(String(localized: "%lld items"), count))
                                .font(.subheadline)
                        }
                    } label: {
                        Text(list.title)
                    }
                }
                .toggleStyle(TesseraeSettingsSelectionStyle())
                .disabled(bridgeModel.isBusy)
            }
            ForEach(bridgeModel.unavailableSelectedLists) { list in
                Button {
                    bridgeModel.removeUnavailableList(list.id)
                } label: {
                    HStack {
                        Label("\(list.title) is no longer available", systemImage: "exclamationmark.triangle.fill")
                        Spacer()
                        Text("Remove")
                    }
                    .foregroundStyle(TesseraeTheme.warning)
                }
                .buttonStyle(.plain)
                .disabled(bridgeModel.isBusy)
            }
        } header: {
            Text("Shared Lists")
            Text(verbatim: "\(bridgeModel.selectedListIDs.count) / \(ReminderSnapshotFactory.maximumListCount)")
                .monospacedDigit()
        }
    }

    private var needsConfirmation: Bool {
        !bridgeModel.isEnabled || bridgeModel.hasPendingSelectionChanges
    }

    private var syncStatusSection: some View {
        TesseraeSettingsSection {
            PersonalDataSyncStatusView(
                state: syncState,
                sourceStatus: bridgeModel.sourceStatus,
                summary: remindersSyncSummary,
                feedbackMessage: syncFeedbackMessage,
                syncNote: "Checks on app open and after edits. Only Sync Now uploads unchanged lists.",
                sharingNote: "Only incomplete reminders from selected lists are sent to this server.",
                privacyNote: "Notes, links, alarms and locations stay on this device.",
                action: needsConfirmation ? nil : primarySyncAction
            )
        }
    }

    private var syncState: PersonalDataSyncState {
        .reminders(
            isSupported: appModel.supportsRemindersPersonalData,
            model: bridgeModel
        )
    }

    private var syncFeedbackMessage: String? {
        if let errorMessage = bridgeModel.errorMessage {
            if bridgeModel.sourceStatus != nil {
                return String(
                    localized: "The latest refresh did not complete. The existing server snapshot is still available."
                )
            }
            return errorMessage
        }
        switch syncState {
        case .off, .needsAccess:
            return bridgeModel.confirmationMessage
        default:
            return nil
        }
    }

    private var remindersSyncSummary: String? {
        guard bridgeModel.sourceStatus != nil else { return nil }
        var values: [String] = []
        if let includedListCount = bridgeModel.includedListCount {
            values.append(
                String.localizedStringWithFormat(
                    String(localized: "%lld lists"),
                    includedListCount
                )
            )
        }
        if let itemCount = bridgeModel.itemCount {
            values.append(
                String.localizedStringWithFormat(
                    String(localized: "%lld incomplete reminders"),
                    itemCount
                )
            )
        }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }

    private var primarySyncAction: PersonalDataSyncAction? {
        guard
            !bridgeModel.isBusy,
            bridgeModel.authorizationState == .fullAccess
        else { return nil }
        if bridgeModel.isEnabled {
            return PersonalDataSyncAction(
                title: bridgeModel.hasPendingSelectionChanges
                    ? "Apply Changes and Sync"
                    : "Sync Now",
                systemImage: "arrow.triangle.2.circlepath",
                perform: {
                    await bridgeModel.syncNow(using: appModel)
                }
            )
        }
        guard !bridgeModel.selectedListIDs.isEmpty else { return nil }
        return PersonalDataSyncAction(
            title: "Enable and Sync",
            systemImage: "arrow.up.circle",
            perform: {
                await bridgeModel.enableAndSync(using: appModel)
            }
        )
    }

    @ViewBuilder
    private var authorizationContent: some View {
        switch bridgeModel.authorizationState {
        case .notDetermined:
            Button {
                Task { await bridgeModel.requestAccess() }
            } label: {
                if bridgeModel.isBusy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Requesting Access…")
                    }
                } else {
                    Label("Allow Reminders Access", systemImage: "checklist")
                }
            }
            .disabled(bridgeModel.isBusy)
        case .denied, .fullAccess:
            Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
                HStack {
                    TesseraeSettingsLabel(
                        title: "Reminders Access",
                        symbol: bridgeModel.authorizationState == .denied ? "hand.raised" : "checkmark.shield",
                        value: bridgeModel.authorizationState == .denied
                            ? String(localized: "Allow Full Access") : String(localized: "Full access allowed")
                    )
                    Image(systemName: "arrow.up.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color.primary)
            }
            .accessibilityHint("Open in iOS Settings")
        }
    }

    private var syncManagementSection: some View {
        TesseraeSettingsSection {
            syncManagementControls
        } header: {
            Text("Manage Sync")
        }
    }

    @ViewBuilder
    private var syncManagementControls: some View {
        if bridgeModel.isEnabled {
            deleteSnapshotButton(
                title: "Stop Sync and Delete Snapshot",
                systemImage: "trash"
            )
        } else {
            if bridgeModel.sourceStatus != nil {
                deleteSnapshotButton(
                    title: "Delete Existing Snapshot",
                    systemImage: "trash"
                )
            }
        }
    }

    private func deleteSnapshotButton(
        title: LocalizedStringKey,
        systemImage: String
    ) -> some View {
        Button(role: .destructive) {
            deleteConfirmationPresented = true
        } label: {
            busyLabel(
                title: title,
                systemImage: systemImage,
                showsProgress: false
            )
        }
        .disabled(bridgeModel.isBusy)
        .confirmationDialog(
            "Stop Reminders Sync?",
            isPresented: $deleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Stop Sync and Delete Snapshot", role: .destructive) {
                Task {
                    await bridgeModel.disableAndDelete(using: appModel)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Selected lists stay on this device. Tesserae deletes the latest snapshot now; rendered History thumbnails expire normally."
            )
        }
    }

    private func busyLabel(
        title: LocalizedStringKey,
        systemImage: String,
        showsProgress: Bool = true
    ) -> some View {
        HStack(spacing: 8) {
            Group {
                if showsProgress && bridgeModel.isBusy {
                    ProgressView()
                } else {
                    Image(systemName: systemImage)
                }
            }
            .frame(width: 28)
            Text(title)
        }
    }
}
