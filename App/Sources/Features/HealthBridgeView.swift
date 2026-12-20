import SwiftUI
import TesseraeKit

struct HealthBridgeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(HealthBridgeModel.self) private var bridgeModel
    @Environment(\.openURL) private var openURL
    @State private var deleteConfirmationPresented = false
    @State private var healthAccessInstructionsPresented = false

    var body: some View {
        Form {
            if !appModel.supportsHealthSummaryPersonalData {
                unsupportedSection
            } else if bridgeModel.authorizationState == .unavailable {
                unavailableSection
            } else {
                syncStatusSection
                selectionSection
                PersonalDataSyncSettings(
                    selection: Binding(
                        get: { bridgeModel.retention },
                        set: { bridgeModel.setRetention($0) }
                    ),
                    maximumTTLSeconds: appModel.personalDataMaximumTTLSeconds,
                    allowsNever: appModel.supportsPersonalDataRetention,
                    isBusy: bridgeModel.isBusy,
                    warning: bridgeModel.isEnabled && bridgeModel.selectedSections.isEmpty
                        ? "Nothing selected. Stop sync to delete the server snapshot." : nil
                ) {
                    if bridgeModel.authorizationState == .reviewed { manageAccessButton }
                }
                if bridgeModel.isEnabled || bridgeModel.sourceStatus != nil {
                    syncManagementSection
                }
            }
        }
        .tesseraeSettingsLayout()
        .tesseraeScreenBackground()
        .safeAreaInset(edge: .bottom) {
            if appModel.supportsHealthSummaryPersonalData {
                if bridgeModel.authorizationState == .reviewRequired {
                    PersonalDataActionButton(action: PersonalDataSyncAction(
                        title: "Continue to Health", systemImage: "checkmark.shield",
                        perform: { await bridgeModel.requestAccess() }
                    ))
                    .disabled(bridgeModel.isBusy || bridgeModel.selectedSections.isEmpty)
                } else if needsConfirmation, let action = primarySyncAction {
                    PersonalDataActionButton(action: action)
                }
            }
        }
        .navigationTitle("Health")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: appModel.activeStorageID) {
            await bridgeModel.load(using: appModel)
        }
    }

    private var selectionSection: some View {
        TesseraeSettingsSection {
            sectionToggle(
                .activity,
                title: "Activity",
                subtitle: "Steps, distance, Move, Exercise, and Stand"
            )
            sectionToggle(
                .sleep,
                title: "Sleep",
                subtitle: "Bedtime, wake time, duration, and stages"
            )
            sectionToggle(
                .workouts,
                title: "Workouts",
                subtitle: "Type, time, duration, and supported totals"
            )
        } header: {
            Text("Share")
        }
    }

    private var manageAccessButton: some View {
        Button("Manage Health Access", systemImage: "heart.text.clipboard") {
            healthAccessInstructionsPresented = true
        }
        .alert("Manage Health Access", isPresented: $healthAccessInstructionsPresented) {
            Button("Open Health App") {
                if let url = URL(string: "x-apple-health://") { openURL(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Open Health, tap your profile picture, then Apps, then Tesserae.")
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
                summary: healthSyncSummary,
                feedbackMessage: syncFeedbackMessage,
                syncNote: "Checks on app open. Background updates depend on iOS.",
                sharingNote: "Only selected summaries are sent to this server.",
                privacyNote: "Excludes routes, location, heart rate, raw samples, identifiers, device details, notes and metadata.",
                action: needsConfirmation ? nil : primarySyncAction
            )
        }
    }

    private var syncState: PersonalDataSyncState {
        .health(
            isSupported: appModel.supportsHealthSummaryPersonalData,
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

    private var healthSyncSummary: String? {
        guard bridgeModel.sourceStatus != nil else { return nil }
        var values: [String] = []
        if let activityDayCount = bridgeModel.activityDayCount {
            values.append(
                String.localizedStringWithFormat(
                    String(localized: "%lld activity days"),
                    activityDayCount
                )
            )
        }
        if let sleepNightCount = bridgeModel.sleepNightCount {
            values.append(
                String.localizedStringWithFormat(
                    String(localized: "%lld sleep nights"),
                    sleepNightCount
                )
            )
        }
        if let workoutCount = bridgeModel.workoutCount {
            values.append(
                String.localizedStringWithFormat(
                    String(localized: "%lld workouts"),
                    workoutCount
                )
            )
        }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }

    private var primarySyncAction: PersonalDataSyncAction? {
        guard !bridgeModel.isBusy else { return nil }
        if bridgeModel.isEnabled {
            guard
                !bridgeModel.selectedSections.isEmpty,
                bridgeModel.authorizationState == .reviewed
            else { return nil }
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
        guard
            !bridgeModel.selectedSections.isEmpty,
            bridgeModel.authorizationState == .reviewed
        else { return nil }
        return PersonalDataSyncAction(
            title: "Enable and Sync",
            systemImage: "arrow.up.circle",
            perform: {
                await bridgeModel.enableAndSync(using: appModel)
            }
        )
    }

    private var syncManagementSection: some View {
        TesseraeSettingsSection {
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
        } header: {
            Text("Manage Sync")
        }
    }

    private var unsupportedSection: some View {
        TesseraeSettingsSection {
            Label(
                "This server doesn’t support Health summaries.",
                systemImage: "server.rack"
            )
            .foregroundStyle(.secondary)
        }
    }

    private var unavailableSection: some View {
        TesseraeSettingsSection {
            Label(
                "Set up Health on an iPhone.",
                systemImage: "heart.slash"
            )
            .foregroundStyle(.secondary)
        }
    }

    private func sectionToggle(
        _ section: HealthSummarySection,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey
    ) -> some View {
        Toggle(
            isOn: Binding(
                get: { bridgeModel.selectedSections.contains(section) },
                set: { _ in bridgeModel.toggleSection(section) }
            )
        ) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if bridgeModel.selectedSections.contains(section) {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityHint(subtitle)
        .disabled(bridgeModel.isBusy)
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
            "Stop Health Sync?",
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
                "This deletes the latest server snapshot. Rendered images remain until replaced or expired."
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

struct PersonalDataSyncAction {
    let title: LocalizedStringKey
    let systemImage: String
    let perform: @MainActor () async -> Void
}

enum PersonalDataSyncState: Equatable {
    case unsupported
    case unavailable
    case needsAccess
    case off
    case syncing
    case changesPending
    case waitingForFirstSync
    case fresh
    case stale
    case expired
    case failed

    @MainActor
    static func reminders(
        isSupported: Bool,
        model: RemindersBridgeModel
    ) -> Self {
        resolve(
            isSupported: isSupported,
            isAvailable: true,
            isBusy: model.isBusy,
            hasError: model.errorMessage != nil,
            needsAccess: model.authorizationState == .denied
                || model.isEnabled
                    && model.authorizationState != .fullAccess,
            isEnabled: model.isEnabled,
            hasPendingChanges: model.hasPendingSelectionChanges,
            freshness: model.sourceStatus?.state
        )
    }

    @MainActor
    static func health(
        isSupported: Bool,
        model: HealthBridgeModel
    ) -> Self {
        resolve(
            isSupported: isSupported,
            isAvailable: model.authorizationState != .unavailable,
            isBusy: model.isBusy,
            hasError: model.errorMessage != nil,
            needsAccess: model.isEnabled
                && model.authorizationState != .reviewed,
            isEnabled: model.isEnabled,
            hasPendingChanges: model.hasPendingSelectionChanges,
            freshness: model.sourceStatus?.state
        )
    }

    static func resolve(
        isSupported: Bool,
        isAvailable: Bool,
        isBusy: Bool,
        hasError: Bool,
        needsAccess: Bool,
        isEnabled: Bool,
        hasPendingChanges: Bool,
        freshness: PersonalDataFreshness?
    ) -> Self {
        guard isSupported else { return .unsupported }
        guard isAvailable else { return .unavailable }
        if isBusy { return .syncing }
        if needsAccess { return .needsAccess }
        guard isEnabled else { return .off }
        if hasPendingChanges { return .changesPending }
        if let freshness {
            switch freshness {
            case .fresh: return .fresh
            case .stale: return .stale
            case .expired: return .expired
            }
        }
        return hasError ? .failed : .waitingForFirstSync
    }

    var settingsLabel: String {
        switch self {
        case .unsupported: String(localized: "Server update required")
        case .unavailable: String(localized: "Unavailable")
        case .needsAccess: String(localized: "Needs Access")
        case .off: String(localized: "Off")
        case .syncing: String(localized: "Syncing…")
        case .changesPending: String(localized: "Changes Pending")
        case .waitingForFirstSync: String(localized: "Not Synced")
        case .fresh: String(localized: "Synced")
        case .stale: String(localized: "Needs Refresh")
        case .expired: String(localized: "Expired")
        case .failed: String(localized: "Sync Failed")
        }
    }

    var title: String {
        switch self {
        case .unsupported: String(localized: "Server update required")
        case .unavailable: String(localized: "Health is unavailable")
        case .needsAccess: String(localized: "Access required")
        case .off: String(localized: "Sync is off")
        case .syncing: String(localized: "Syncing…")
        case .changesPending: String(localized: "Changes ready to apply")
        case .waitingForFirstSync: String(localized: "Waiting for first sync")
        case .fresh: String(localized: "Up to date")
        case .stale: String(localized: "Needs refresh")
        case .expired: String(localized: "Snapshot expired")
        case .failed: String(localized: "Sync failed")
        }
    }

    var symbolName: String {
        switch self {
        case .unsupported: "server.rack"
        case .unavailable: "heart.slash.fill"
        case .needsAccess: "exclamationmark.shield.fill"
        case .off: "pause.circle.fill"
        case .syncing: "arrow.triangle.2.circlepath"
        case .changesPending: "arrow.up.circle.fill"
        case .waitingForFirstSync: "clock.fill"
        case .fresh: "checkmark.circle.fill"
        case .stale: "exclamationmark.circle.fill"
        case .expired: "xmark.octagon.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .fresh: TesseraeTheme.success
        case .needsAccess, .changesPending, .stale: TesseraeTheme.warning
        case .expired, .failed: TesseraeTheme.danger
        case .syncing: TesseraeTheme.info
        case .unsupported, .unavailable, .off, .waitingForFirstSync: .secondary
        }
    }
}

struct PersonalDataActionButton: View {
    let action: PersonalDataSyncAction

    var body: some View {
        Button {
            Task { await action.perform() }
        } label: {
            Label(action.title, systemImage: action.systemImage)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tesseraeSettingsPrimaryButton()
    }
}

struct PersonalDataSyncStatusView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let state: PersonalDataSyncState
    let sourceStatus: PersonalDataSourceStatus?
    let summary: String?
    let feedbackMessage: String?
    let syncNote: LocalizedStringKey
    let sharingNote: LocalizedStringKey
    let privacyNote: LocalizedStringKey
    let action: PersonalDataSyncAction?

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.title).font(.headline)
                    Group {
                        if let feedbackMessage {
                            Text(feedbackMessage)
                        } else if let sourceStatus, state == .fresh || state == .stale {
                            Text("Last synced \(sourceStatus.generatedAt, style: .relative)")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: state.symbolName)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(state.tint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("personal-data-sync-status")

            if let action {
                Button(action.title) { Task { await action.perform() } }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
            }
        }
        .tesseraeCard()

        DisclosureGroup("Sync Details") {
            if let sourceStatus {
                LabeledContent("Last synced") { Text(sourceStatus.generatedAt, style: .relative) }
                LabeledContent("Expires") { expirationText(sourceStatus) }
            }
            if let summary {
                LabeledContent("Included", value: summary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(syncNote)
                Text(sharingNote)
                Text(privacyNote)
                Text("The server keeps only the latest snapshot. History and displays may retain older images.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func expirationText(
        _ status: PersonalDataSourceStatus
    ) -> some View {
        if let expiresAt = status.expiresAt {
            if expiresAt <= .now {
                Text("Expired \(expiresAt, style: .relative)")
            } else {
                Text("Expires \(expiresAt, style: .relative)")
            }
        } else {
            Text("Never")
        }
    }
}

struct PersonalDataSyncSettings<Access: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choosingRetention = false
    @Binding var selection: PersonalDataRetention
    let maximumTTLSeconds: Int?
    let allowsNever: Bool
    let isBusy: Bool
    var warning: LocalizedStringKey? = nil
    @ViewBuilder let access: () -> Access

    var body: some View {
        TesseraeSettingsSection {
            Button {
                choosingRetention = true
            } label: {
                HStack {
                    TesseraeSettingsLabel(title: "Retention", symbol: "clock", value: String(localized: selection.title))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color.primary)
            }
            .disabled(isBusy)
            .accessibilityIdentifier("personal-data-retention")
            .sheet(isPresented: $choosingRetention) { retentionChoices }
            access()
        } header: {
            Text("Sync Settings")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if selection == .never {
                    Text("Kept on the server until replaced or deleted.")
                }
                if let warning { Text(warning) }
            }
        }
    }

    private var retentionChoices: some View {
        NavigationStack {
            List {
                TesseraeSettingsSection {
                    ForEach(PersonalDataRetention.allCases, id: \.self) { period in
                        Button {
                            selection = period
                            choosingRetention = false
                        } label: {
                            HStack {
                                Text(String(localized: period.title))
                                    .foregroundStyle(Color.primary)
                                Spacer()
                                if period == selection {
                                    Image(systemName: "checkmark").accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityAddTraits(period == selection ? .isSelected : [])
                        .disabled(isBusy || !period.isSupported(
                            maximumTTLSeconds: maximumTTLSeconds,
                            allowsNever: allowsNever
                        ))
                    }
                } footer: {
                    Text("Counted from the last sync. Changes apply at the next sync.")
                    if !allowsNever {
                        Text("Update the Tesserae server to enable longer retention and Never.")
                    }
                }
            }
            .tesseraeSettingsLayout()
            .tesseraeScreenBackground()
            .navigationTitle("Retention")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { choosingRetention = false }
                        .labelStyle(.iconOnly)
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(472), .large])
    }
}

private extension PersonalDataRetention {
    var title: String.LocalizationValue {
        switch self {
        case .oneDay: "1 day"
        case .twoDays: "2 days (default)"
        case .sevenDays: "7 days"
        case .thirtyDays: "30 days"
        case .ninetyDays: "90 days"
        case .never: "Never"
        }
    }
}
