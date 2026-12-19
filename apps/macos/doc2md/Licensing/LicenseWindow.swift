import SwiftUI

enum LicensePresentation {
    static func supportHeader(for state: LicenseState) -> String {
        switch state {
        case .licensed, .grace:
            return "Independent software, supported by you."
        case .unlicensed:
            return "Unlicensed · Keep independent software growing."
        case .expiredReminder, .invalid, .licenseCheckFailed:
            return "\(state.displayTitle) · Keep independent software growing."
        }
    }

    static func details(
        for state: LicenseState,
        dateFormatter: DateFormatter = defaultDateFormatter
    ) -> String {
        switch state {
        case .licensed(let entitlement):
            if let claims = entitlement.legacyClaims {
                return "Licensed to \(licensedDisplayName(for: claims)) for \(claims.tier)."
            }
            let thanks = "License active. Thanks for supporting doc2md."
            guard let expiry = entitlement.expiresAt else { return thanks }
            return "\(thanks) Active through \(dateFormatter.string(from: expiry))."
        case .grace(let entitlement):
            if let claims = entitlement.legacyClaims {
                return "Licensed to \(licensedDisplayName(for: claims)) for \(claims.tier). The app remains fully usable during the grace period."
            }
            return "Your Polar license expired\(expiryPhrase(entitlement.expiresAt, formatter: dateFormatter, prefix: " on")). doc2md remains fully usable during the grace period."
        case .expiredReminder:
            return "Licensed conveniences are paused. The app remains usable for opening, editing, converting, saving, and exporting documents."
        case .unlicensed:
            return "Enter your Polar license key. You can keep opening, editing, converting, saving, and exporting documents without one."
        case .invalid(let reason):
            return reason
        case .licenseCheckFailed(let reason):
            return "\(reason) The app remains usable."
        }
    }

    private static let defaultDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private static func expiryPhrase(
        _ expiry: Date?,
        formatter: DateFormatter,
        prefix: String = " through"
    ) -> String {
        guard let expiry else {
            return ""
        }
        return "\(prefix) \(formatter.string(from: expiry))"
    }

    private static func licensedDisplayName(for claims: LicenseClaims) -> String {
        let purchaser = claims.purchaser
        guard let displayName = purchaser.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !displayName.isEmpty
        else {
            return purchaser.email
        }
        return "\(displayName) <\(purchaser.email)>"
    }
}

struct LicenseSupportHeader: View {
    @ObservedObject var licenseController: LicenseController
    var refreshInterval: TimeInterval = 60
    let onSupport: () -> Void

