import NativeIntegration
import SwiftUI

/// The privacy policy, inside the app (App Store Review Guideline 5.1.1). Every statement must
/// stay true of the code: review it whenever reading, storage, the on-device model or network use changes.
struct PrivacyPolicyView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                PolicySection(icon: "doc.text.magnifyingglass", title: "What Mac Cleaner reads") {
                    Text("Only the folders and drives you choose to scan. At first these are Desktop, Documents, Downloads, Pictures, Movies and Music in your home folder; you can turn any of them off or add others.")
                    Text("With app caches on, it also measures known cache and developer folders in your Library folder. The Applications screen lists your apps and the files they keep.")
                    Text("A scan reads names, sizes, dates and file fingerprints. With “Understand what is inside files” on, it also reads the text in documents, recognizes text in screenshots and scanned pages, and compares pictures and videos, all on this Mac.")
                    Text("It never opens Mail, Messages or Safari data, app containers, the iCloud Drive and cloud storage folders in your Library, or Photos and Music libraries.")
                }
                PolicySection(icon: "internaldrive", title: "What Mac Cleaner keeps on this Mac") {
                    Text("The results of your last scan (names, sizes and fingerprints, never file contents), so it can reopen them.")
                    Text("A history of each cleanup, so you can restore files that are still in Trash. It is kept for 90 days unless you choose otherwise.")
                    Text("Your category corrections, free-space readings for the storage trend, and your settings.")
                    Text("You can clear history, corrections, saved results and free-space readings in Settings › Data.")
                    if let directory = model.services.storage?.directory {
                        Button("Show Mac Cleaner’s Data in Finder") { Finder.reveal([directory.path]) }
                            .buttonStyle(.link)
                            .foregroundStyle(Palette.accent)
                    }
                }
                PolicySection(icon: "sparkles", title: "Apple Intelligence (optional)") {
                    Text("Off unless you turn on “Use Apple Intelligence on this Mac”. Then the search phrases you type, the names of the scanned locations, and a file’s name and label evidence when you ask about a label are handled by Apple’s on-device model.")
                    Text("They are not sent to Apple or anyone else, and the model cannot open or change files.")
                }
                PolicySection(icon: "lock.shield", title: "Permissions and notifications") {
                    Text("macOS asks before Mac Cleaner can read your Desktop, Documents, Downloads or removable drives. You can change this in System Settings › Privacy & Security › Files and Folders. Full Disk Access is not needed.")
                    Text("Notifications are optional. They come from this Mac only and open Mac Cleaner when clicked.")
                }
                PolicySection(icon: "square.and.arrow.up", title: "Exports") {
                    Text("Exports of findings or history are saved only where you choose. Full paths are left out unless you include them.")
                }
                PolicySection(icon: "clock.arrow.circlepath", title: "Changes to this policy") {
                    Text("If this policy changes, the new version comes with an app update and shows a new effective date.")
                }
                PolicySection(icon: "envelope", title: "Contact") {
                    Text("Questions about privacy or Mac Cleaner? The support page opens in your web browser, where that site’s own privacy policy applies.")
                    Link("Contact Support", destination: AppInfo.supportURL)
                        .foregroundStyle(Palette.accent)
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { WindowBackdrop().ignoresSafeArea() }
        .tint(Palette.accent)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Privacy Policy")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Palette.text)
                Muted("Effective \(AppInfo.privacyPolicyDate.formatted(date: .long, time: .omitted))")
            }
            Text("Mac Cleaner does not collect, share or sell any information about you. It has no accounts, analytics or advertising, and it sends nothing over the internet. Everything it reads and keeps stays on this Mac.")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 16)
        }
    }
}

private struct PolicySection<Content: View>: View {
    let icon: String
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconBadge(symbol: icon, size: 30)
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .accessibilityAddTraits(.isHeader)
                content
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
