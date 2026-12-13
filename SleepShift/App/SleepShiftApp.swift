import SwiftUI

@main
struct SleepShiftApp: App {
    @StateObject private var viewModel = SleepViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
                .preferredColorScheme(.dark)
                .tint(SleepTheme.sleepIndigo)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        viewModel.reload()
                    }
                }
        }
    }
}
