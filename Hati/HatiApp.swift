import SwiftUI

@main
struct HatiApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.light)
                .onOpenURL { url in
                    model.open(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    // When coming back from a Shortcut/automation (or the background), reload so
                    // changes made outside the app are visible right away.
                    if phase == .active {
                        Task { await model.refresh() }
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if model.session != nil || model.isDemo {
                MainShell()
            } else {
                SignInView()
            }
        }
        .tint(HatiFormat.green)
    }
}
