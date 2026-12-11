import NativeIntegration
import SwiftUI
import UserNotifications

/// Receives folders dropped on the Dock icon, notification clicks, and window-closing decisions.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var openFolders: (([URL]) -> Void)?
    var onNotification: ((String?) -> Void)?
    /// When true (menu bar item on), closing the window keeps ClearSpace running in the menu bar.
    /// Reads the saved setting until the window connects the live model (it can do so after launch finishes).
    var keepsRunningInMenuBar: () -> Bool = { Preferences().showInMenuBar }
    private var pending: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        // Opened at login with the menu bar item on: stay in the menu bar instead of showing the window.
        if LoginItem.launchedAtLogin && keepsRunningInMenuBar() {
            DispatchQueue.main.async {
                NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }.forEach { $0.close() }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !keepsRunningInMenuBar() }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let openFolders { openFolders(urls) } else { pending += urls }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let kind = response.notification.request.content.userInfo["kind"] as? String
        await MainActor.run { onNotification?(kind) }
    }

    func attach(_ handler: @escaping ([URL]) -> Void) {
        openFolders = handler
        if !pending.isEmpty {
            handler(pending)
            pending = []
        }
    }
}

@main
struct ClearSpaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Mac Cleaner", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 880, minHeight: 600)
                .onAppear {
                    appDelegate.attach { [model] urls in model.prepareScan(of: urls) }
                    appDelegate.onNotification = { [model] kind in model.handleNotification(kind) }
                    appDelegate.keepsRunningInMenuBar = { [model] in model.showInMenuBar }
                }
        }
        .defaultSize(width: 1180, height: 780)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appInfo) { AboutMenuItem() }
            CommandGroup(replacing: .help) { HelpMenuItems(model: model) }
            CommandGroup(replacing: .newItem) {
                Button("New Scan…") { model.beginNewScan() }
                    .keyboardShortcut("n")
                    .disabled(model.stage == .scanning)
                Button("Export Findings…") { model.sheet = .export }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(model.stage != .main || (model.core == nil && model.history.isEmpty))
                Menu("Scan with Preset") {
                    ForEach(model.builtInPresets + model.presets) { preset in
                        Button(preset.name) { model.scanWithPreset(preset) }
                    }
                }
                .disabled(model.stage == .scanning)
            }
            CommandMenu("Go") {
                ForEach(Array(Screen.allCases.enumerated()), id: \.element) { index, screen in
                    Button(screen.title) { model.go(screen) }
                        // Only ⌘1–⌘9 exist; later screens are reached from the sidebar or this menu.
                        .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command) : nil)
                        .disabled(model.stage != .main || (model.core == nil && screen != .history && screen != .overview && screen != .apps))
                }
                Divider()
                Button(model.trayOpen ? "Hide Cleanup Plan" : "Show Cleanup Plan") { model.trayOpen.toggle() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                    .disabled(model.stage != .main)
                Button("Review Plan…") { model.openPlan() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.stage != .main || model.plan.isEmpty)
            }
        }

        Window("About Mac Cleaner", id: "about") {
            AboutView()
                .environment(model)
                .preferredColorScheme(model.appearance.colorScheme)
                .windowMinimizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .commandsRemoved()

        Window("Privacy Policy", id: "privacy") {
            PrivacyPolicyView()
                .environment(model)
                .preferredColorScheme(model.appearance.colorScheme)
                .frame(minWidth: 520, minHeight: 420)
        }
        .defaultSize(width: 660, height: 720)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(model.appearance.colorScheme)
        }

        MenuBarExtra("Mac Cleaner", systemImage: Icon.disk, isInserted: $model.showInMenuBar) {
            MenuBarView()
                .environment(model)
        }
        .menuBarExtraStyle(.window)
    }
}
