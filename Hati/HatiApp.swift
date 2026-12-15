import SwiftUI

@main
struct HatiApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.light)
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