    var body: some View {
        // State is evaluated against the local clock. Time alone does not
        // publish a controller change when a cached license leaves grace.
        TimelineView(.periodic(from: .now, by: refreshInterval)) { _ in
            let state = licenseController.state
            HStack(spacing: 12) {
                Text(LicensePresentation.supportHeader(for: state))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                if state.allowsReminders {
                    Button("Support doc2md", action: onSupport)
                        .help("Open license details and enter a license key")
                }
            }
            .font(.callout)
            .controlSize(.small)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

struct LicenseWindow: View {
    @ObservedObject var licenseController: LicenseController
    @State private var key = ""
    @State private var isChangingLicense = false
    @State private var confirmation: Confirmation?
    @FocusState private var keyEntryFocused: Bool

    private enum Confirmation: String, Identifiable {
        case remove
        case replace

        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2)
                .fontWeight(.semibold)

            Text(LicensePresentation.details(for: licenseController.state))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            if licenseController.credentialStorageUnavailable {
                Text("Polar Keychain credentials could not be checked. Reopen doc2md and try again before entering a license key.")
                    .foregroundStyle(.secondary)
            } else if licenseController.credentialsNeedReentry {
                Text("The cached license is available, but its Keychain credentials are missing. Re-enter the key to restore online validation.")
                    .foregroundStyle(.secondary)
            }

            if showsKeyEntry {
                SecureField("Polar license key", text: $key)
                    .textFieldStyle(.roundedBorder)
                    .focused($keyEntryFocused)
                    .disabled(licenseEntryDisabled)
            }

            if let progressText = licenseController.operation.progressText {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(progressText)
                }
                .foregroundStyle(.secondary)
            }

            if let notice = licenseController.recoveryNotice {
                VStack(alignment: .leading, spacing: 8) {
                    Label(notice.message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                    if notice.offersSlotRecovery {
                        Link("Email support", destination: PolarLicenseConfiguration.supportURL)
                    }
                }
            }

            HStack(spacing: 12) {
                if showsKeyEntry {
                    Button(primaryButtonTitle) {
                        if licenseController.entryAction.requiresReplacementConfirmation {
                            confirmation = .replace
                        } else {
                            activate()
                        }
                    }
                    .disabled(trimmedKey.isEmpty || licenseEntryDisabled)
                } else {
                    Button("Change license…") {
                        isChangingLicense = true
                        keyEntryFocused = true
                    }
                    .disabled(controlsDisabled)
                }

                if isChangingLicense && canShowActiveSummary {
                    Button("Cancel") {
                        key = ""
                        isChangingLicense = false
                        keyEntryFocused = false
                    }
                    .keyboardShortcut(.cancelAction)
                    .disabled(controlsDisabled)
                }

                if licenseController.canRemovePolarLicense {
                    Button("Remove License", role: .destructive) {
                        confirmation = .remove
                    }
                    .disabled(controlsDisabled)
                }

                Spacer()
            }
        }
        .padding(20)
        .frame(width: 520)
        // Preserve wrapped paragraphs when AppKit sizes the hosting window,
        // including when a recovery message appears after activation.
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog(
            confirmationTitle,
            isPresented: confirmationIsPresented,
            titleVisibility: .visible
        ) {
            switch confirmation {
            case .remove:
                Button("Remove License", role: .destructive) {
                    Task { await licenseController.removeLicense() }
                }
            case .replace:
                Button("Replace License", role: .destructive) {
                    replace()
                }
            case nil:
                EmptyView()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            switch confirmation {
            case .remove:
                Text("doc2md will deactivate this Mac in Polar before clearing its local license.")
            case .replace:
                Text("doc2md will deactivate the current license before activating the entered key.")
            case nil:
                EmptyView()
            }
        }
    }

    private var trimmedKey: String {
        key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canShowActiveSummary: Bool {
        guard case .licensed(let entitlement) = licenseController.state else { return false }
        return entitlement.legacyClaims == nil
            && licenseController.entryAction == .replace
            && !licenseController.credentialStorageUnavailable
            && !licenseController.credentialsNeedReentry
    }

    private var showsKeyEntry: Bool {
        isChangingLicense || !canShowActiveSummary
    }

    private var controlsDisabled: Bool {
        licenseController.operation.disablesControls
    }

    private var licenseEntryDisabled: Bool {
        controlsDisabled || licenseController.credentialStorageUnavailable
    }

    private var primaryButtonTitle: String {
        licenseController.entryAction.title
    }

    private var confirmationTitle: String {
        switch confirmation {
        case .remove: return "Remove this license?"
        case .replace: return "Replace this license?"
        case nil: return "Confirm license change"
        }
    }

    private var confirmationIsPresented: Binding<Bool> {
        Binding(
            get: { confirmation != nil },
            set: { isPresented in
                if !isPresented {
                    confirmation = nil
                }
            }
        )
    }

    private var title: String {
        licenseController.state == .unlicensed ? "License" : licenseController.state.displayTitle
    }

    private func activate() {
        Task {
            if await licenseController.activate(key: key) {
                key = ""
                isChangingLicense = false
            }
        }
    }

    private func replace() {
        Task {
            if await licenseController.replaceLicense(with: key) {
                key = ""
                isChangingLicense = false
            }
        }
    }
}
