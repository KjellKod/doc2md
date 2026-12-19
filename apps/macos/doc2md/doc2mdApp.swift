import SwiftUI

@main
struct Doc2mdApp: App {
    @NSApplicationDelegateAdaptor(Doc2mdAppDelegate.self) private var appDelegate
    @StateObject private var licenseController: LicenseController
    @StateObject private var shellHost: ShellHost
    private let sparkleController: SparkleController

    init() {
        let sharedLicenseController = LicenseController()
        let sharedUpdatePreferences = UpdateCheckPreferences()
        _licenseController = StateObject(wrappedValue: sharedLicenseController)
        _shellHost = StateObject(
            wrappedValue: ShellHost(
                licenseController: sharedLicenseController,
                updatePreferences: sharedUpdatePreferences
            )
        )
        sparkleController = SparkleController(
            licenseController: sharedLicenseController,
            updatePreferences: sharedUpdatePreferences
        )
    }

    // Multi-window is explicitly out of scope for the MVP (see
    // ideas/mac-desktop-app-roadmap.md). Using `Window` instead of `WindowGroup`
    // keeps a single shared `ShellHost` correct: `ShellBridge.webView` and
    // `MenuController.webView` can only ever point at one webview, so menu
    // events and bridge responses cannot be sent to the wrong window.
    var body: some Scene {
        Window("doc2md", id: "main") {
            VStack(spacing: 0) {
                LicenseSupportHeader(licenseController: licenseController) {
                    shellHost.menuController.showLicenseWindow()
                }
                WebShellView(shellHost: shellHost)
            }
                .onAppear {
                    // Idempotent: flushes any Finder URLs that arrived before
                    // this view appeared into the ShellHost-owned router.
                    appDelegate.configure(shellHost: shellHost)
                    shellHost.presentMarkdownDefaultAppHintIfNeeded()
                    Task { await licenseController.revalidateIfNeeded() }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task { await licenseController.revalidateIfNeeded() }
                }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About doc2md") {
                    shellHost.menuController.showAboutWindow()
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("New") {
                    shellHost.menuController.newDocument()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("Open...") {
                    shellHost.menuController.openDocument()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("Document Library") {
                    shellHost.menuController.showDocumentLibrary()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                Button("Close Window") {
                    shellHost.menuController.closeWindow()
                }
                .keyboardShortcut("w", modifiers: [.command])
            }

            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    shellHost.menuController.saveDocument()
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button("Save As...") {
                    shellHost.menuController.saveDocumentAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("Reload from Disk") {
                    shellHost.menuController.reloadDocument()
                }
                .keyboardShortcut("r", modifiers: [.command])

                Button("Reveal in Finder") {
                    shellHost.menuController.revealInFinder()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }

            CommandGroup(after: .help) {
                Button("How to Make doc2md the Default Markdown App") {
                    shellHost.menuController.showMarkdownDefaultAppHelp()
                }

                Divider()

                Button("Enter License...") {
                    shellHost.menuController.showLicenseWindow()
                }

                Toggle(
                    "Monthly Update Checks",
                    isOn: Binding(
                        get: { sparkleController.licensedMonthlyChecksEnabled },
                        set: { sparkleController.licensedMonthlyChecksEnabled = $0 }
                    )
                )
                .disabled(licenseController.state.allowsReminders)

                Divider()

                Button("Check for Updates...") {
                    sparkleController.checkForUpdates()
                }
            }
        }
    }
}
