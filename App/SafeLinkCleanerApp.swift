import SwiftUI

// Mail extensions have to live inside an app. This app only explains how to
// switch the extension on; it does not need to stay open.
@main
struct SafeLinkCleanerApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text("SafeLink Cleaner").font(.title)
                Text("To turn it on:")
                Text("1. Open Mail, then Mail > Settings > Extensions.")
                Text("2. Tick \"SafeLink Cleaner\".")
                Text("3. Open a message that contains Outlook Safe Links.")
                Text("You can quit this app. Keep it in Applications so Mail can find the extension.")
                    .foregroundColor(.secondary)
            }
            .padding(24)
            .frame(width: 460, alignment: .leading)
        }
    }
}
