import AppKit
import Domain
import QuickLook
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottom) {
            // The screens are built once the intro ends, so their toolbars stay out of it.
            if !model.showingSplash {
                switch model.stage {
                case .onboarding: OnboardingView()
                case .scanning: ScanProgressView()
                case .main: MainShell()
                }
            }
            if model.showingSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.5)) { model.finishSplash() }
                }
                .transition(.splashExit)
                .zIndex(1)
            }
            if let toast = model.toast {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(.updatesFrequently)
                    .id(toast)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.toast)
        .acceptsFolderDrops()
        .background { WindowBackdrop().ignoresSafeArea() }
        .preferredColorScheme(model.appearance.colorScheme)
        .tint(Palette.accent)
        .quickLookPreview($model.previewURL)
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .plan: PlanSheet().environment(model)
            case .result: ResultSheet().environment(model)
            case .export: ExportSheet().environment(model)
            }
        }
        #if DEBUG
        .task { DemoDriver.runIfRequested(model, openWindow: openWindow) }
        #endif
        .task { model.openMainWindow = { [openWindow] in openWindow(id: "main") } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            model.refreshRunningApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            model.refreshRunningApps()
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            model.systemLoad = SystemLoad.current
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            model.systemLoad = SystemLoad.current
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshVolume()
            model.refreshRunningApps()
        }
    }
}

struct ThemeToggle: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.toggleAppearance()
        } label: {
            Image(systemName: model.isDarkAppearance ? Icon.sun : Icon.moon)
        }
        .help(model.isDarkAppearance ? "Use light appearance" : "Use dark appearance")
        .accessibilityLabel(model.isDarkAppearance ? "Use light appearance" : "Use dark appearance")
    }
}
